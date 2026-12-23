import AppKit

enum MenuBarIcon {
    static let idle = image(radius: 1.25)
    static let frames = [1.6, 1.8, 2.0, 1.8, 1.6, 1.35, 1.1, 1.35].map { image(radius: $0) }

    private static func image(radius: CGFloat) -> NSImage {
        let icon = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            context.fillEllipse(in: CGRect(x: 10 - radius, y: 2 - radius, width: 2 * radius, height: 2 * radius))

            context.move(to: CGPoint(x: 3, y: 5))
            context.addLine(to: CGPoint(x: 17, y: 5))
            context.addLine(to: CGPoint(x: 17.5, y: 9))
            context.addLine(to: CGPoint(x: 16.25, y: 9))
            context.addQuadCurve(to: CGPoint(x: 13, y: 6.5), control: CGPoint(x: 15.5, y: 6.5))
            context.addLine(to: CGPoint(x: 11.5, y: 6.5))
            context.addLine(to: CGPoint(x: 11.5, y: 9.5))
            context.addLine(to: CGPoint(x: 10, y: 11))
            context.addLine(to: CGPoint(x: 8.5, y: 9.5))
            context.addLine(to: CGPoint(x: 8.5, y: 6.5))
            context.addLine(to: CGPoint(x: 7, y: 6.5))
            context.addQuadCurve(to: CGPoint(x: 3.75, y: 9), control: CGPoint(x: 4.5, y: 6.5))
            context.addLine(to: CGPoint(x: 2.5, y: 9))
            context.fillPath()

            context.move(to: CGPoint(x: 4.5, y: 9.5))
            context.addQuadCurve(to: CGPoint(x: 15.75, y: 17.5), control: CGPoint(x: 8.5, y: 16.25))
            context.addLine(to: CGPoint(x: 17.75, y: 15))
            context.addQuadCurve(to: CGPoint(x: 5.75, y: 8.75), control: CGPoint(x: 10.5, y: 14))
            context.fillPath()
            context.move(to: CGPoint(x: 13.25, y: 8.5))
            context.addLine(to: CGPoint(x: 15.5, y: 9.75))
            context.addQuadCurve(to: CGPoint(x: 2.5, y: 17.5), control: CGPoint(x: 11, y: 16.5))
            context.addLine(to: CGPoint(x: 2, y: 16.25))
            context.addQuadCurve(to: CGPoint(x: 13.25, y: 8.5), control: CGPoint(x: 9.5, y: 14))
            context.fillPath()
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
