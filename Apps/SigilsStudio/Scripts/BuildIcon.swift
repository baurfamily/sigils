import AppKit
import Foundation

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func image(size: Int) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: size * 4,
        bitsPerPixel: 32
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw NSError(
            domain: "SigilsStudio.Icon", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Unable to create icon canvas"]
        )
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    defer { NSGraphicsContext.restoreGraphicsState() }

    let bounds = NSRect(origin: .zero, size: NSSize(width: size, height: size))
    NSColor(calibratedRed: 0.055, green: 0.07, blue: 0.11, alpha: 1).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: CGFloat(size) * 0.035, dy: CGFloat(size) * 0.035),
                 xRadius: CGFloat(size) * 0.18, yRadius: CGFloat(size) * 0.18).fill()

    let glow = NSBezierPath()
    let center = CGFloat(size) / 2
    glow.move(to: NSPoint(x: center, y: CGFloat(size) * 0.82))
    glow.line(to: NSPoint(x: CGFloat(size) * 0.72, y: center))
    glow.line(to: NSPoint(x: center, y: CGFloat(size) * 0.18))
    glow.line(to: NSPoint(x: CGFloat(size) * 0.28, y: center))
    glow.close()
    NSColor(calibratedRed: 0.31, green: 0.62, blue: 0.94, alpha: 0.22).setFill()
    glow.fill()

    NSColor(calibratedRed: 0.69, green: 0.84, blue: 1, alpha: 1).setStroke()
    let sigil = NSBezierPath()
    sigil.lineWidth = CGFloat(size) * 0.06
    sigil.lineCapStyle = .round
    sigil.lineJoinStyle = .round
    sigil.move(to: NSPoint(x: CGFloat(size) * 0.7, y: CGFloat(size) * 0.7))
    sigil.curve(
        to: NSPoint(x: CGFloat(size) * 0.3, y: CGFloat(size) * 0.64),
        controlPoint1: NSPoint(x: CGFloat(size) * 0.58, y: CGFloat(size) * 0.84),
        controlPoint2: NSPoint(x: CGFloat(size) * 0.36, y: CGFloat(size) * 0.8)
    )
    sigil.curve(
        to: NSPoint(x: CGFloat(size) * 0.67, y: CGFloat(size) * 0.43),
        controlPoint1: NSPoint(x: CGFloat(size) * 0.2, y: CGFloat(size) * 0.48),
        controlPoint2: NSPoint(x: CGFloat(size) * 0.64, y: CGFloat(size) * 0.56)
    )
    sigil.curve(
        to: NSPoint(x: CGFloat(size) * 0.3, y: CGFloat(size) * 0.3),
        controlPoint1: NSPoint(x: CGFloat(size) * 0.72, y: CGFloat(size) * 0.24),
        controlPoint2: NSPoint(x: CGFloat(size) * 0.42, y: CGFloat(size) * 0.19)
    )
    sigil.stroke()

    guard let representation = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(
            domain: "SigilsStudio.Icon", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Unable to render icon"]
        )
    }
    try representation.write(to: output.appendingPathComponent("icon_\(size)x\(size).png"))
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    try image(size: size)
    try FileManager.default.copyItem(
        at: output.appendingPathComponent("icon_\(size)x\(size).png"),
        to: output.appendingPathComponent("icon_\(size / 2)x\(size / 2)@2x.png")
    )
}
