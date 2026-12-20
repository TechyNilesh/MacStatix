// The panel that opens when the menu bar item is clicked.

import ServiceManagement
import SwiftUI

// MARK: - Model

final class PanelModel: ObservableObject {
    @Published var cpu: CPUSample?
    @Published var cores: [Double] = []
    @Published var gpu: Double?
    @Published var memory: MemorySample?
    @Published var disk: DiskSample?
    @Published var temperature: Double?
    @Published var battery: BatterySample?
    @Published var apps: [AppUsage] = []
    @Published var uptime = ""
    @Published var showSettings = false
    @Published var launchAtLogin = false

    let machine = MachineInfo.current
    var openActivityMonitor: () -> Void = {}
    var quit: () -> Void = {}

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("MacStatix: could not change the login item: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - Look

enum Palette {
    static let cpu = Color(red: 0.43, green: 0.63, blue: 1.0)
    static let gpu = Color(red: 0.71, green: 0.60, blue: 1.0)
    static let ram = Color(red: 0.41, green: 0.84, blue: 0.69)
    static let disk = Color(red: 1.0, green: 0.74, blue: 0.38)
    static let efficiency = Color(red: 0.36, green: 0.78, blue: 0.86)
    static let wired = Color(red: 1.0, green: 0.74, blue: 0.38)
    static let alert = Color(red: 1.0, green: 0.37, blue: 0.37)
    static let card = Color.white.opacity(0.06)
    static let cardBorder = Color.white.opacity(0.07)
    static let track = Color.white.opacity(0.09)
    static let backgroundStart = Color(red: 0.09, green: 0.11, blue: 0.24)
    static let backgroundEnd = Color(red: 0.07, green: 0.20, blue: 0.23)
}

struct Card<Content: View>: View {
    let title: String
    let symbol: String
    let trailing: String
    let content: Content

    init(_ title: String, symbol: String, trailing: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(trailing)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            content
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.cardBorder))
    }
}

struct RingGauge: View {
    let value: Double?
    let label: String
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle().stroke(color.opacity(0.18), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(value ?? 0, 0.001), 1)))
                    .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.35), value: value)
                Text(value.map(percent) ?? "–")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 58, height: 58)
            HStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 9, weight: .medium))
                Text(label).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct StatChip: View {
    let symbol: String
    let value: String
    let caption: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                Text(caption).font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.cardBorder))
    }
}

struct MeterBar: View {
    let segments: [(fraction: Double, color: Color)]
    var height: CGFloat = 7

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                HStack(spacing: 1) {
                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: max(0, geometry.size.width * CGFloat(min(max(segment.fraction, 0), 1))))
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

struct LegendDot: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

enum IconCache {
    private static var icons: [String: NSImage] = [:]

    static func icon(for path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }
}

struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.16 : 0.08)))
            .contentShape(Capsule())
    }
}

