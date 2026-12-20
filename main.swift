// MacStatix: a small menu bar monitor for CPU, memory and disk usage.
// Click the menu bar item for a panel with more detail. Build with ./build.sh
//
// Debug flags:
//   --print           print one reading and exit
//   --render <dir>    draw the menu bar styles and the panel to PNG files and exit
//   --screenshots <dir>  draw the README screenshots, filled with sample data, and exit
//   --snapshot <png>  start, open the panel, save a picture of it and exit

import AppKit
import ServiceManagement
import SwiftUI

let defaultSettings: [String: Any] = [
    "style": BarStyle.icons.rawValue,
    "showCPU": true, "showGPU": false, "showRAM": true, "showDisk": true,
    "hidePercent": false,
    "threshold": 80.0,
]
UserDefaults.standard.register(defaults: defaultSettings)

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let sampler = Sampler()
    private let model = PanelModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let popoverBackground = GradientView()
    private var timer: Timer?
    private var clickMonitor: Any?
    private var tick = 0
    private var lastSignature = ""

    private var cpu: CPUSample?
    private var memory: MemorySample?
    private var disk: DiskSample?
    private var gpu: Double?

    var snapshotPath: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }

        popover.behavior = .transient
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)

        model.openActivityMonitor = { [weak self] in self?.openActivityMonitor() }
        model.quit = { NSApp.terminate(nil) }

        _ = sampler.cpu()   // prime the CPU counters
        refresh()

        // One timer every 2 seconds; .common mode keeps it running while a menu is open.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        // Redraw the menu bar item as soon as a setting changes.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.updateBar() }

        if let snapshotPath {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showPanel() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { self.saveSnapshot(to: snapshotPath) }
        }
    }

    // MARK: Sampling

    private func refresh() {
        let defaults = UserDefaults.standard
        if let sample = sampler.cpu() { cpu = sample }
        memory = sampler.memory() ?? memory
        // Disk changes slowly: read it every 30 seconds, or every 10 while the panel is open.
        if tick % (popover.isShown ? 5 : 15) == 0 { disk = sampler.disk() ?? disk }
        if popover.isShown || defaults.bool(forKey: "showGPU") { gpu = sampler.gpu() ?? gpu }
        tick += 1

        updateBar()
        if popover.isShown { refreshPanel(includeApps: tick % 2 == 0) }
    }

    /// The extra readings are taken only while the panel is open.
    private func refreshPanel(includeApps: Bool) {
        model.cpu = cpu
        model.memory = memory
        model.disk = disk
        model.gpu = gpu
        let cores = sampler.cores()
        if !cores.isEmpty { model.cores = cores }
        model.temperature = sampler.temperature()
        model.battery = sampler.battery()
        model.uptime = uptimeString(sampler.uptime())
        if includeApps { model.apps = sampler.topApps(limit: 5) }
    }

    // MARK: Menu bar item

    private func updateBar() {
        guard let button = statusItem.button else { return }
        let defaults = UserDefaults.standard
        var metrics: [BarMetric] = []
        if defaults.bool(forKey: "showCPU") {
            metrics.append(BarMetric(label: "CPU", symbol: "cpu", fraction: cpu?.total))
        }
        if defaults.bool(forKey: "showGPU") {
            metrics.append(BarMetric(label: "GPU", symbol: "display", fraction: gpu))
        }
        if defaults.bool(forKey: "showRAM") {
            metrics.append(BarMetric(label: "RAM", symbol: "memorychip", fraction: memory?.fraction))
        }
        if defaults.bool(forKey: "showDisk") {
            metrics.append(BarMetric(label: "SSD", symbol: "internaldrive", fraction: disk?.fraction))
        }
        if metrics.isEmpty {
            metrics.append(BarMetric(label: "CPU", symbol: "cpu", fraction: cpu?.total))
        }

        let style = BarStyle(rawValue: defaults.string(forKey: "style") ?? "") ?? .icons
        let showPercent = !defaults.bool(forKey: "hidePercent")
        let threshold = min(max(defaults.double(forKey: "threshold"), 1), 100) / 100
        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        // Redraw only when something visible changes.
        let signature = metrics.map { "\($0.label)=\($0.fraction.map(percent) ?? "–")" }.joined(separator: ",")
            + "|\(style.rawValue)|\(showPercent)|\(threshold)|\(dark)"
        guard signature != lastSignature else { return }
        lastSignature = signature

        button.image = MenuBarImage.forMenuBar(
            metrics, style: style, showPercent: showPercent, threshold: threshold, dark: dark)
        button.setAccessibilityLabel(
            metrics.map { "\($0.label) \($0.fraction.map(percent) ?? "unknown")" }.joined(separator: ", "))
    }

    @objc private func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPanel()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let monitor = NSMenuItem(
            title: "Open Activity Monitor", action: #selector(openActivityMonitor), keyEquivalent: "")
        monitor.target = self
        menu.addItem(monitor)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: "Quit MacStatix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openActivityMonitor() {
        popover.performClose(nil)
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }

    // MARK: Panel

    private func showPanel() {
        guard let button = statusItem.button else { return }
        if popover.contentViewController == nil {
            let controller = NSHostingController(rootView: PanelView(model: model))
            controller.sizingOptions = [.preferredContentSize]
            popover.contentViewController = controller
        }

        model.showSettings = false
        model.launchAtLogin = SMAppService.mainApp.status == .enabled
        sampler.resetDetailReadings()
        _ = sampler.cores()
        gpu = sampler.gpu() ?? gpu
        disk = sampler.disk() ?? disk
        refreshPanel(includeApps: true)

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        installBackground()
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()

        // A click anywhere else closes the panel.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.popover.performClose(nil)
        }

        // Per-core and per-app CPU need a second reading a moment later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.popover.isShown else { return }
            self.refreshPanel(includeApps: true)
        }
    }

    /// Puts the gradient behind the whole popover, including its arrow.
    private func installBackground() {
        guard let content = popover.contentViewController?.view.window?.contentView,
              let frame = content.superview, popoverBackground.superview !== frame
        else { return }
        popoverBackground.frame = frame.bounds
        popoverBackground.autoresizingMask = [.width, .height]
        frame.addSubview(popoverBackground, positioned: .below, relativeTo: content)
    }

    func popoverDidClose(_ notification: Notification) {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }

    private func saveSnapshot(to path: String) {
        guard let content = popover.contentViewController?.view.window?.contentView,
              let frame = content.superview,
              let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)
        else {
            print("snapshot failed: the panel is not open")
            exit(1)
        }
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("panel \(Int(frame.bounds.width)) x \(Int(frame.bounds.height)) pt, shown \(popover.isShown)")
        exit(0)
    }
}

