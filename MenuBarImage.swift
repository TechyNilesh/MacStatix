// Draws the menu bar item in one of three styles.

import AppKit

enum BarStyle: String, CaseIterable {
    case icons        // icon 12%  icon 61%
    case horizontal   // names on top, values below
    case vertical     // stacked lines: CPU 12% / RAM 61% / SSD 64%
}

struct BarMetric {
    let label: String
    let symbol: String
    let fraction: Double?
}

enum MenuBarImage {
    /// The image for the real menu bar. With nothing at the alert level it is a template
    /// image, so macOS colours it to suit the menu bar; otherwise alert values are red.
    static func forMenuBar(
        _ metrics: [BarMetric], style: BarStyle, showPercent: Bool, threshold: Double, dark: Bool
    ) -> NSImage {
        let alert = metrics.contains { ($0.fraction ?? 0) >= threshold }
        let image = make(
            metrics, style: style, showPercent: showPercent, threshold: threshold,
            base: alert && dark ? .white : .black)
        image.isTemplate = !alert
        return image
    }

    static func make(
        _ metrics: [BarMetric], style: BarStyle, showPercent: Bool, threshold: Double, base: NSColor
    ) -> NSImage {
        func value(_ metric: BarMetric) -> String {
            guard let fraction = metric.fraction else { return "–" }
            return showPercent ? percent(fraction) : "\(Int((fraction * 100).rounded()))"
        }
        func color(_ metric: BarMetric) -> NSColor {
            (metric.fraction ?? 0) >= threshold ? .systemRed : base
        }
        let widest = showPercent ? "00%" : "00"

        switch style {
        case .icons:
            return icons(metrics, value: value, color: color, widest: widest)
        case .horizontal:
            return horizontal(metrics, value: value, color: color, widest: widest)
        case .vertical:
            return vertical(metrics, value: value, color: color, widest: widest)
        }
    }

    private static func text(_ string: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }

    /// A symbol drawn in one colour, keeping its outline look.
    private static func tinted(_ symbol: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    private static func icons(
        _ metrics: [BarMetric], value: (BarMetric) -> String, color: (BarMetric) -> NSColor, widest: String
    ) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let reserved = text(widest, font, .black).size().width
        var parts: [(icon: NSImage?, text: NSAttributedString, textWidth: CGFloat)] = []
        for metric in metrics {
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
            let icon = NSImage(systemSymbolName: metric.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
                .map { tinted($0, color(metric)) }
            let label = text(value(metric), font, color(metric))
            parts.append((icon, label, max(reserved, label.size().width)))
        }

        let iconGap: CGFloat = 2, groupGap: CGFloat = 6, height: CGFloat = 18
        var width = CGFloat(max(parts.count - 1, 0)) * groupGap
        for part in parts { width += (part.icon.map { $0.size.width + iconGap } ?? 0) + part.textWidth }

        return NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for part in parts {
                if let icon = part.icon {
                    icon.draw(in: NSRect(
                        x: x, y: ((height - icon.size.height) / 2).rounded(),
                        width: icon.size.width, height: icon.size.height))
                    x += icon.size.width + iconGap
                }
                let size = part.text.size()
                part.text.draw(at: NSPoint(x: x, y: ((height - size.height) / 2).rounded()))
                x += part.textWidth + groupGap
            }
            return true
        }
    }

