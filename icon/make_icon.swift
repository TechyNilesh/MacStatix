// Draws the MacStatix app icon: a ring gauge around three bars.
// Usage: swift icon/make_icon.swift <output.png>

import AppKit

let side = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}

// The rounded square macOS icons sit in: 824 pt of a 1024 pt canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
let center = CGPoint(x: 512, y: 512)

// Soft shadow under the tile.
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0, 0, 0, 0.38))
context.addPath(shape)
context.setFillColor(color(0.08, 0.12, 0.26))
context.fillPath()
context.restoreGState()

// Background: deep blue to teal, with a faint glow behind the gauge.
context.saveGState()
context.addPath(shape)
context.clip()
context.drawLinearGradient(
    gradient([color(0.13, 0.15, 0.40), color(0.07, 0.13, 0.27), color(0.04, 0.30, 0.33)]),
    start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
context.drawRadialGradient(
    gradient([color(0.45, 0.70, 1.0, 0.20), color(0.45, 0.70, 1.0, 0)]),
    startCenter: center, startRadius: 0, endCenter: center, endRadius: 420, options: [])
// A light edge along the top, like glass.
context.drawLinearGradient(
    gradient([color(1, 1, 1, 0.10), color(1, 1, 1, 0)]),
    start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.maxY - 260), options: [])
context.restoreGState()

// Gauge track.
let radius: CGFloat = 262, thickness: CGFloat = 64
context.setLineWidth(thickness)
context.setStrokeColor(color(1, 1, 1, 0.11))
context.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
context.strokePath()

// Gauge reading: 72% of the ring, clockwise from the top, blue to green.
let reading = CGMutablePath()
reading.addArc(
    center: center, radius: radius, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * 0.72, clockwise: true)
let stroke = reading.copy(strokingWithWidth: thickness, lineCap: .round, lineJoin: .round, miterLimit: 10)
context.saveGState()
context.setShadow(offset: .zero, blur: 36, color: color(0.40, 0.75, 1.0, 0.55))
context.addPath(stroke)
context.setFillColor(color(0.43, 0.70, 1.0))
context.fillPath()
context.restoreGState()
context.saveGState()
context.addPath(stroke)
context.clip()
context.drawLinearGradient(
    gradient([color(0.36, 0.58, 1.0), color(0.38, 0.80, 0.95), color(0.40, 0.90, 0.68)]),
    start: CGPoint(x: 700, y: 800), end: CGPoint(x: 300, y: 240), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
context.restoreGState()

// Three bars inside the gauge: CPU, memory, disk.
let bars: [(height: CGFloat, color: CGColor)] = [
    (118, color(0.45, 0.66, 1.0)),
    (206, color(0.42, 0.87, 0.70)),
    (160, color(1.0, 0.75, 0.38)),
]
let barWidth: CGFloat = 62, gap: CGFloat = 30
let total = CGFloat(bars.count) * barWidth + CGFloat(bars.count - 1) * gap
let base = center.y - 103
for (index, bar) in bars.enumerated() {
    let x = center.x - total / 2 + CGFloat(index) * (barWidth + gap)
    let rect = CGRect(x: x, y: base, width: barWidth, height: bar.height)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: 22, cornerHeight: 22, transform: nil))
    context.setFillColor(bar.color)
    context.fillPath()
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try! bitmap.representation(using: .png, properties: [:])!.write(to: output)
print("wrote \(output.path)")
