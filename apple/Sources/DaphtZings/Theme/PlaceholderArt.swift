import AppKit
import DaphtZingsCore

/// Original generated marquee / title card, used wherever real artwork is missing.
enum PlaceholderArt {
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 256
        return c
    }()

    static func render(title: String, category: GameCategory, size: CGSize) -> NSImage {
        let w = max(32, Int(size.width.rounded()))
        let h = max(32, Int(size.height.rounded()))
        let key = "\(category.rawValue)|\(title)|\(w)x\(h)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image = draw(title: title, category: category, width: w, height: h)
        cache.setObject(image, forKey: key)
        return image
    }

    // MARK: Drawing

    private static func draw(title: String, category: GameCategory, width w: Int, height h: Int) -> NSImage {
        let pixelSize = NSSize(width: w, height: h)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let gctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return NSImage(size: pixelSize)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gctx
        defer { NSGraphicsContext.restoreGraphicsState() }

        let W = CGFloat(w), H = CGFloat(h)
        let rect = NSRect(x: 0, y: 0, width: W, height: H)
        let base = category.themeNSColor
        let dark = base.blended(withFraction: 0.86, of: .black) ?? .black
        let mid = base.blended(withFraction: 0.58, of: .black) ?? .black
        let bright = base.blended(withFraction: 0.35, of: .white) ?? base

        // 1. Gradient base
        NSGradient(colors: [dark, mid, dark.blended(withFraction: 0.5, of: .black) ?? .black])?
            .draw(in: rect, angle: -32)

        // 2. Soft glow behind the ring
        let ringCenter = NSPoint(x: W * 0.80, y: H * 0.52)
        let ringR = H * 0.66
        NSGradient(starting: base.withAlphaComponent(0.40), ending: base.withAlphaComponent(0))?
            .draw(fromCenter: ringCenter, radius: 0, toCenter: ringCenter, radius: ringR * 1.5, options: [])

        // 3. Laserdisc ring motif
        let lineW = max(1, H * 0.0045)
        for i in 0..<16 {
            let t = CGFloat(i) / 15
            let r = ringR * (0.22 + 0.78 * t)
            let path = NSBezierPath(ovalIn: NSRect(x: ringCenter.x - r, y: ringCenter.y - r, width: r * 2, height: r * 2))
            path.lineWidth = lineW
            base.withAlphaComponent(0.06 + 0.10 * (1 - t)).setStroke()
            path.stroke()
        }
        // outer rim
        let rim = NSBezierPath(ovalIn: NSRect(x: ringCenter.x - ringR, y: ringCenter.y - ringR, width: ringR * 2, height: ringR * 2))
        rim.lineWidth = lineW * 2
        bright.withAlphaComponent(0.35).setStroke()
        rim.stroke()
        // sheen wedges
        for (start, end) in [(20.0, 52.0), (200.0, 232.0)] {
            let wedge = NSBezierPath()
            wedge.move(to: ringCenter)
            wedge.appendArc(withCenter: ringCenter, radius: ringR * 0.98, startAngle: CGFloat(start), endAngle: CGFloat(end))
            wedge.close()
            NSColor.white.withAlphaComponent(0.06).setFill()
            wedge.fill()
        }
        // hub + spindle hole
        let hubR = ringR * 0.20
        let hub = NSBezierPath(ovalIn: NSRect(x: ringCenter.x - hubR, y: ringCenter.y - hubR, width: hubR * 2, height: hubR * 2))
        NSColor.black.withAlphaComponent(0.55).setFill()
        hub.fill()
        hub.lineWidth = lineW * 1.5
        bright.withAlphaComponent(0.55).setStroke()
        hub.stroke()
        let holeR = ringR * 0.045
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: ringCenter.x - holeR, y: ringCenter.y - holeR, width: holeR * 2, height: holeR * 2)).fill()

        // 4. Title text (neon outline)
        let textRect = NSRect(x: W * 0.08, y: H * 0.20, width: W * 0.84, height: H * 0.60)
        let text = title.uppercased()
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byWordWrapping
        para.lineHeightMultiple = 0.92

        var fontSize = H * 0.24
        var attrs = titleAttributes(size: fontSize, para: para, color: bright, stroke: 0)
        while fontSize > H * 0.05 {
            attrs = titleAttributes(size: fontSize, para: para, color: bright, stroke: 0)
            let box = (text as NSString).boundingRect(with: textRect.size, options: [.usesLineFragmentOrigin], attributes: attrs)
            if box.height <= textRect.height && box.width <= textRect.width + 1 { break }
            fontSize *= 0.92
        }
        let measure = (text as NSString).boundingRect(with: textRect.size, options: [.usesLineFragmentOrigin],
                                                       attributes: titleAttributes(size: fontSize, para: para, color: bright, stroke: 0))
        let drawRect = NSRect(x: textRect.minX, y: textRect.midY - measure.height / 2, width: textRect.width, height: measure.height)

        // dark underlay for legibility
        var under = titleAttributes(size: fontSize, para: para, color: bright, stroke: 0)
        under[.foregroundColor] = NSColor.black.withAlphaComponent(0.45)
        (text as NSString).draw(with: drawRect, options: [.usesLineFragmentOrigin], attributes: under)

        // glow pass
        NSGraphicsContext.saveGraphicsState()
        let glow = NSShadow()
        glow.shadowColor = base.withAlphaComponent(0.95)
        glow.shadowBlurRadius = H * 0.035
        glow.shadowOffset = .zero
        glow.set()
        (text as NSString).draw(with: drawRect, options: [.usesLineFragmentOrigin],
                                attributes: titleAttributes(size: fontSize, para: para, color: base, stroke: 4.5))
        NSGraphicsContext.restoreGraphicsState()

        // bright core pass
        (text as NSString).draw(with: drawRect, options: [.usesLineFragmentOrigin],
                                attributes: titleAttributes(size: fontSize, para: para, color: NSColor.white.blended(withFraction: 0.25, of: base) ?? .white, stroke: 1.6))

        // 5. Category label
        let labelPara = NSMutableParagraphStyle()
        labelPara.alignment = .center
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: max(8, H * 0.05), weight: .bold),
            .foregroundColor: bright.withAlphaComponent(0.9),
            .kern: H * 0.012,
            .paragraphStyle: labelPara
        ]
        (category.displayName.uppercased() as NSString).draw(
            with: NSRect(x: W * 0.05, y: H * 0.07, width: W * 0.90, height: H * 0.08),
            options: [.usesLineFragmentOrigin], attributes: labelAttrs)

        // 6. Neon frame
        let inset = H * 0.035
        let frame = NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: H * 0.04, yRadius: H * 0.04)
        NSGraphicsContext.saveGraphicsState()
        let frameGlow = NSShadow()
        frameGlow.shadowColor = base.withAlphaComponent(0.9)
        frameGlow.shadowBlurRadius = H * 0.02
        frameGlow.shadowOffset = .zero
        frameGlow.set()
        frame.lineWidth = max(1.5, H * 0.011)
        base.withAlphaComponent(0.9).setStroke()
        frame.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let inner = NSBezierPath(roundedRect: rect.insetBy(dx: inset * 1.9, dy: inset * 1.9), xRadius: H * 0.025, yRadius: H * 0.025)
        inner.lineWidth = max(1, H * 0.004)
        bright.withAlphaComponent(0.28).setStroke()
        inner.stroke()

        // 7. Vignette + scanlines
        NSGradient(starting: NSColor.black.withAlphaComponent(0), ending: NSColor.black.withAlphaComponent(0.55))?
            .draw(fromCenter: NSPoint(x: W / 2, y: H / 2), radius: min(W, H) * 0.35,
                  toCenter: NSPoint(x: W / 2, y: H / 2), radius: max(W, H) * 0.75, options: [])
        let step = max(3, h / 110)
        NSColor.black.withAlphaComponent(0.16).setFill()
        var y = 0
        while y < h {
            NSRect(x: 0, y: CGFloat(y), width: W, height: max(1, CGFloat(step) / 3)).fill()
            y += step
        }

        let image = NSImage(size: pixelSize)
        image.addRepresentation(rep)
        return image
    }

    private static func titleAttributes(size: CGFloat, para: NSParagraphStyle, color: NSColor, stroke: CGFloat) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [
            .font: roundedFont(size: size, weight: .heavy),
            .paragraphStyle: para,
            .kern: size * 0.02
        ]
        if stroke > 0 {
            // Positive stroke width = outline only, no fill.
            a[.strokeWidth] = stroke
            a[.strokeColor] = color
            a[.foregroundColor] = color
        } else {
            a[.foregroundColor] = color
        }
        return a
    }

    private static func roundedFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: desc, size: size) {
            return f
        }
        return base
    }
}
