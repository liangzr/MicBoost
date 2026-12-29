// Draws the artwork: AppIcon.icns, docs/icon.png and docs/social-preview.png.
// Usage: swift scripts/icon.swift   (from the repository root)
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func render(_ width: Int, _ height: Int, to path: String, _ draw: () -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        .retagging(with: .sRGB)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.current!.flushGraphics()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func shadow(_ alpha: CGFloat, blur: CGFloat, y: CGFloat) {
    let shadow = NSShadow()
    shadow.shadowColor = color(0x02302C, alpha)
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: y)
    shadow.set()
}

func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: width / 2, yRadius: width / 2)
}

/// The icon on a 1024 grid: a faint level that rises until it is a microphone.
func drawIcon(scale s: CGFloat, origin: CGPoint = .zero) {
    let context = NSGraphicsContext.current!
    context.saveGraphicsState()
    let transform = NSAffineTransform()
    transform.translateX(by: origin.x, yBy: origin.y)
    transform.scale(by: s)
    transform.concat()

    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    context.saveGraphicsState()
    shadow(0.4, blur: 28 * s, y: -12 * s)
    color(0x0A6B62).setFill()
    body.fill()
    context.restoreGraphicsState()
    NSGradient(starting: color(0x19B79B), ending: color(0x07564F))!.draw(in: body, angle: -70)

    // Rising levels
    color(0xFFF8E7, 0.55).setFill()
    pill(202, 452, 84, 120).fill()
    color(0xFFF8E7, 0.8).setFill()
    pill(334, 396, 84, 232).fill()

    // Stand and cradle
    let stand = NSBezierPath()
    stand.appendArc(withCenter: NSPoint(x: 652, y: 506), radius: 172, startAngle: 180, endAngle: 0)
    stand.move(to: NSPoint(x: 652, y: 334))
    stand.line(to: NSPoint(x: 652, y: 238))
    stand.move(to: NSPoint(x: 548, y: 238))
    stand.line(to: NSPoint(x: 756, y: 238))
    stand.lineWidth = 58
    stand.lineCapStyle = .round
    color(0xFFF8E7).setStroke()
    stand.stroke()

    // Capsule
    let capsule = pill(546, 432, 212, 396)
    context.saveGraphicsState()
    shadow(0.35, blur: 34 * s, y: -14 * s)
    color(0xFFD23F).setFill()
    capsule.fill()
    context.restoreGraphicsState()
    NSGradient(starting: color(0xFFE27A), ending: color(0xFFBE1A))!.draw(in: capsule, angle: -80)
    context.restoreGraphicsState()
}

let iconset = NSTemporaryDirectory() + "MicBoost.iconset"
try! FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let size = points * scale
    render(size, size, to: "\(iconset)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png") { drawIcon(scale: CGFloat(size) / 1024) }
}
let iconutil = try! Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", iconset, "-o", "AppIcon.icns"])
iconutil.waitUntilExit()
precondition(iconutil.terminationStatus == 0)

render(512, 512, to: "docs/icon.png") { drawIcon(scale: 0.5) }

render(1280, 640, to: "docs/social-preview.png") {
    color(0xFFF8E7).setFill()
    NSRect(x: 0, y: 0, width: 1280, height: 640).fill()
    drawIcon(scale: 0.44, origin: CGPoint(x: 70, y: 95))
    func text(_ string: String, size: CGFloat, weight: NSFont.Weight, _ hex: Int, at point: CGPoint) {
        (string as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color(hex)])
    }
    text("MicBoost", size: 112, weight: .bold, 0x062F2B, at: CGPoint(x: 560, y: 320))
    text("Sit back. Callers still hear you up close.", size: 32, weight: .medium, 0x35605A, at: CGPoint(x: 566, y: 262))
    text("Open source for macOS", size: 32, weight: .medium, 0x0A7A6D, at: CGPoint(x: 566, y: 212))
}
