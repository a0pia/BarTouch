import AppKit
import ImageIO
import QuickLookThumbnailing

/// Küçük resim ve dosya simgesi önbelleği.
///
/// Pano satırındaki 34 pt'lik küçük resim önceden her çizimde `NSImage(data:)` ile tam çözünürlükte
/// açılıyordu (800 px'lik bir görsel bellekte ~2,5 MB). Burada görsel bir kez, gereken boyutta
/// küçültülerek üretilir; dosya/uygulama simgeleri de her çizimde yeniden istenmez.
@MainActor
enum ImageCache {
    private static let thumbnails: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    private static let icons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 200
        return cache
    }()

    /// Görsel verisinden en fazla `maxPixel` piksellik küçük resim (Retina için 2×).
    static func thumbnail(key: String, data: Data, maxPixel: Int = 96) -> NSImage? {
        let cacheKey = "\(key)-\(maxPixel)" as NSString
        if let cached = thumbnails.object(forKey: cacheKey) { return cached }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
        thumbnails.setObject(image, forKey: cacheKey)
        return image
    }

    /// Finder simgesi (uygulama, dosya, klasör).
    static func icon(forPath path: String) -> NSImage {
        if let cached = icons.object(forKey: path as NSString) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons.setObject(icon, forKey: path as NSString)
        return icon
    }

    // MARK: - Dosya önizlemeleri

    private static let previews: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()
    private static var pendingPreviews: Set<String> = []
    /// Quick Look'un küçük resim üretemediği dosyalar; her çizimde yeniden denenmez.
    private static var failedPreviews: Set<String> = []

    /// Dosyanın Quick Look küçük resmi (görsel, PDF, video, belge içeriği). Henüz hazır değilse nil döner,
    /// arka planda üretir ve hazır olunca `onReady` çağrılır.
    static func preview(forPath path: String, size: CGFloat, onReady: @escaping @MainActor @Sendable () -> Void) -> NSImage? {
        let key = "\(path)-\(Int(size))"
        if let cached = previews.object(forKey: key as NSString) { return cached }
        guard !failedPreviews.contains(key), !pendingPreviews.contains(key) else { return nil }
        pendingPreviews.insert(key)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: size, height: size),
                                                   scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
            let image = rep?.nsImage
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // Önbellek görseli atarsa yeniden üretilebilsin diye "bekliyor" işareti kaldırılır.
                    pendingPreviews.remove(key)
                    if let image { previews.setObject(image, forKey: key as NSString) } else { failedPreviews.insert(key) }
                    onReady()
                }
            }
        }
        return nil
    }

    /// Dosyayı varsayılan olarak açan uygulamanın simgesi (ör. Excel, Önizleme).
    static func defaultAppIcon(forPath path: String) -> NSImage? {
        // LaunchServices sorgusu eşzamanlı; uzantı başına bir kez yapılır.
        let ext = (path as NSString).pathExtension.lowercased()
        let key = ext.isEmpty ? path : ext
        if let cached = defaultApps[key] { return cached.map { icon(forPath: $0) } }
        let app = NSWorkspace.shared.urlForApplication(toOpen: URL(fileURLWithPath: path))?.path
        defaultApps[key] = .some(app)
        return app.map { icon(forPath: $0) }
    }

    private static var defaultApps: [String: String?] = [:]
}
