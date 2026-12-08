import AppKit
import ImageIO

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
}
