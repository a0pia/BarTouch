import AppKit
import SwiftUI

/// Kapaktan çıkarılan renkler: 3×3 ızgara (MeshGradient için) ve tek bir vurgu rengi.
struct ArtworkPalette: Equatable {
    /// Soldan sağa, yukarıdan aşağı 9 renk.
    var grid: [Color]
    var accent: Color
    var accentNS: NSColor
}

/// Kapakları bir kez indirir; şerit ve kart aynı görseli paylaşır. Her kapak için renk paleti çıkarır.
@MainActor
final class ArtworkStore: ObservableObject {
    static let shared = ArtworkStore()

    @Published private(set) var images: [URL: NSImage] = [:]
    @Published private(set) var palettes: [URL: ArtworkPalette] = [:]
    private var loading: Set<URL> = []
    private var order: [URL] = []
    private var failedAt: [URL: Date] = [:]
    private let limit = 24

    func load(_ url: URL?) {
        guard let url, images[url] == nil, !loading.contains(url),
              Date().timeIntervalSince(failedAt[url] ?? .distantPast) > 60 else { return }
        loading.insert(url)
        Task {
            defer { loading.remove(url) }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = NSImage(data: data) else { failedAt[url] = Date(); return }
            let palette = await Task.detached(priority: .utility) { Self.palette(from: data) }.value
            images[url] = image
            if let palette { palettes[url] = palette }
            order.append(url)
            while order.count > limit {
                let old = order.removeFirst()
                images[old] = nil
                palettes[old] = nil
            }
        }
    }

    func palette(for url: URL?) -> ArtworkPalette? { url.flatMap { palettes[$0] } }

    /// Görseli 3×3 piksele küçültüp her bölgenin ortalama rengini alır.
    nonisolated static func palette(from data: Data) -> ArtworkPalette? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let n = 3
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                      bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return nil }

        var colors: [NSColor] = []
        for i in 0..<(n * n) {
            let r = CGFloat(pixels[i * 4]) / 255, g = CGFloat(pixels[i * 4 + 1]) / 255, b = CGFloat(pixels[i * 4 + 2]) / 255
            let c = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            // Degradenin canlı görünmesi için doygunluğu biraz artır.
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            c.usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            colors.append(NSColor(hue: h, saturation: min(1, s * 1.25), brightness: max(0.18, v), alpha: 1))
        }

        // Vurgu: en doygun ve parlak bölge; siyah çentik üstünde okunur olsun diye parlaklığı yükseltilir.
        func score(_ c: NSColor) -> CGFloat {
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            return s * 0.7 + v * 0.3
        }
        let best = colors.max { score($0) < score($1) } ?? .white
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        best.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        let accent = s < 0.15
            ? NSColor(white: 0.92, alpha: 1)
            : NSColor(hue: h, saturation: min(1, max(0.45, s)), brightness: max(0.85, v), alpha: 1)

        return ArtworkPalette(grid: colors.map { Color(nsColor: $0) }, accent: Color(nsColor: accent), accentNS: accent)
    }
}

/// Önbellekten gelen kapak görseli.
struct ArtworkImage<Placeholder: View>: View {
    let url: URL?
    @ViewBuilder var placeholder: Placeholder
    @ObservedObject private var store = ArtworkStore.shared

    var body: some View {
        Group {
            if let url, let image = store.images[url] {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                placeholder
            }
        }
        .onAppear { store.load(url) }
        .onChange(of: url) { _, new in store.load(new) }
    }
}

/// Kapak renklerinden yavaşça akan arka plan: macOS 15+ MeshGradient, öncesinde doğrusal degrade.
struct ArtworkBackdrop: View {
    let palette: ArtworkPalette
    var animating = true
    @ObservedObject private var motion = MotionPolicy.shared

    var body: some View {
        if #available(macOS 15.0, *) {
            TimelineView(.animation(minimumInterval: 1 / 120, paused: !(animating && motion.allowsAmbient))) { context in
                let t = Float(context.date.timeIntervalSinceReferenceDate)
                MeshGradient(width: 3, height: 3, points: meshPoints(t), colors: palette.grid,
                             smoothsColors: true)
            }
        } else {
            LinearGradient(colors: [palette.grid[0], palette.grid[4], palette.grid[8]],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    /// Kenar noktaları sabit; iç ve kenar ortası noktaları yavaşça dolaşır.
    private func meshPoints(_ t: Float) -> [SIMD2<Float>] {
        let s = t * 0.35
        return [
            [0, 0], [0.5 + 0.12 * sin(s * 1.3), 0], [1, 0],
            [0, 0.5 + 0.15 * cos(s * 1.1)],
            [0.5 + 0.2 * sin(s), 0.5 + 0.2 * cos(s * 0.9)],
            [1, 0.5 + 0.15 * sin(s * 1.2)],
            [0, 1], [0.5 + 0.12 * cos(s * 0.8), 1], [1, 1],
        ]
    }
}
