import AppKit

/// Statically cached 18×18pt template Menu Bar icon of the Kofi mascot silhouette.
@MainActor
enum KofiMenuBarIcon {
    private static let idleImage: NSImage = render(connected: false)
    private static let connectedImage: NSImage = render(connected: true)

    static func image(connected: Bool) -> NSImage {
        connected ? connectedImage : idleImage
    }

    private static func render(connected: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            ctx.saveGState()
            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)

            // 1. Egg/bean plush body silhouette (centered slightly lower for optical balance)
            let bodyPath = CGMutablePath()
            // Start at bottom center, trace cute plump bean/egg silhouette
            bodyPath.move(to: CGPoint(x: 9.0, y: 1.8))
            bodyPath.addCurve(
                to: CGPoint(x: 3.1, y: 7.4),
                control1: CGPoint(x: 5.0, y: 1.8),
                control2: CGPoint(x: 3.1, y: 4.1)
            )
            bodyPath.addCurve(
                to: CGPoint(x: 9.0, y: 15.8),
                control1: CGPoint(x: 3.1, y: 12.2),
                control2: CGPoint(x: 5.5, y: 15.8)
            )
            bodyPath.addCurve(
                to: CGPoint(x: 14.9, y: 7.4),
                control1: CGPoint(x: 12.5, y: 15.8),
                control2: CGPoint(x: 14.9, y: 12.2)
            )
            bodyPath.addCurve(
                to: CGPoint(x: 9.0, y: 1.8),
                control1: CGPoint(x: 14.9, y: 4.1),
                control2: CGPoint(x: 13.0, y: 1.8)
            )
            bodyPath.closeSubpath()

            // Tiny stubby side arms
            let leftArm = CGPath(
                roundedRect: CGRect(x: 1.6, y: 6.0, width: 2.5, height: 2.4),
                cornerWidth: 1.2,
                cornerHeight: 1.2,
                transform: nil
            )
            let rightArm = CGPath(
                roundedRect: CGRect(x: 13.9, y: 6.0, width: 2.5, height: 2.4),
                cornerWidth: 1.2,
                cornerHeight: 1.2,
                transform: nil
            )

            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(bodyPath)
            ctx.addPath(leftArm)
            ctx.addPath(rightArm)
            ctx.fillPath()

            // 2. Cutouts using .clear blend mode so template rendering shows crisp negative space
            ctx.setBlendMode(.clear)

            // Mocha dome cap curve (subtle arc separating head dome from face)
            ctx.setLineWidth(1.05)
            ctx.setLineCap(.round)
            let capCurve = CGMutablePath()
            capCurve.move(to: CGPoint(x: 4.1, y: 11.4))
            capCurve.addQuadCurve(to: CGPoint(x: 13.9, y: 11.4), control: CGPoint(x: 9.0, y: 13.2))
            ctx.addPath(capCurve)
            ctx.strokePath()

            // Two cute oval eye cutouts
            ctx.fillEllipse(in: CGRect(x: 5.7, y: 7.4, width: 1.85, height: 2.15))
            ctx.fillEllipse(in: CGRect(x: 10.45, y: 7.4, width: 1.85, height: 2.15))

            // Tiny U-smile cutout
            ctx.setLineWidth(1.1)
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: 7.75, y: 6.25))
            smile.addQuadCurve(to: CGPoint(x: 10.25, y: 6.25), control: CGPoint(x: 9.0, y: 4.85))
            ctx.addPath(smile)
            ctx.strokePath()

            ctx.restoreGState()

            // 3. Connected status indicator dot at top-right corner
            if connected {
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.fillEllipse(in: CGRect(x: 12.6, y: 12.6, width: 5.2, height: 5.2))
                ctx.restoreGState()

                ctx.saveGState()
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: 13.6, y: 13.6, width: 3.4, height: 3.4))
                ctx.restoreGState()
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}
