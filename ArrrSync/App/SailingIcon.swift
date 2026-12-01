import AppKit

/// Menu bar frames of the sailboat rocking on a small wave while a job runs, plus the same boat at rest.
/// Drawn as vector paths, which stay sharp when rotated. Template images, so the menu bar tints them
/// for light and dark appearances.
enum SailingIcon {
    static let count = 16
    /// Time per frame. 16 frames make one two-second swell.
    static let interval: Duration = .milliseconds(125)
    static let frames: [NSImage] = (0..<count).map { draw(phase: Double($0) / Double(count), moving: true) }
    static let rest = draw(phase: 0, moving: false)

    private static func draw(phase: Double, moving: Bool) -> NSImage {
        let swell = phase * 2 * .pi
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let water = 2.6, height = 0.9, wavelength = 6.0
            // The wave moves one wavelength per cycle, right to left, so the loop is seamless.
            let shift = phase * wavelength
            let wave = NSBezierPath()
            wave.lineWidth = 1.2; wave.lineCapStyle = .round; wave.lineJoinStyle = .round
            var x = 1.5
            wave.move(to: NSPoint(x: x, y: water + height * sin((x + shift) / wavelength * 2 * .pi)))
            while x < 16.5 {
                x += 0.5
                wave.line(to: NSPoint(x: x, y: water + height * sin((x + shift) / wavelength * 2 * .pi)))
            }
            wave.stroke()

            // Rock around the keel and bob a little, a quarter cycle apart.
            let transform = NSAffineTransform()
            transform.translateX(by: 9, yBy: water + 1.5 + (moving ? 0.4 * cos(swell) : 0))
            transform.rotate(byDegrees: moving ? 7 * sin(swell) : 0)
            let boat = NSBezierPath()
            // Hull
            boat.move(to: NSPoint(x: -6, y: 2.6)); boat.line(to: NSPoint(x: 6, y: 2.6))
            boat.curve(to: NSPoint(x: 3.4, y: 0), controlPoint1: NSPoint(x: 5.2, y: 1.1), controlPoint2: NSPoint(x: 4.5, y: 0))
            boat.line(to: NSPoint(x: -3.4, y: 0))
            boat.curve(to: NSPoint(x: -6, y: 2.6), controlPoint1: NSPoint(x: -4.5, y: 0), controlPoint2: NSPoint(x: -5.2, y: 1.1))
            boat.close()
            // Mast
            boat.move(to: NSPoint(x: 0, y: 2.6)); boat.line(to: NSPoint(x: 0, y: 13))
            // Mainsail, bellied by the wind
            boat.move(to: NSPoint(x: 1.3, y: 12.4))
            boat.curve(to: NSPoint(x: 5.6, y: 4.3), controlPoint1: NSPoint(x: 4.6, y: 10.2), controlPoint2: NSPoint(x: 5.8, y: 7))
            boat.line(to: NSPoint(x: 1.3, y: 4.3)); boat.close()
            // Jib
            boat.move(to: NSPoint(x: -1.3, y: 11.2)); boat.line(to: NSPoint(x: -4.8, y: 4.3)); boat.line(to: NSPoint(x: -1.3, y: 4.3)); boat.close()
            boat.transform(using: transform as AffineTransform)
            boat.lineWidth = 1.1; boat.lineCapStyle = .round; boat.lineJoinStyle = .round
            boat.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ArrrSync"
        return image
    }
}
