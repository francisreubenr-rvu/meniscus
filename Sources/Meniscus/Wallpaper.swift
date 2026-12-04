import AppKit

/// Reads the current desktop picture and returns its two dominant, distinct hues, so the glass
/// can carry the same light as the wallpaper behind it.
enum Wallpaper {
    private static var cache: [URL: [NSColor]] = [:]

    /// Calls back on the main thread with two accent colours, or nil for a near-greyscale or
    /// unreadable wallpaper (the panel then keeps its default finish).
    static func accents(for screen: NSScreen, completion: @escaping ([NSColor]?) -> Void) {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { completion(nil); return }
        if let cached = cache[url] { completion(cached.isEmpty ? nil : cached); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let colors = extract(url)
            DispatchQueue.main.async {
                cache[url] = colors ?? []
                completion(colors)
            }
        }
    }

    static func invalidate() { cache.removeAll() }

    private static func extract(_ url: URL) -> [NSColor]? {
        guard let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 40
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

        // 12 hue bins, each pixel weighted by how vivid it is.
        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for i in 0..<(side * side) {
            let r = Double(px[i * 4]) / 255, g = Double(px[i * 4 + 1]) / 255, b = Double(px[i * 4 + 2]) / 255
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
            NSColor(srgbRed: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: nil)
            let w = Double(s * s * v)
            guard w > 0.02 else { continue }
            let k = min(11, Int(h * 12))
            bins[k].w += w; bins[k].r += r * w; bins[k].g += g * w; bins[k].b += b * w
        }

        let order = bins.indices.sorted { bins[$0].w > bins[$1].w }
        guard let first = order.first, bins[first].w > 4 else { return nil }
        let second = order.first { j in
            let d = abs(j - first)
            return bins[j].w > bins[first].w * 0.12 && min(d, 12 - d) >= 2
        } ?? first

        return [first, second].map { i in
            let bin = bins[i]
            let avg = NSColor(srgbRed: bin.r / bin.w, green: bin.g / bin.w, blue: bin.b / bin.w, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
            avg.getHue(&h, saturation: &s, brightness: &v, alpha: nil)
            // Keep the hue, settle saturation and brightness into a range that glows without shouting.
            return NSColor(hue: h, saturation: min(max(s, 0.5), 0.85), brightness: min(max(v, 0.72), 0.95), alpha: 1)
        }
    }
}