    /// A small tinted symbol for a metric.
    private static func symbol(_ metric: BarMetric, size: CGFloat, color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: metric.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .semibold))
            .map { tinted($0, color) }
    }

    private static func horizontal(
        _ metrics: [BarMetric], value: (BarMetric) -> String, color: (BarMetric) -> NSColor, widest: String
    ) -> NSImage {
        let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        let reserved = text(widest, valueFont, .black).size().width
        let iconGap: CGFloat = 1.5
        let columns = metrics.map { metric
            -> (icon: NSImage?, label: NSAttributedString, value: NSAttributedString, top: CGFloat, width: CGFloat) in
            let icon = symbol(metric, size: 6.5, color: color(metric))
            let label = text(metric.label, labelFont, color(metric))
            let number = text(value(metric), valueFont, color(metric))
            let top = (icon.map { $0.size.width + iconGap } ?? 0) + label.size().width
            return (icon, label, number, top, ceil(max(reserved, top, number.size().width)))
        }

        let gap: CGFloat = 6, height: CGFloat = 22
        let width = columns.reduce(0) { $0 + $1.width } + CGFloat(max(columns.count - 1, 0)) * gap
        return NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for column in columns {
                // Top line: icon and name, centred together. Bottom line: the value.
                let labelSize = column.label.size(), valueSize = column.value.size()
                var topX = x + (column.width - column.top) / 2
                if let icon = column.icon {
                    icon.draw(in: NSRect(
                        x: topX, y: 11.5 + (labelSize.height - icon.size.height) / 2,
                        width: icon.size.width, height: icon.size.height))
                    topX += icon.size.width + iconGap
                }
                column.label.draw(at: NSPoint(x: topX, y: 11.5))
                column.value.draw(at: NSPoint(x: x + (column.width - valueSize.width) / 2, y: -0.5))
                x += column.width + gap
            }
            return true
        }
    }

    private static func vertical(
        _ metrics: [BarMetric], value: (BarMetric) -> String, color: (BarMetric) -> NSColor, widest: String
    ) -> NSImage {
        // Up to three lines in one column; four metrics become two columns of two.
        let rows = metrics.count <= 3 ? max(metrics.count, 1) : 2
        let fontSize: CGFloat = rows >= 3 ? 7 : rows == 2 ? 8.5 : 11
        let rowHeight: CGFloat = rows >= 3 ? 7.2 : rows == 2 ? 10 : 14
        let labelFont = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .semibold)
        let reserved = text(widest, valueFont, .black).size().width

        typealias Row = (icon: NSImage?, label: NSAttributedString, value: NSAttributedString)
        var columns: [(rows: [Row], iconWidth: CGFloat, labelWidth: CGFloat, valueWidth: CGFloat)] = []
        var index = 0
        while index < metrics.count {
            let slice = metrics[index..<min(index + rows, metrics.count)]
            let items: [Row] = slice.map {
                (symbol($0, size: fontSize - 1, color: color($0)),
                 text($0.label, labelFont, color($0)), text(value($0), valueFont, color($0)))
            }
            columns.append((
                items,
                ceil(items.map { $0.icon?.size.width ?? 0 }.max() ?? 0),
                ceil(items.map { $0.label.size().width }.max() ?? 0),
                ceil(max(reserved, items.map { $0.value.size().width }.max() ?? 0))))
            index += rows
        }

        let iconGap: CGFloat = 2, labelGap: CGFloat = 3, columnGap: CGFloat = 7, height: CGFloat = 22
        let width = columns.reduce(0) { $0 + $1.iconWidth + iconGap + $1.labelWidth + labelGap + $1.valueWidth }
            + CGFloat(max(columns.count - 1, 0)) * columnGap
        let top = (height + CGFloat(rows) * rowHeight) / 2

        return NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for column in columns {
                let labelX = x + column.iconWidth + iconGap
                for (row, item) in column.rows.enumerated() {
                    let rowBottom = top - CGFloat(row + 1) * rowHeight
                    if let icon = item.icon {
                        icon.draw(in: NSRect(
                            x: x + (column.iconWidth - icon.size.width) / 2,
                            y: rowBottom + (rowHeight - icon.size.height) / 2,
                            width: icon.size.width, height: icon.size.height))
                    }
                    let y = rowBottom + (rowHeight - item.label.size().height) / 2
                    item.label.draw(at: NSPoint(x: labelX, y: y))
                    let valueWidth = item.value.size().width
                    item.value.draw(at: NSPoint(
                        x: labelX + column.labelWidth + labelGap + column.valueWidth - valueWidth, y: y))
                }
                x = labelX + column.labelWidth + labelGap + column.valueWidth + columnGap
            }
            return true
        }
    }
}