/// The dark blue-to-teal background of the panel.
final class GradientView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        let gradient = CAGradientLayer()
        gradient.colors = [NSColor(Palette.backgroundStart).cgColor, NSColor(Palette.backgroundEnd).cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 1)
        gradient.endPoint = CGPoint(x: 1, y: 0)
        layer = gradient
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

// MARK: - Debug: print one reading

if CommandLine.arguments.contains("--print") {
    let sampler = Sampler()
    _ = sampler.cpu()
    _ = sampler.cores()
    _ = sampler.topApps(limit: 1)
    Thread.sleep(forTimeInterval: 1)
    let machine = MachineInfo.current
    print("\(machine.model) · \(machine.chip) · \(memoryString(machine.memory)) · \(machine.osVersion)"
        + " · \(machine.performanceCores)P + \(machine.efficiencyCores)E · up \(uptimeString(sampler.uptime()))")
    if let c = sampler.cpu() {
        print("CPU \(percent(c.total)) (user \(percent(c.user)), system \(percent(c.system)))")
    }
    print("Cores " + sampler.cores().map(percent).joined(separator: " "))
    print("GPU \(sampler.gpu().map(percent) ?? "unavailable")")
    print("CPU temperature \(sampler.temperature().map { String(format: "%.1f°C", $0) } ?? "unavailable")")
    if let b = sampler.battery() {
        print("Battery \(b.percent)%\(b.charging ? ", charging" : "")\(b.pluggedIn ? ", plugged in" : "")")
    }
    if let m = sampler.memory() {
        print("Memory \(percent(m.fraction)): \(memoryString(m.used)) of \(memoryString(m.total))"
            + " (app \(memoryString(m.app)), wired \(memoryString(m.wired)), compressed \(memoryString(m.compressed))),"
            + " pressure \(pressureName(m.pressure)), swap \(memoryString(m.swapUsed)) of \(memoryString(m.swapTotal))")
    }
    if let d = sampler.disk() {
        print("Disk \(percent(d.fraction)): \(diskString(d.used)) of \(diskString(d.total)) used, \(diskString(d.free)) free")
    }
    for app in sampler.topApps(limit: 8) {
        print("  \(app.name) [\(app.processes)]: \(memoryString(app.memory)), "
            + "\(app.cpu.map { String(format: "%.1f%% CPU", $0) } ?? "–")")
    }
    exit(0)
}

