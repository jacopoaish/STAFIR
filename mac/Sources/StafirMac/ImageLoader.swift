import AppKit
import Photos
import ImageIO
import AVFoundation
import UniformTypeIdentifiers
import StafirStore

/**
 Caricamento veloce delle immagini:
 - cache in memoria (NSCache) per anteprime e immagini grandi;
 - anteprime dei file salvate su disco in HEIC (si creano una volta, poi si aprono in ~1 ms);
 - le foto della libreria Foto usano le anteprime già pronte di Foto (PHCachingImageManager);
 - code parallele limitate ai core del chip, con richieste annullabili mentre si scorre.
 */
final class ImageLoader: @unchecked Sendable {
    static let shared = ImageLoader()

    /** Lato lungo delle anteprime salvate su disco (bastano per celle fino a 200 punti su Retina). */
    static let thumbPixel = 400

    private let cache = NSCache<NSString, CGImage>()
    let manager = PHCachingImageManager()
    private let thumbQueue = OperationQueue()
    private let bigQueue = OperationQueue()
    let thumbDir: URL

    init() {
        cache.countLimit = 6000
        cache.totalCostLimit = 1024 * 1024 * 1024
        thumbQueue.maxConcurrentOperationCount = max(4, ProcessInfo.processInfo.activeProcessorCount)
        thumbQueue.qualityOfService = .userInteractive
        bigQueue.maxConcurrentOperationCount = 3
        bigQueue.qualityOfService = .userInitiated
        manager.allowsCachingHighQualityImages = false
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        thumbDir = base.appendingPathComponent("Stafir/anteprime", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbDir, withIntermediateDirectories: true)
    }

    private func key(_ item: MediaItem, _ px: Int) -> NSString { "\(item.id)#\(item.dateModified)#\(px)" as NSString }

    /** Svuota la memoria (per misurare la velocità a freddo). */
    func clearMemory() { cache.removeAllObjects() }

    func cached(_ item: MediaItem, maxPixel: Int) -> CGImage? { cache.object(forKey: key(item, maxPixel)) }

    /** La migliore immagine già in memoria (per mostrare subito qualcosa). */
    func bestCached(_ item: MediaItem) -> CGImage? {
        for px in [3000, 1600, 1024, 800, Self.thumbPixel] { if let c = cached(item, maxPixel: px) { return c } }
        return nil
    }

    private func store(_ img: CGImage, _ item: MediaItem, _ px: Int) {
        cache.setObject(img, forKey: key(item, px), cost: img.bytesPerRow * img.height)
    }

    // MARK: Anteprime su disco

    func thumbURL(_ item: MediaItem) -> URL {
        let sub = String(format: "%02x", item.id & 0xff)
        return thumbDir.appendingPathComponent(sub, isDirectory: true).appendingPathComponent("\(item.id)-\(item.dateModified).heic")
    }

    private func readDiskThumb(_ item: MediaItem) -> CGImage? {
        let url = thumbURL(item)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /** Salva l'anteprima su disco (solo per i file: per la libreria Foto ci pensa Foto). */
    func saveDiskThumb(_ item: MediaItem, from img: CGImage) {
        guard item.filePath != nil else { return }
        let small = Self.downscale(img, maxPixel: Self.thumbPixel) ?? img
        store(small, item, Self.thumbPixel)
        let url = thumbURL(item)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    static func downscale(_ img: CGImage, maxPixel: Int) -> CGImage? {
        let w = img.width, h = img.height
        let s = Double(maxPixel) / Double(max(w, h))
        if s >= 1 { return img }
        let nw = max(1, Int(Double(w) * s)), nh = max(1, Int(Double(h) * s))
        guard let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        return ctx.makeImage()
    }

    // MARK: Caricamento

    /** Immagine con il lato lungo di circa [maxPixel] pixel, già raddrizzata. Sincrona: chiamarla fuori dal thread principale. */
    func image(_ item: MediaItem, maxPixel: Int) -> CGImage? {
        if let c = cached(item, maxPixel: maxPixel) { return c }
        if maxPixel <= Self.thumbPixel, item.filePath != nil, let d = readDiskThumb(item) {
            store(d, item, maxPixel); return d
        }
        let img: CGImage?
        if let id = item.assetId { img = photoKitImage(id, maxPixel: maxPixel) }
        else if let path = item.filePath {
            let url = URL(fileURLWithPath: path)
            img = item.isVideo ? Self.videoFrame(url: url, maxPixel: maxPixel, durationMs: item.durationMs)
                               : Self.fileThumbnail(url: url, maxPixel: maxPixel)
        } else { img = nil }
        if let i = img {
            if maxPixel <= Self.thumbPixel && item.filePath != nil { saveDiskThumb(item, from: i) }
            store(i, item, maxPixel)
        }
        return img
    }

    /** Immagine per l'analisi (1024 px): non resta in memoria, ma lascia su disco l'anteprima per la griglia. */
    func analysisImage(_ item: MediaItem) -> CGImage? {
        let px = Analyzer.workSize
        let img: CGImage?
        if let id = item.assetId { img = photoKitImage(id, maxPixel: px) }
        else if let path = item.filePath {
            let url = URL(fileURLWithPath: path)
            img = item.isVideo ? Self.videoFrame(url: url, maxPixel: px, durationMs: item.durationMs) : Self.fileThumbnail(url: url, maxPixel: px)
        } else { img = nil }
        if let i = img, item.filePath != nil, !FileManager.default.fileExists(atPath: thumbURL(item).path) { saveDiskThumb(item, from: i) }
        return img
    }

    /** Richiesta annullabile per la griglia: il risultato arriva sul thread principale. */
    @discardableResult
    func request(_ item: MediaItem, maxPixel: Int, big: Bool = false, completion: @escaping (CGImage?) -> Void) -> Operation? {
        if let c = cached(item, maxPixel: maxPixel) { completion(c); return nil }
        let op = BlockOperation()
        op.addExecutionBlock { [weak op, unowned self] in
            guard let op, !op.isCancelled else { return }
            let img = self.image(item, maxPixel: maxPixel)
            DispatchQueue.main.async { if !op.isCancelled { completion(img) } }
        }
        (big ? bigQueue : thumbQueue).addOperation(op)
        return op
    }

    func load(_ item: MediaItem, maxPixel: Int) async -> CGImage? {
        if let c = cached(item, maxPixel: maxPixel) { return c }
        return await withCheckedContinuation { c in
            request(item, maxPixel: maxPixel, big: maxPixel > 1024) { c.resume(returning: $0) }
        }
    }

    /** Prepara in anticipo le anteprime (es. le righe che stanno per comparire scorrendo). */
    func prefetch(_ items: [MediaItem], maxPixel: Int) {
        let assets = items.compactMap(\.assetId)
        if !assets.isEmpty {
            let fetched = PHAsset.fetchAssets(withLocalIdentifiers: assets, options: nil)
            var list: [PHAsset] = []
            fetched.enumerateObjects { a, _, _ in list.append(a) }
            manager.startCachingImages(for: list, targetSize: CGSize(width: maxPixel, height: maxPixel), contentMode: .aspectFill, options: nil)
        }
        for m in items where m.filePath != nil && cached(m, maxPixel: maxPixel) == nil {
            request(m, maxPixel: maxPixel) { _ in }
        }
    }

    private func photoKitImage(_ id: String, maxPixel: Int) -> CGImage? {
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

    /** Il file originale sul disco (per i file) o una copia esportata dalla libreria Foto (per condividere o modificare). */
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
