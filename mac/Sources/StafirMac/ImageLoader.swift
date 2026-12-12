import AppKit
import Photos
import ImageIO
import AVFoundation
import StafirStore

/** Carica anteprime e immagini (dalla libreria Foto o dai file), con una cache in memoria. */
final class ImageLoader: @unchecked Sendable {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, CGImage>()
    private let manager = PHCachingImageManager()

    init() { cache.countLimit = 4000; cache.totalCostLimit = 600 * 1024 * 1024 }

    func cached(_ item: MediaItem, maxPixel: Int) -> CGImage? {
        cache.object(forKey: "\(item.key)#\(item.dateModified)#\(maxPixel)" as NSString)
    }

    /** Immagine con il lato lungo di circa [maxPixel] pixel, già raddrizzata. Sincrona: chiamarla fuori dal thread principale. */
    func image(_ item: MediaItem, maxPixel: Int) -> CGImage? {
        let key = "\(item.key)#\(item.dateModified)#\(maxPixel)" as NSString
        if let c = cache.object(forKey: key) { return c }
        let img: CGImage?
        if let id = item.assetId { img = photoKitImage(id, maxPixel: maxPixel, video: item.isVideo) }
        else if let path = item.filePath {
            let url = URL(fileURLWithPath: path)
            img = item.isVideo ? Self.videoFrame(url: url, maxPixel: maxPixel, durationMs: item.durationMs)
                               : Self.fileThumbnail(url: url, maxPixel: maxPixel)
        } else { img = nil }
        if let i = img { cache.setObject(i, forKey: key, cost: i.bytesPerRow * i.height) }
        return img
    }

    func load(_ item: MediaItem, maxPixel: Int) async -> CGImage? {
        if let c = cached(item, maxPixel: maxPixel) { return c }
        return await Task.detached(priority: .userInitiated) { self.image(item, maxPixel: maxPixel) }.value
    }

    private func photoKitImage(_ id: String, maxPixel: Int, video: Bool) -> CGImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let o = PHImageRequestOptions()
        o.isSynchronous = true
        o.deliveryMode = .highQualityFormat
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = maxPixel > 1024
        var out: CGImage?
        let size = CGSize(width: maxPixel, height: maxPixel)
        manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: o) { img, _ in
            out = img?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return out
    }

    static func fileThumbnail(url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func videoFrame(url: URL, maxPixel: Int, durationMs: Int64) -> CGImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let t = CMTime(seconds: min(1.0, Double(max(durationMs, 0)) / 2000.0), preferredTimescale: 600)
        return try? gen.copyCGImage(at: t, actualTime: nil)
    }

    /** Il file originale sul disco (per i file) o una copia esportata dalla libreria Foto (per condividere). */
    func fileURL(_ item: MediaItem) async -> URL? {
        if let p = item.filePath { return URL(fileURLWithPath: p) }
        guard let id = item.assetId, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let resources = PHAssetResource.assetResources(for: asset)
        guard let r = resources.first(where: { $0.type == .photo || $0.type == .video || $0.type == .fullSizePhoto }) ?? resources.first else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Stafir-condivisi", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(r.originalFilename)
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        let o = PHAssetResourceRequestOptions(); o.isNetworkAccessAllowed = true
        do {
            try await PHAssetResourceManager.default().writeData(for: r, toFile: dest, options: o)
            return dest
        } catch { return nil }
    }

    /** Video da riprodurre. */
    func playerItem(_ item: MediaItem) async -> AVPlayerItem? {
        if let p = item.filePath { return AVPlayerItem(url: URL(fileURLWithPath: p)) }
        guard let id = item.assetId, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        return await withCheckedContinuation { c in
            let o = PHVideoRequestOptions(); o.isNetworkAccessAllowed = true; o.deliveryMode = .automatic
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: o) { item, _ in c.resume(returning: item) }
        }
    }
}