// MARK: - Debug: draw to files

func writePNG(_ view: NSView, to path: String) {
    view.layoutSubtreeIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    print("\(path): \(Int(view.bounds.width)) x \(Int(view.bounds.height)) pt")
}

func renderPanel(_ model: PanelModel, to path: String, cornerRadius: CGFloat = 0) {
    let root = PanelView(model: model)
        .background(LinearGradient(
            colors: [Palette.backgroundStart, Palette.backgroundEnd],
            startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .environment(\.controlActiveState, .key)
    let hosting = NSHostingView(rootView: root)
    hosting.appearance = NSAppearance(named: .darkAqua)
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: hosting.fittingSize),
        styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.contentView = hosting
    hosting.frame = NSRect(origin: .zero, size: hosting.fittingSize)
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))   // let the first layout and animations settle
    writePNG(hosting, to: path)
}

if let index = CommandLine.arguments.firstIndex(of: "--render"), CommandLine.arguments.count > index + 1 {
    let directory = CommandLine.arguments[index + 1]
    _ = NSApplication.shared

    // Menu bar styles: a normal reading on a light bar, alerts on light and dark bars, and no % sign.
    let normal = [
        BarMetric(label: "CPU", symbol: "cpu", fraction: 0.12),
        BarMetric(label: "RAM", symbol: "memorychip", fraction: 0.61),
        BarMetric(label: "SSD", symbol: "internaldrive", fraction: 0.64),
    ]
    let alert = [
        BarMetric(label: "CPU", symbol: "cpu", fraction: 0.07),
        BarMetric(label: "GPU", symbol: "display", fraction: 0.31),
        BarMetric(label: "RAM", symbol: "memorychip", fraction: 0.84),
        BarMetric(label: "SSD", symbol: "internaldrive", fraction: 1.0),
    ]
    let rows: [(metrics: [BarMetric], dark: Bool, percent: Bool)] = [
        (normal, false, true), (alert, false, true), (alert, true, true), (normal, true, false),
    ]
    let cell = NSSize(width: 190, height: 26)
    let canvas = NSImage(size: NSSize(width: cell.width * 3, height: cell.height * CGFloat(rows.count)))
    canvas.lockFocus()
    for (rowIndex, row) in rows.enumerated() {
        for (columnIndex, style) in BarStyle.allCases.enumerated() {
            let origin = NSPoint(
                x: CGFloat(columnIndex) * cell.width,
                y: canvas.size.height - CGFloat(rowIndex + 1) * cell.height)
            (row.dark ? NSColor(white: 0.14, alpha: 1) : NSColor(white: 0.86, alpha: 1)).setFill()
            NSRect(origin: origin, size: cell).fill()
            var image = MenuBarImage.forMenuBar(
                row.metrics, style: style, showPercent: row.percent, threshold: 0.8, dark: row.dark)
            if image.isTemplate {   // tint it the way the menu bar would
                image = MenuBarImage.make(
                    row.metrics, style: style, showPercent: row.percent, threshold: 0.8,
                    base: row.dark ? .white : .black)
            }
            print("\(style.rawValue) row \(rowIndex): \(Int(image.size.width)) x \(Int(image.size.height)) pt")
            image.draw(in: NSRect(
                x: origin.x + 8, y: origin.y + (cell.height - image.size.height) / 2,
                width: image.size.width, height: image.size.height))
        }
    }
    canvas.unlockFocus()
    if let tiff = canvas.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
        try? bitmap.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: directory + "/bar.png"))
    }

    // The panel, filled with live readings.
    let sampler = Sampler()
    let model = PanelModel()
    _ = sampler.cpu()
    _ = sampler.cores()
    _ = sampler.topApps(limit: 1)
    Thread.sleep(forTimeInterval: 1)
    model.cpu = sampler.cpu()
    model.cores = sampler.cores()
    model.gpu = sampler.gpu()
    model.memory = sampler.memory()
    model.disk = sampler.disk()
    model.temperature = sampler.temperature()
    model.battery = sampler.battery()
    model.uptime = uptimeString(sampler.uptime())
    model.apps = sampler.topApps(limit: 5)
    renderPanel(model, to: directory + "/panel.png")
    model.showSettings = true
    renderPanel(model, to: directory + "/settings.png")
    exit(0)
}

// MARK: - README screenshots, with sample data

