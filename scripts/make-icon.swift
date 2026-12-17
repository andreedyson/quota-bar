// Draws the app icon: one gauge ring per provider. Usage: swift make-icon.swift <out.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func draw(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(pixels) / 1024
    let body = NSBezierPath(
        roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
        xRadius: 186 * s, yRadius: 186 * s)
    NSGradient(starting: color(0x2B2D33), ending: color(0x17181C))!.draw(in: body, angle: -90)

    // 270° gauges, open at the bottom, filled clockwise from the lower left.
    let center = NSPoint(x: 512 * s, y: 500 * s)
    for (radius, hex, fill) in [(292.0, 0xE58A63, 0.78), (204.0, 0x3CC9A3, 0.55), (116.0, 0x8592FF, 0.88)] {
        for (end, ink) in [(1.0, color(UInt32(hex)).withAlphaComponent(0.18)), (fill, color(UInt32(hex)))] {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius * s, startAngle: 225, endAngle: 225 - 270 * end, clockwise: true)
            arc.lineWidth = 54 * s
            arc.lineCapStyle = .round
            ink.setStroke()
            arc.stroke()
        }
    }
    NSGraphicsContext.current?.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(pixels: size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(pixels: size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
