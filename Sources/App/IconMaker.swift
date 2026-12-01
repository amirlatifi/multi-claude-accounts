import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Recolors Claude's own icon so each account gets the Claude logo in its own color.
enum IconMaker {
    private static var cachedBase: CGImage?
    private static var previewCache: [String: NSImage] = [:]

    /// The largest image in Claude's icon file.
    static func baseImage() -> CGImage? {
        if let cachedBase { return cachedBase }
        let url = URL(fileURLWithPath: Core.sourceAppPath + "/Contents/Resources/electron.icns")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var best: CGImage?
        for index in 0..<CGImageSourceGetCount(source) {
            if let image = CGImageSourceCreateImageAtIndex(source, index, nil), image.width > (best?.width ?? 0) {
                best = image
            }
        }
        cachedBase = best
        return best
    }

    /// Claude's icon with its colored background moved to `color`. The pale logo stays pale.
    static func recolored(to color: NSColor, size: Int) -> CGImage? {
        guard let base = baseImage(),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let target = color.usingColorSpace(.sRGB) else { return nil }
        context.interpolationQuality = .high
        context.draw(base, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let raw = context.data else { return nil }
        let pixels = raw.bindMemory(to: UInt8.self, capacity: size * size * 4)
        let count = size * size

        // Reference: the average of the strongly colored, opaque pixels is the icon's background color.
        var sumS = 0.0, sumV = 0.0, samples = 0.0
        for i in 0..<count {
            let a = Double(pixels[i * 4 + 3]) / 255
            guard a > 0.95 else { continue }
            let (_, s, v) = hsv(Double(pixels[i * 4]) / 255 / a, Double(pixels[i * 4 + 1]) / 255 / a, Double(pixels[i * 4 + 2]) / 255 / a)
            if s > 0.3 { sumS += s; sumV += v; samples += 1 }
        }
        guard samples > 0 else { return context.makeImage() }
        let refS = sumS / samples, refV = sumV / samples

        var th: CGFloat = 0, ts: CGFloat = 0, tv: CGFloat = 0, ta: CGFloat = 0
        target.getHue(&th, saturation: &ts, brightness: &tv, alpha: &ta)
        let satScale = Double(ts) / refS
        let valScale = Double(tv) / refV

        for i in 0..<count {
            let a = Double(pixels[i * 4 + 3]) / 255
            guard a > 0 else { continue }
            let (_, s, v) = hsv(Double(pixels[i * 4]) / 255 / a, Double(pixels[i * 4 + 1]) / 255 / a, Double(pixels[i * 4 + 2]) / 255 / a)
            // How much this pixel belongs to the colored background (1) versus the pale logo or shadow (0).
            let weight = min(1, s / refS)
            let newS = min(1, s * satScale)
            let newV = min(1, v * (1 + (valScale - 1) * weight))
            let (r, g, b) = rgb(Double(th), newS, newV)
            pixels[i * 4] = UInt8(max(0, min(255, r * a * 255)))
            pixels[i * 4 + 1] = UInt8(max(0, min(255, g * a * 255)))
            pixels[i * 4 + 2] = UInt8(max(0, min(255, b * a * 255)))
        }
        return context.makeImage()
    }

    /// Writes a full .icns file for the Finder, Dock and app switcher.
    @discardableResult
    static func writeICNS(color: NSColor, to url: URL) -> Bool {
        guard let large = recolored(to: color, size: 1024) else { return false }
        return writeICNS(image: large, to: url)
    }

    /// The controller's own icon: letters on a dark rounded square, so it is not mistaken for a Claude.
    @discardableResult
    static func writeMonogramICNS(_ text: String, color: NSColor, to url: URL) -> Bool {
        guard let large = monogram(text, color: color, size: 1024) else { return false }
        return writeICNS(image: large, to: url)
    }

    static func monogram(_ text: String, color: NSColor, size: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let fill = color.usingColorSpace(.sRGB) else { return nil }
        // The standard Mac icon shape: an 824-point rounded square on a 1024-point canvas.
        let unit = CGFloat(size) / 1024
        let plate = CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
        let shape = CGPath(roundedRect: plate, cornerWidth: 185 * unit, cornerHeight: 185 * unit, transform: nil)

        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 22 * unit, color: CGColor(gray: 0, alpha: 0.3))
        context.addPath(shape)
        context.setFillColor(fill.cgColor)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(shape)
        context.clip()
        let top = (fill.blended(withFraction: 0.2, of: .white) ?? fill).cgColor
        let bottom = (fill.blended(withFraction: 0.3, of: .black) ?? fill).cgColor
        if let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
        }
        context.restoreGState()

        let plain = NSFont.systemFont(ofSize: 400 * unit, weight: .heavy)
        let font = plain.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 400 * unit) } ?? plain
        let letters = NSAttributedString(string: text, attributes: [
            .font: font,
            .kern: -6 * unit,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1),
        ])
        let line = CTLineCreateWithAttributedString(letters)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: plate.midX - bounds.midX, y: plate.midY - bounds.midY)
        CTLineDraw(line, context)
        return context.makeImage()
    }

    private static func writeICNS(image large: CGImage, to url: URL) -> Bool {
        let sizes = [16, 32, 128, 256, 512, 1024]
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.icns.identifier as CFString, sizes.count, nil) else { return false }
        for size in sizes {
            guard let scaled = resized(large, to: size) else { return false }
            CGImageDestinationAddImage(destination, scaled, nil)
        }
        return CGImageDestinationFinalize(destination)
    }

    /// Small recolored icon for lists and the color picker preview.
    static func preview(hex: String, points: CGFloat = 64) -> NSImage {
        if let hit = previewCache[hex] { return hit }
        let image: NSImage
        if let cg = recolored(to: NSColor(hex: hex), size: 256) {
            image = NSImage(cgImage: cg, size: NSSize(width: points, height: points))
        } else {
            image = NSWorkspace.shared.icon(forFile: Core.sourceAppPath)
        }
        previewCache[hex] = image
        return image
    }

    /// Colored letter for the menu bar: which account is in front.
    static func badge(letter: String, hex: String) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor(hex: hex).setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4.5, yRadius: 4.5).fill()
            let text = NSAttributedString(string: letter, attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor.white,
            ])
            let bounds = text.size()
            text.draw(at: NSPoint(x: (rect.width - bounds.width) / 2, y: (rect.height - bounds.height) / 2))
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func resized(_ image: CGImage, to size: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        return context.makeImage()
    }

    private static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let r = min(1, r), g = min(1, g), b = min(1, b)
        let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
        var h = 0.0
        if delta > 0 {
            if maxC == r { h = ((g - b) / delta).truncatingRemainder(dividingBy: 6) }
            else if maxC == g { h = (b - r) / delta + 2 }
            else { h = (r - g) / delta + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, maxC == 0 ? 0 : delta / maxC, maxC)
    }

    private static func rgb(_ h: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
        let i = floor(h * 6), f = h * 6 - i
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch Int(i) % 6 {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}

extension NSColor {
    convenience init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))).scanHexInt64(&value)
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}
