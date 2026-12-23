import AppKit

enum MenuBarIcon {
    static let idle = image()
    static let reading = reader(page: nil)
    private static let turn: [NSImage] = [0.10, 0.24, 0.40, 0.55, 0.71, 0.87].map { reader(page: $0) }

    struct Animation {
        private var phase = 0

        mutating func next(active: Bool, speech: Bool, reduceMotion: Bool) -> NSImage {
            guard active, !reduceMotion else {
                phase = 0
                return active ? reading : idle
            }
            guard speech || phase != 0 else { return reading }
            defer { phase = (phase + 1) % (turn.count + 10) }
            return phase < turn.count ? turn[phase] : reading
        }
    }

    private static func reader(page: CGFloat?) -> NSImage {
        let icon = NSImage(size: idle.size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            let angle = (page ?? 0) * .pi
            let tilt = sin(angle) * 0.55
            context.fillEllipse(in: CGRect(x: 8 - tilt, y: 0.4 + tilt * 0.6, width: 4, height: 4))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            for side: CGFloat in [-1, 1] {
                context.saveGState()
                context.translateBy(x: 10, y: 0)
                context.scaleBy(x: side, y: 1)
                context.move(to: CGPoint(x: 0, y: 5.4))
                context.addLine(to: CGPoint(x: 6.7, y: 5.4))
                context.addLine(to: CGPoint(x: 7.6, y: 7.5))
                context.addQuadCurve(to: CGPoint(x: 0, y: 9.4), control: CGPoint(x: 3, y: 7.4))
                context.fillPath()
                context.move(to: CGPoint(x: 0.55, y: 10.6))
                context.addQuadCurve(to: CGPoint(x: 8, y: 8.6), control: CGPoint(x: 4.4, y: 8.6))
                context.addLine(to: CGPoint(x: 8, y: 14.8))
                context.addQuadCurve(to: CGPoint(x: 0.55, y: 17.2), control: CGPoint(x: 4.3, y: 14.9))
                context.fillPath()
                context.fillEllipse(in: CGRect(x: 6.9, y: 10.6, width: 2.7, height: 3.4))
                context.restoreGState()
            }
            if page != nil {
                let edge = 10 + cos(angle) * 7.1
                let lift = sin(angle) * 3.4
                let sheet = CGMutablePath()
                sheet.move(to: CGPoint(x: 10, y: 16.8))
                sheet.addQuadCurve(to: CGPoint(x: edge, y: 14.8 - lift), control: CGPoint(x: 12, y: 14.5 - lift))
                sheet.addLine(to: CGPoint(x: edge, y: 8.6 - lift))
                sheet.addQuadCurve(to: CGPoint(x: 10, y: 10.6), control: CGPoint(x: 12, y: 8.3 - lift))
                sheet.closeSubpath()
                context.addPath(sheet)
                context.setBlendMode(.clear)
                context.setLineWidth(2.1)
                context.setLineJoin(.round)
                context.strokePath()
                context.setBlendMode(.normal)
                context.addPath(sheet)
                context.fillPath()
            }
            context.endTransparencyLayer()
            return true
        }
        icon.isTemplate = true
        return icon
    }

    private static func image() -> NSImage {
        let icon = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            context.fillEllipse(in: CGRect(x: 8.8, y: 0.8, width: 2.4, height: 2.4))

            context.move(to: CGPoint(x: 3, y: 5))
            context.addLine(to: CGPoint(x: 17, y: 5))
            context.addLine(to: CGPoint(x: 17, y: 9))
            context.addLine(to: CGPoint(x: 16.25, y: 9))
            context.addQuadCurve(to: CGPoint(x: 13, y: 6.5), control: CGPoint(x: 15.5, y: 6.5))
            context.addLine(to: CGPoint(x: 11.5, y: 6.5))
            context.addLine(to: CGPoint(x: 11.5, y: 9.5))
            context.addLine(to: CGPoint(x: 10, y: 11))
            context.addLine(to: CGPoint(x: 8.5, y: 9.5))
            context.addLine(to: CGPoint(x: 8.5, y: 6.5))
            context.addLine(to: CGPoint(x: 7, y: 6.5))
            context.addQuadCurve(to: CGPoint(x: 3.75, y: 9), control: CGPoint(x: 4.5, y: 6.5))
            context.addLine(to: CGPoint(x: 3, y: 9))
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
