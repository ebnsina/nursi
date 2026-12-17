// Draws App/Nursi.icns from CupGlyph. Run: scripts/icon.sh
import AppKit

let set = URL(filePath: CommandLine.arguments[1])

func draw(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    // Brand amber, #B45309, lit from above.
    let light = NSColor(srgbRed: 0.878, green: 0.467, blue: 0.102, alpha: 1), amber = NSColor(srgbRed: 0.706, green: 0.325, blue: 0.035, alpha: 1)
    NSGradient(starting: light, ending: amber)!.draw(
        in: NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185), angle: -90)
    NSColor.white.set()
    context.cgContext.translateBy(x: 512 - 9 * 34, y: 512 - 9 * 34)
    context.cgContext.scaleBy(x: 34, y: 34)
    CupGlyph.draw(full: true)
    context.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