if let index = CommandLine.arguments.firstIndex(of: "--screenshots"), CommandLine.arguments.count > index + 1 {
    let directory = CommandLine.arguments[index + 1]
    _ = NSApplication.shared
    // Show the default settings, whatever this Mac's own settings are. Nothing is saved.
    UserDefaults.standard.setVolatileDomain(defaultSettings, forName: UserDefaults.argumentDomain)

    let model = PanelModel()
    let machine = model.machine
    let gigabyte = UInt64(1) << 30
    let pattern = [0.62, 0.55, 0.47, 0.40, 0.58, 0.44, 0.36, 0.27, 0.21, 0.15, 0.10, 0.06]
    model.cpu = CPUSample(total: 0.34, user: 0.23, system: 0.11)
    model.cores = (0..<machine.cores).map { pattern[$0 % pattern.count] }
    model.gpu = 0.12
    model.memory = MemorySample(
        used: machine.memory * 62 / 100, total: machine.memory,
        app: machine.memory * 39 / 100, wired: machine.memory * 13 / 100, compressed: machine.memory * 10 / 100,
        swapUsed: gigabyte / 4, swapTotal: gigabyte, pressure: 1)
    model.disk = DiskSample(free: 212_400_000_000, total: 494_380_000_000)
    model.temperature = 46
    model.battery = BatterySample(percent: 87, charging: false, pluggedIn: false)
    model.uptime = "3d 4h"
    let megabyte = UInt64(1) << 20
    let sampleApps: [(String, String, UInt64, Double, Int)] = [
        ("Safari", "/Applications/Safari.app", 2150 * megabyte, 12, 8),
        ("Xcode", "/Applications/Xcode.app", 1420 * megabyte, 4, 3),
        ("Mail", "/System/Applications/Mail.app", 612 * megabyte, 0, 2),
        ("Music", "/System/Applications/Music.app", 348 * megabyte, 1, 1),
        ("Notes", "/System/Applications/Notes.app", 205 * megabyte, 0, 1),
    ]
    model.apps = sampleApps.map {
        AppUsage(id: $0.1, name: $0.0, bundlePath: $0.1, memory: $0.2, cpu: $0.3, processes: $0.4)
    }
    renderPanel(model, to: directory + "/panel.png", cornerRadius: 18)
    model.showSettings = true
    renderPanel(model, to: directory + "/settings.png", cornerRadius: 18)

    // The three menu bar styles, each on a strip of mock menu bar with its name below.
    let sample = [
        BarMetric(label: "CPU", symbol: "cpu", fraction: 0.34),
        BarMetric(label: "RAM", symbol: "memorychip", fraction: 0.62),
        BarMetric(label: "SSD", symbol: "internaldrive", fraction: 0.86),
    ]
    let cell = NSSize(width: 190, height: 74)
    let styles = BarStyle.allCases
    let canvas = NSImage(size: NSSize(width: cell.width * CGFloat(styles.count), height: cell.height))
    canvas.lockFocus()
    NSBezierPath(roundedRect: NSRect(origin: .zero, size: canvas.size), xRadius: 14, yRadius: 14).addClip()
    NSGradient(starting: NSColor(Palette.backgroundStart), ending: NSColor(Palette.backgroundEnd))?
        .draw(in: NSRect(origin: .zero, size: canvas.size), angle: 0)
    for (column, style) in styles.enumerated() {
        let x = CGFloat(column) * cell.width
        let bar = NSRect(x: x + 14, y: 32, width: cell.width - 28, height: 28)
        NSColor(white: 0, alpha: 0.35).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 7, yRadius: 7).fill()
        let image = MenuBarImage.forMenuBar(sample, style: style, showPercent: true, threshold: 0.8, dark: true)
        image.draw(in: NSRect(
            x: bar.midX - image.size.width / 2, y: bar.midY - image.size.height / 2,
            width: image.size.width, height: image.size.height))
        let title = NSAttributedString(
            string: style.rawValue.capitalized,
            attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                         .foregroundColor: NSColor(white: 1, alpha: 0.7)])
        title.draw(at: NSPoint(x: x + (cell.width - title.size().width) / 2, y: 10))
    }
    canvas.unlockFocus()
    if let tiff = canvas.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
        try? bitmap.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: directory + "/menubar.png"))
        print("\(directory)/menubar.png: \(Int(canvas.size.width)) x \(Int(canvas.size.height)) pt")
    }
    exit(0)
}

// MARK: - Start

let app = NSApplication.shared
let delegate = AppDelegate()
if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > index + 1 {
    delegate.snapshotPath = CommandLine.arguments[index + 1]
}
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
