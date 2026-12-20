import AppKit

/// Nursi's mark: a cup of coffee. Hot while the Mac is kept awake.
enum CupGlyph {
    /// An outlined cup for the menu bar, with steam while awake. It takes the menu bar's own color.
    static func menuBarImage(awake: Bool, label: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(filled: false, steam: awake ? [4.4, 7.5, 10.6] : [], lineWidth: 1.3)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }

    /// The app icon: a dark cup on a gold tile.
    static func drawTile(in rect: NSRect) {
        // Lamp gold, #FFB81F, lit from above.
        let light = NSColor(srgbRed: 1, green: 0.796, blue: 0.322, alpha: 1)
        let gold = NSColor(srgbRed: 1, green: 0.722, blue: 0.122, alpha: 1)
        let tile = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
        NSGradient(starting: light, ending: gold)!.draw(in: tile, angle: -90)

        let context = NSGraphicsContext.current!, scale = rect.width * 0.74 / 18
        context.saveGraphicsState()
        context.cgContext.translateBy(x: rect.midX - 9 * scale, y: rect.midY - 9 * scale)
        context.cgContext.scaleBy(x: scale, y: scale)
        NSColor(srgbRed: 0.11, green: 0.082, blue: 0.012, alpha: 1).set()
        draw(filled: true, steam: [5.5, 9.5], lineWidth: 1.4)
        context.restoreGraphicsState()
    }

    /// Drawn on an 18 by 18 grid in the current color. `steam` is where each wave rises.
    private static func draw(filled: Bool, steam: [CGFloat], lineWidth: CGFloat) {
        let cup = NSBezierPath()
        cup.move(to: NSPoint(x: 2.5, y: 10.5))
        cup.line(to: NSPoint(x: 12.5, y: 10.5))
        cup.line(to: NSPoint(x: 12.5, y: 6))
        cup.curve(to: NSPoint(x: 9.5, y: 3), controlPoint1: NSPoint(x: 12.5, y: 4.3), controlPoint2: NSPoint(x: 11.2, y: 3))
        cup.line(to: NSPoint(x: 5.5, y: 3))
        cup.curve(to: NSPoint(x: 2.5, y: 6), controlPoint1: NSPoint(x: 3.8, y: 3), controlPoint2: NSPoint(x: 2.5, y: 4.3))
        cup.close()
        if filled { cup.fill() }

        // Handle. It ends on the cup's edge, so it never shows inside an outlined cup.
        cup.move(to: NSPoint(x: 12.5, y: 9.3))
        cup.curve(to: NSPoint(x: 12.5, y: 5.2), controlPoint1: NSPoint(x: 16.6, y: 9.6), controlPoint2: NSPoint(x: 16.6, y: 5))
        for x in steam {
            cup.move(to: NSPoint(x: x, y: 13))
            cup.curve(to: NSPoint(x: x, y: 16.8), controlPoint1: NSPoint(x: x + 1.5, y: 14.3), controlPoint2: NSPoint(x: x - 1.5, y: 15.5))
        }
        cup.lineWidth = lineWidth
        cup.lineCapStyle = .round
        cup.lineJoinStyle = .round
        cup.stroke()
    }
}
