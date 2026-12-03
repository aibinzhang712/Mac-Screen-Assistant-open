import Cocoa

enum AppIcon {
    static func load(from bundle: Bundle = .main) -> NSImage? {
        guard let name = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
              let url = bundle.url(forResource: (name as NSString).deletingPathExtension,
                                   withExtension: (name as NSString).pathExtension.isEmpty ? "icns" : (name as NSString).pathExtension)
        else { return nil }
        // Read our resource directly, without a shared NSImage/LaunchServices name lookup.
        return NSImage(contentsOf: url)
    }
    static func apply() {
        guard let image = load() else { return }
        NSApp.applicationIconImage = image
        NSApp.dockTile.display()
    }

    static func statusBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            func makeSquirclePath(center: CGPoint, halfSize: CGFloat, exponent: CGFloat) -> CGPath {
                let path = CGMutablePath()
                let steps = 240
                let p = 2.0 / exponent
                for i in 0..<steps {
                    let t = (CGFloat(i) / CGFloat(steps)) * (.pi * 2.0)
                    let ct = cos(t)
                    let st = sin(t)
                    let x = center.x + halfSize * (ct >= 0 ? 1 : -1) * pow(abs(ct), p)
                    let y = center.y + halfSize * (st >= 0 ? 1 : -1) * pow(abs(st), p)
                    let point = CGPoint(x: x, y: y)
                    if i == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }
                path.closeSubpath()
                return path
            }

            func makeScallopedPath(center: CGPoint, baseRadius: CGFloat, amplitude: CGFloat) -> CGPath {
                let path = CGMutablePath()
                let steps = 180
                for i in 0..<steps {
                    let theta = (CGFloat(i) / CGFloat(steps)) * (.pi * 2.0)
                    let radius = baseRadius * (1.0 + amplitude * cos(6.0 * (theta - (.pi / 2.0))))
                    let point = CGPoint(
                        x: center.x + radius * cos(theta),
                        y: center.y + radius * sin(theta)
                    )
                    if i == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }
                path.closeSubpath()
                return path
            }

            let badgeCenter = CGPoint(x: 9.0, y: 9.0)
            let badgeHalfSize: CGFloat = 7.35
            let squircleExponent: CGFloat = 4.2

            let headCenter = CGPoint(x: 7.85, y: 10.60)
            let handleAngle: CGFloat = -56.0 * .pi / 180.0
            let headBaseRadius: CGFloat = 3.20
            let headLobeAmplitude: CGFloat = 0.142
            let collarOffset: CGFloat = 0.92
            let collarAmplitude: CGFloat = 0.130
            let handleLength: CGFloat = 7.30
            let handleWidth: CGFloat = 2.18

            let handleEnd = CGPoint(
                x: headCenter.x + handleLength * cos(handleAngle),
                y: headCenter.y + handleLength * sin(handleAngle)
            )

            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(makeSquirclePath(center: badgeCenter, halfSize: badgeHalfSize, exponent: squircleExponent))
            ctx.fillPath()

            ctx.setBlendMode(.clear)
            ctx.setLineCap(.round)
            ctx.setLineWidth(handleWidth)
            ctx.move(to: headCenter)
            ctx.addLine(to: handleEnd)
            ctx.strokePath()

            ctx.setBlendMode(.normal)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(makeScallopedPath(center: headCenter, baseRadius: headBaseRadius + collarOffset, amplitude: collarAmplitude))
            ctx.fillPath()

            ctx.setBlendMode(.clear)
            ctx.addPath(makeScallopedPath(center: headCenter, baseRadius: headBaseRadius, amplitude: headLobeAmplitude))
            ctx.fillPath()

            ctx.endTransparencyLayer()
            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "屏幕助手"
        return image
    }
}
