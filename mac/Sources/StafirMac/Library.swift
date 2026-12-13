import Foundation
import Photos
import ImageIO
import AVFoundation
import UniformTypeIdentifiers
import StafirKit
import StafirStore

/** Legge le foto e i video dalle sorgenti (libreria Foto e cartelle) e aggiorna il catalogo. Non modifica mai i file. */
final class LibraryScanner {
    let store: Store
    init(store: Store) { self.store = store }

    static let imageExt: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "bmp", "webp", "dng", "cr2", "cr3", "nef", "arw", "raf", "orf", "rw2"]
    static let videoExt: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv", "3gp", "mts", "webm"]

    struct Progress { var done: Int; var total: Int }

    // MARK: Libreria Foto

    static var photosAuthorized: Bool {
        let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return s == .authorized || s == .limited
    }

    static func requestPhotos() async -> Bool {
        let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return s == .authorized || s == .limited
    }

    /** Scansione della libreria Foto. Restituisce quanti elementi ci sono. */
    @discardableResult
    func scanPhotos(progress: ((Progress) -> Void)? = nil) throws -> Int {
        guard Self.photosAuthorized else { return 0 }
        let scanId = Int64(Date().timeIntervalSince1970 * 1000)
        let opts = PHFetchOptions()
        opts.includeHiddenAssets = false
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(with: opts)
        let total = assets.count
        var batch: [PHAsset] = []
        batch.reserveCapacity(500)
        var done = 0
        func flush() throws {
            try store.db.transaction {
                for a in batch where a.mediaType == .image || a.mediaType == .video {
                    try store.upsert(Self.item(for: a), scanId: scanId)
                }
            }
            done += batch.count
            batch.removeAll(keepingCapacity: true)
            progress?(Progress(done: done, total: total))
        }
        var err: Error?
        assets.enumerateObjects { a, _, stop in
            batch.append(a)
            if batch.count >= 500 { do { try flush() } catch { err = error; stop.pointee = true } }
        }
        if let e = err { throw e }
        try flush()
        try store.removeUnseen(keyPrefix: "ph:", scanId: scanId)
        return total
    }

    static func item(for a: PHAsset) -> MediaItem {
        // Il nome originale del file (IMG_1234.HEIC, IMG-2024…-WA0001.jpg, Screenshot…) serve a capire la provenienza.
        let kvc = a.responds(to: NSSelectorFromString("filename")) ? a.value(forKey: "filename") as? String : nil
        let name = kvc ?? PHAssetResource.assetResources(for: a).first?.originalFilename ?? "Foto"
        var source = SourceClassifier.classify(path: nil, name: name)
        if a.mediaSubtypes.contains(.photoScreenshot) { source = .screenshot }
        let created = a.creationDate ?? a.modificationDate ?? Date()
        return MediaItem(key: "ph:" + a.localIdentifier, name: name, isVideo: a.mediaType == .video,
                         width: a.pixelWidth, height: a.pixelHeight, durationMs: Int64(a.duration * 1000),
                         dateTaken: Int64(created.timeIntervalSince1970 * 1000),
                         dateModified: Int64((a.modificationDate ?? created).timeIntervalSince1970 * 1000),
                         size: 0, isFavorite: a.isFavorite, source: source,
                         lat: a.location?.coordinate.latitude, lon: a.location?.coordinate.longitude)
    }

    // MARK: Cartelle

    /** Scansione di una cartella (e sottocartelle). */
    @discardableResult
    func scanFolder(_ folder: URL, progress: ((Progress) -> Void)? = nil) throws -> Int {
        let scanId = Int64(Date().timeIntervalSince1970 * 1000)
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey, .creationDateKey, .fileSizeKey]
        guard let en = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return 0 }
        var urls: [URL] = []
        for case let u as URL in en {
            let ext = u.pathExtension.lowercased()
            if Self.imageExt.contains(ext) || Self.videoExt.contains(ext) { urls.append(u) }
        }
        var done = 0
        for chunk in stride(from: 0, to: urls.count, by: 600).map({ Array(urls[$0..<min($0 + 600, urls.count)]) }) {
            // metadati letti in parallelo su tutti i core
            var slots = [MediaItem?](repeating: nil, count: chunk.count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: chunk.count) { i in
                let m = Self.item(forFile: chunk[i])
                lock.lock(); slots[i] = m; lock.unlock()
            }
            let items = slots.compactMap { $0 }
            try store.db.transaction { for m in items { try store.upsert(m, scanId: scanId) } }
            done += chunk.count
            progress?(Progress(done: done, total: urls.count))
        }
        var prefix = "file:" + folder.standardizedFileURL.path
        if !prefix.hasSuffix("/") { prefix += "/" }
        try store.removeUnseen(keyPrefix: prefix, scanId: scanId)
        return urls.count
    }

    static func item(forFile u: URL) -> MediaItem? {
        let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey, .fileSizeKey])
        let ext = u.pathExtension.lowercased()
        let isVideo = videoExt.contains(ext)
        let name = u.lastPathComponent
        let modified = v?.contentModificationDate ?? Date()
        var date: Int64? = nil
        var w = 0, h = 0
        var lat: Double? = nil, lon: Double? = nil
        var duration: Int64 = 0
        if !isVideo, let src = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
           let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            w = p[kCGImagePropertyPixelWidth] as? Int ?? 0
            h = p[kCGImagePropertyPixelHeight] as? Int ?? 0
            if let o = p[kCGImagePropertyOrientation] as? Int, o >= 5 { swap(&w, &h) }
            if let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any],
               let s = (exif[kCGImagePropertyExifDateTimeOriginal] ?? exif[kCGImagePropertyExifDateTimeDigitized]) as? String {
                date = exifDate(s)
            }
            if let gps = p[kCGImagePropertyGPSDictionary] as? [CFString: Any],
               let la = gps[kCGImagePropertyGPSLatitude] as? Double, let lo = gps[kCGImagePropertyGPSLongitude] as? Double {
                lat = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -la : la
                lon = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lo : lo
            }
        } else if isVideo {
            let info = videoInfo(u)
            duration = info.durationMs; w = info.width; h = info.height; date = info.created
            lat = info.lat; lon = info.lon
            if lat == nil, let ll = VideoLocation.read(u) { lat = ll.0; lon = ll.1 }
        }
        if date == nil { date = FileNameDates.parse(name) }
        let taken = date ?? Int64((v?.creationDate ?? modified).timeIntervalSince1970 * 1000)
        return MediaItem(key: "file:" + u.standardizedFileURL.path, name: name, isVideo: isVideo, width: w, height: h,
                         durationMs: duration, dateTaken: taken, dateModified: Int64(modified.timeIntervalSince1970 * 1000),
                         size: Int64(v?.fileSize ?? 0), isFavorite: false,
                         source: SourceClassifier.classify(path: u.deletingLastPathComponent().path, name: name),
                         lat: lat, lon: lon)
    }

    final class VideoInfo: @unchecked Sendable {
        var durationMs: Int64 = 0, width = 0, height = 0
        var created: Int64? = nil
        var lat: Double? = nil, lon: Double? = nil
    }


    /** Durata, dimensioni e data di un video (lettura veloce dei metadati). */
    static func videoInfo(_ u: URL) -> VideoInfo {
        let info = VideoInfo()
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            let asset = AVURLAsset(url: u)
            if let d = try? await asset.load(.duration) { info.durationMs = Int64(CMTimeGetSeconds(d) * 1000) }
            if let tracks = try? await asset.loadTracks(withMediaType: .video), let t = tracks.first,
               let size = try? await t.load(.naturalSize), let tr = try? await t.load(.preferredTransform) {
                let r = size.applying(tr); info.width = Int(abs(r.width)); info.height = Int(abs(r.height))
            }
            if let cd = try? await asset.load(.creationDate), let d = try? await cd.load(.dateValue) {
                info.created = Int64(d.timeIntervalSince1970 * 1000)
            }
            // Posizione GPS del video (formato ISO 6709, es. "+38.1938+013.3275/"), in tutti i formati di metadati
            var items: [AVMetadataItem] = (try? await asset.load(.metadata)) ?? []
            if let formats = try? await asset.load(.availableMetadataFormats) {
                for f in formats { items += (try? await asset.loadMetadata(for: f)) ?? [] }
            }
            for item in items {
                let id = item.identifier?.rawValue.lowercased() ?? ""
                guard id.contains("location") || id.contains("xyz") || id.contains("6709") else { continue }
                if let s = try? await item.load(.stringValue), let ll = VideoLocation.parseISO6709(s) { info.lat = ll.0; info.lon = ll.1; break }
            }
            sem.signal()
        }
        sem.wait()
        return info
    }

    private static let exifFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    static func exifDate(_ s: String) -> Int64? {
        exifFormatter.date(from: s).map { Int64($0.timeIntervalSince1970 * 1000) }
    }
}
