// Generates the PNG set for Resources/AppIcon.icns. Run: swift tools/make_icon.swift <iconset dir>
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS icon grid: artwork fills ~82% of the canvas, with a soft shadow.
    let inset = s * 0.09
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = s * 0.025
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    NSColor.black.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(colors: [NSColor(red: 0.36, green: 0.30, blue: 0.95, alpha: 1),
                        NSColor(red: 0.60, green: 0.25, blue: 0.86, alpha: 1)])!
        .draw(in: path, angle: -60)

    // Waveform bars.
    let heights: [CGFloat] = [0.18, 0.34, 0.52, 0.30, 0.46, 0.22]
    let barW = body.width * 0.075
    let gap = body.width * 0.062
    let total = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
    var x = body.midX - total / 2
    NSColor.white.setFill()
    for h in heights {
        let bh = body.height * h
        let r = NSRect(x: x, y: body.midY - bh / 2 + body.height * 0.04, width: barW, height: bh)
        NSBezierPath(roundedRect: r, xRadius: barW / 2, yRadius: barW / 2).fill()
        x += barW + gap
    }

    // Check mark badge: the action items.
    let d = body.width * 0.22
    let badge = NSRect(x: body.maxX - d * 1.35, y: body.minY + d * 0.35, width: d, height: d)
    NSColor(red: 0.20, green: 0.80, blue: 0.45, alpha: 1).setFill()
    NSBezierPath(ovalIn: badge).fill()
    let tick = NSBezierPath()
    tick.move(to: NSPoint(x: badge.minX + d * 0.26, y: badge.midY))
    tick.line(to: NSPoint(x: badge.minX + d * 0.44, y: badge.minY + d * 0.30))
    tick.line(to: NSPoint(x: badge.minX + d * 0.76, y: badge.minY + d * 0.72))
    tick.lineWidth = d * 0.12
    tick.lineCapStyle = .round
    tick.lineJoinStyle = .round
    NSColor.white.setStroke()
    tick.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
