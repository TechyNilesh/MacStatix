// Draws docs/social.png, a 1200 x 630 sharing image (saved at 2x) for LinkedIn and other social media.
// Run from the repository root:  swift docs/make_social.swift

import AppKit

let width: CGFloat = 1200, height: CGFloat = 630, scale: CGFloat = 2
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.scaleBy(x: scale, y: scale)
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}
func image(_ path: String) -> NSImage {
    guard let image = NSImage(contentsOfFile: path) else { fatalError("missing \(path)") }
    return image
}
func draw(_ text: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, at point: CGPoint) {
    NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(white: 1, alpha: alpha),
    ]).draw(at: point)
}

// Background: the app's blue-to-teal, with a glow behind the screenshots.
context.drawLinearGradient(
    gradient([color(0.11, 0.13, 0.33), color(0.05, 0.09, 0.21), color(0.04, 0.25, 0.29)]),
    start: CGPoint(x: 0, y: height), end: CGPoint(x: width, y: 0), options: [])
context.drawRadialGradient(
    gradient([color(0.40, 0.66, 1.0, 0.26), color(0.40, 0.66, 1.0, 0)]),
    startCenter: CGPoint(x: 930, y: 330), startRadius: 0,
    endCenter: CGPoint(x: 930, y: 330), endRadius: 520, options: [])

// Left: icon, name, tagline, menu bar styles, facts, link.
image("icon/icon_1024.png").draw(in: NSRect(x: 48, y: 446, width: 150, height: 150))
draw("MacStatix", size: 68, weight: .bold, alpha: 1, at: CGPoint(x: 68, y: 356))
draw("A lightweight, native menu bar monitor for macOS.", size: 23, weight: .regular, alpha: 0.78,
     at: CGPoint(x: 70, y: 314))
draw("CPU, memory, disk, GPU and temperature at a glance.", size: 23, weight: .regular, alpha: 0.78,
     at: CGPoint(x: 70, y: 282))

let menubar = image("docs/menubar.png")
let menubarWidth: CGFloat = 530
menubar.draw(in: NSRect(
    x: 68, y: 182, width: menubarWidth, height: menubarWidth * menubar.size.height / menubar.size.width))

var chipX: CGFloat = 70
for chip in ["Free and open source", "macOS 13 or later", "No tracking"] {
    let label = NSAttributedString(string: chip, attributes: [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium),
        .foregroundColor: NSColor(white: 1, alpha: 0.88),
    ])
    let size = label.size()
    let pill = CGRect(x: chipX, y: 118, width: size.width + 28, height: 34)
    context.addPath(CGPath(roundedRect: pill, cornerWidth: 17, cornerHeight: 17, transform: nil))
    context.setFillColor(color(1, 1, 1, 0.10))
    context.fillPath()
    label.draw(at: CGPoint(x: pill.minX + 14, y: pill.midY - size.height / 2))
    chipX = pill.maxX + 10
}

draw("github.com/TechyNilesh/MacStatix", size: 19, weight: .semibold, alpha: 0.95, at: CGPoint(x: 70, y: 58))
draw("by Nilesh Verma", size: 15, weight: .regular, alpha: 0.6, at: CGPoint(x: 70, y: 34))

// Right: the settings view behind, the panel in front, both with a soft shadow.
func screenshot(_ path: String, x: CGFloat, top: CGFloat, width: CGFloat) {
    let shot = image(path)
    let shotHeight = width * shot.size.height / shot.size.width
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 34, color: color(0, 0, 0, 0.55))
    shot.draw(in: NSRect(x: x, y: height - top - shotHeight, width: width, height: shotHeight))
    context.restoreGState()
}
screenshot("docs/settings.png", x: 640, top: 96, width: 266)
screenshot("docs/panel.png", x: 858, top: 38, width: 304)

let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/social.png"))
print("wrote docs/social.png (\(Int(width * scale)) x \(Int(height * scale)) px)")
