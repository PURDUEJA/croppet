// Draws the app icon. Run from the project folder: swift scripts/make-icon.swift
import AppKit

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(srgbRed: 0.09, green: 0.13, blue: 0.20, alpha: 1),
               ending: NSColor(srgbRed: 0.18, green: 0.27, blue: 0.38, alpha: 1))!.draw(in: tile, angle: 90)

    // Selection corners
    NSColor.white.setStroke()
    for (x, y, dx, dy) in [(272, 272, 1, 1), (752, 272, -1, 1), (272, 752, 1, -1), (752, 752, -1, -1)] {
        let corner = NSBezierPath()
        corner.lineWidth = 50
        corner.lineCapStyle = .round
        corner.lineJoinStyle = .round
        corner.move(to: NSPoint(x: x + dx * 130, y: y))
        corner.line(to: NSPoint(x: x, y: y))
        corner.line(to: NSPoint(x: x, y: y + dy * 130))
        corner.stroke()
    }

    // Markup arrow
    let red = NSColor(srgbRed: 1, green: 0.32, blue: 0.27, alpha: 1)
    red.set()
    let arrow = NSBezierPath()
    arrow.lineWidth = 62
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 392, y: 392))
    arrow.line(to: NSPoint(x: 632, y: 632))
    arrow.move(to: NSPoint(x: 462, y: 632))
    arrow.line(to: NSPoint(x: 632, y: 632))
    arrow.line(to: NSPoint(x: 632, y: 462))
    arrow.stroke()
    return rep.representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appending(path: "Marquee-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let tool = try Process.run(URL(filePath: "/usr/bin/iconutil"),
                           arguments: ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"])
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