// MARK: - Panel

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @AppStorage("threshold") private var threshold = 80.0

    var body: some View {
        VStack(spacing: 10) {
            header
            if model.showSettings {
                SettingsView(model: model)
            } else {
                dashboard
            }
            footer
        }
        .padding(14)
        .frame(width: 344)
        .environment(\.colorScheme, .dark)
    }

    private func tint(_ color: Color, _ fraction: Double?) -> Color {
        (fraction ?? 0) >= threshold / 100 ? Palette.alert : color
    }

    // MARK: Header and footer

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Palette.cpu)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
            VStack(alignment: .leading, spacing: 2) {
                Text(model.machine.model).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text("\(model.machine.chip) · \(memoryString(model.machine.memory)) · \(model.machine.osVersion)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                model.showSettings.toggle()
            } label: {
                Image(systemName: model.showSettings ? "xmark" : "gearshape.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(model.showSettings ? "Close settings" : "Settings")
        }
    }

    private var footer: some View {
        HStack {
            Button {
                model.openActivityMonitor()
            } label: {
                Label("Activity Monitor", systemImage: "waveform.path.ecg")
            }
            Spacer()
            Button {
                model.quit()
            } label: {
                Label("Quit", systemImage: "power")
            }
        }
        .buttonStyle(PillButtonStyle())
    }

    // MARK: Dashboard

    private var dashboard: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                RingGauge(value: model.cpu?.total, label: "CPU", symbol: "cpu",
                          color: tint(Palette.cpu, model.cpu?.total))
                RingGauge(value: model.gpu, label: "GPU", symbol: "display",
                          color: tint(Palette.gpu, model.gpu))
                RingGauge(value: model.memory?.fraction, label: "RAM", symbol: "memorychip",
                          color: tint(Palette.ram, model.memory?.fraction))
                RingGauge(value: model.disk?.fraction, label: "DISK", symbol: "internaldrive",
                          color: tint(Palette.disk, model.disk?.fraction))
            }
            .padding(.vertical, 4)

            HStack(spacing: 8) {
                StatChip(
                    symbol: "thermometer.medium",
                    value: model.temperature.map { "\(Int($0.rounded()))°C" } ?? "–",
                    caption: "CPU temp",
                    tint: (model.temperature ?? 0) >= 85 ? Palette.alert : Palette.disk)
                if let battery = model.battery {
                    StatChip(
                        symbol: batterySymbol(battery),
                        value: "\(battery.percent)%",
                        caption: battery.charging ? "Charging" : battery.pluggedIn ? "Plugged in" : "On battery",
                        tint: battery.percent <= 15 && !battery.pluggedIn ? Palette.alert : Palette.ram)
                }
                StatChip(symbol: "clock", value: model.uptime, caption: "Uptime", tint: Palette.cpu)
            }

            coresCard
            memoryCard
            diskCard
            appsCard
        }
    }

    private func batterySymbol(_ battery: BatterySample) -> String {
        if battery.charging { return "battery.100.bolt" }
        switch battery.percent {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    private var coresCard: some View {
        let machine = model.machine
        let loads = model.cores.isEmpty ? [Double](repeating: 0, count: machine.cores) : model.cores
        // On Apple silicon the efficiency cores come first.
        let efficiency = machine.efficiencyCores
        let split = model.cpu.map { "User \(percent($0.user)) · System \(percent($0.system))" }
        return Card("CPU cores", symbol: "cpu", trailing: split ?? "\(loads.count) cores") {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(loads.enumerated()), id: \.offset) { index, load in
                    VStack(spacing: 3) {
                        GeometryReader { geometry in
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Palette.track)
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(load >= threshold / 100
                                        ? Palette.alert
                                        : index < efficiency ? Palette.efficiency : Palette.cpu)
                                    .frame(height: max(2, geometry.size.height * CGFloat(min(load, 1))))
                                    .animation(.easeOut(duration: 0.35), value: load)
                            }
                        }
                        .frame(height: 32)
                        Text("\(index + 1)").font(.system(size: 8)).foregroundStyle(.tertiary)
                    }
                }
            }
            HStack(spacing: 10) {
                if efficiency > 0 {
                    LegendDot(color: Palette.efficiency, text: "\(efficiency) efficiency")
                    LegendDot(color: Palette.cpu, text: "\(machine.performanceCores) performance")
                }
                Spacer()
                Text("\(loads.count) cores").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private var memoryCard: some View {
        let memory = model.memory
        let total = Double(memory?.total ?? 1)
        return Card(
            "Memory", symbol: "memorychip",
            trailing: memory.map { "\(memoryString($0.used)) of \(memoryString($0.total))" } ?? ""
        ) {
            MeterBar(segments: [
                (Double(memory?.app ?? 0) / total, Palette.ram),
                (Double(memory?.wired ?? 0) / total, Palette.wired),
                (Double(memory?.compressed ?? 0) / total, Palette.gpu),
            ])
            HStack(spacing: 10) {
                LegendDot(color: Palette.ram, text: "App \(memoryString(memory?.app ?? 0))")
                LegendDot(color: Palette.wired, text: "Wired \(memoryString(memory?.wired ?? 0))")
                LegendDot(color: Palette.gpu, text: "Compressed \(memoryString(memory?.compressed ?? 0))")
                Spacer(minLength: 0)
            }
            HStack {
                Text("Pressure \(pressureName(memory?.pressure ?? 1))")
                    .foregroundStyle((memory?.pressure ?? 1) > 1 ? Palette.alert : Color.secondary)
                Spacer()
                Text("Swap \(memoryString(memory?.swapUsed ?? 0)) of \(memoryString(memory?.swapTotal ?? 0))")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 10))
            .monospacedDigit()
        }
    }

    private var diskCard: some View {
        let disk = model.disk
        return Card(
            "Disk", symbol: "internaldrive",
            trailing: disk.map { "\(diskString($0.free)) free of \(diskString($0.total))" } ?? ""
        ) {
            MeterBar(segments: [(disk?.fraction ?? 0, tint(Palette.disk, disk?.fraction))])
        }
    }

    private var appsCard: some View {
        let largest = Double(model.apps.first?.memory ?? 1)
        return Card("Top apps by memory", symbol: "square.stack.3d.up", trailing: "") {
            if model.apps.isEmpty {
                Text("Reading…").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(model.apps) { app in
                HStack(spacing: 8) {
                    Group {
                        if let path = app.bundlePath {
                            Image(nsImage: IconCache.icon(for: path)).resizable().interpolation(.high)
                        } else {
                            Image(systemName: "terminal")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 20, height: 20)

                    VStack(spacing: 4) {
                        HStack(spacing: 5) {
                            Text(app.name).font(.system(size: 12)).lineLimit(1)
                            if app.processes > 1 {
                                Text("\(app.processes)")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Palette.track))
                                    .help("\(app.processes) processes")
                            }
                            Spacer(minLength: 4)
                            if let cpu = app.cpu {
                                Text("\(Int(cpu.rounded()))% CPU")
                                    .font(.system(size: 10))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Text(memoryString(app.memory))
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                                .frame(width: 64, alignment: .trailing)
                        }
                        MeterBar(segments: [(Double(app.memory) / largest, Palette.ram.opacity(0.8))], height: 3)
                    }
                }
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var model: PanelModel
    @AppStorage("style") private var style = BarStyle.icons.rawValue
    @AppStorage("showCPU") private var showCPU = true
    @AppStorage("showGPU") private var showGPU = false
    @AppStorage("showRAM") private var showRAM = true
    @AppStorage("showDisk") private var showDisk = true
    @AppStorage("hidePercent") private var hidePercent = false
    @AppStorage("threshold") private var threshold = 80.0

    private var shownCount: Int { [showCPU, showGPU, showRAM, showDisk].filter { $0 }.count }

    var body: some View {
        VStack(spacing: 10) {
            Card("Menu bar style", symbol: "menubar.rectangle") {
                HStack(spacing: 8) {
                    styleOption(.icons, "Icons")
                    styleOption(.horizontal, "Horizontal")
                    styleOption(.vertical, "Vertical")
                }
            }

            Card("Show in menu bar", symbol: "eye") {
                settingRow("cpu", "CPU", $showCPU, locked: showCPU && shownCount == 1)
                settingRow("display", "GPU", $showGPU, locked: showGPU && shownCount == 1)
                settingRow("memorychip", "Memory", $showRAM, locked: showRAM && shownCount == 1)
                settingRow("internaldrive", "Disk", $showDisk, locked: showDisk && shownCount == 1)
                settingRow("percent", "Hide the % sign (narrower)", $hidePercent)
            }

            Card("Red alert", symbol: "exclamationmark.triangle", trailing: "at \(Int(threshold))% and above") {
                Slider(value: $threshold, in: 50...95, step: 5)
                    .controlSize(.small)
                    .tint(Palette.alert)
                Text("A value turns red in the menu bar and in this panel when it reaches this level.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Card("General", symbol: "gearshape") {
                settingRow("power", "Start at login", Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }))
            }

            // A short credit line.
            HStack(spacing: 5) {
                Image(systemName: "chart.bar.fill").font(.system(size: 9))
                Text("MacStatix \(appVersion)").fontWeight(.semibold)
                Text("·")
                Text("Developed by")
                Link(destination: URL(string: "https://nileshverma.com/")!) {
                    Text("Nilesh Verma").fontWeight(.semibold).underline()
                }
                .foregroundStyle(Palette.cpu)
                .help("Open nileshverma.com")
                .onHover { inside in
                    if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
            }
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func settingRow(_ symbol: String, _ title: String, _ isOn: Binding<Bool>, locked: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title).font(.system(size: 12))
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(locked)   // at least one reading stays visible
        }
    }

    private func styleOption(_ option: BarStyle, _ title: String) -> some View {
        let selected = style == option.rawValue
        let sample = [
            BarMetric(label: "CPU", symbol: "cpu", fraction: 0.34),
            BarMetric(label: "RAM", symbol: "memorychip", fraction: 0.62),
            BarMetric(label: "SSD", symbol: "internaldrive", fraction: 0.64),
        ]
        let preview = MenuBarImage.make(
            option == .icons ? Array(sample.prefix(2)) : sample,
            style: option, showPercent: true, threshold: 2, base: .white)
        return Button {
            style = option.rawValue
        } label: {
            VStack(spacing: 6) {
                Image(nsImage: preview)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: preview.size.width, maxHeight: preview.size.height)
                    .padding(.horizontal, 7)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(LinearGradient(
                                colors: [Color(red: 0.10, green: 0.13, blue: 0.32), Color(red: 0.08, green: 0.26, blue: 0.30)],
                                startPoint: .leading, endPoint: .trailing)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(selected ? Color.white.opacity(0.85) : Palette.cardBorder,
                                          lineWidth: selected ? 2 : 1))
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
