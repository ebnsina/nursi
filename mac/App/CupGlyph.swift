import AppKit

/// Nursi's mark: a full, steaming cup while the Mac is kept awake, an empty one while it may sleep.
enum CupGlyph {
    /// Drawn on an 18 by 18 grid in the current color.
    static func draw(full: Bool) {
        let cup = NSBezierPath()
        cup.move(to: NSPoint(x: 2.5, y: 10.5))
        cup.line(to: NSPoint(x: 12.5, y: 10.5))
        cup.line(to: NSPoint(x: 12.5, y: 6))
        cup.curve(to: NSPoint(x: 9.5, y: 3), controlPoint1: NSPoint(x: 12.5, y: 4.3), controlPoint2: NSPoint(x: 11.2, y: 3))
        cup.line(to: NSPoint(x: 5.5, y: 3))
        cup.curve(to: NSPoint(x: 2.5, y: 6), controlPoint1: NSPoint(x: 3.8, y: 3), controlPoint2: NSPoint(x: 2.5, y: 4.3))
        cup.close()
        if full { cup.fill() }

        let lines = NSBezierPath()
        lines.append(cup)
        // Handle.
        lines.move(to: NSPoint(x: 12.5, y: 9.5))
        lines.curve(to: NSPoint(x: 12.3, y: 5.2), controlPoint1: NSPoint(x: 17, y: 10), controlPoint2: NSPoint(x: 16.6, y: 5))
        if full {
            for x in [5.5, 9.5] {
                lines.move(to: NSPoint(x: x, y: 13))
                lines.curve(to: NSPoint(x: x, y: 16.5), controlPoint1: NSPoint(x: x + 1.4, y: 14.2), controlPoint2: NSPoint(x: x - 1.4, y: 15.3))
            }
        }
        lines.lineWidth = 1.4
        lines.lineCapStyle = .round
        lines.lineJoinStyle = .round
        lines.stroke()
    }

    static func menuBarImage(full: Bool, label: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(full: full)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }
}
