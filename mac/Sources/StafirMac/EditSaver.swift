import Foundation
import Photos
import AVFoundation
import UniformTypeIdentifiers
import StafirKit
import StafirStore

/**
 * Salva le modifiche come NUOVO file: l'originale non viene mai toccato.
 * File su disco → copia accanto all'originale («IMG_1234 modificata.jpg»), o in Immagini/Stafir se la cartella è di sola lettura.
 * Libreria Foto → nuovo elemento nella libreria, con la stessa data e posizione dell'originale.
 */
enum EditSaver {
    struct Result: Sendable { let item: MediaItem; let url: URL? }

    static func destination(for original: URL, ext: String) -> URL {
        var dir = original.deletingLastPathComponent()
        if !FileManager.default.isWritableFile(atPath: dir.path) {
            dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("Stafir", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let name = EditNaming.copyName(for: original.lastPathComponent, ext: ext) { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
        return dir.appendingPathComponent(name)
    }

    /** Tipo di file per la foto modificata: PNG se c'è trasparenza, HEIC se l'originale era HEIC, altrimenti JPEG. */
    static func photoType(original: URL, transparent: Bool) -> (UTType, String) {
        if transparent { return (.png, "png") }
        let ext = original.pathExtension.lowercased()
        if ext == "heic" || ext == "heif" { return (.heic, "heic") }
        return (.jpeg, "jpg")
    }

    // MARK: Foto

    /** Rende a piena risoluzione e scrive il file. mask (opzionale) è quella calcolata sull'anteprima: viene ingrandita. */
    static func renderPhoto(source: URL, edit: PhotoEdit, previewMask: CIImage?, to dest: URL, type: UTType) throws {
        let r = PhotoRenderer.shared
        guard let full = PhotoRenderer.loadFull(source) else { throw EditError.source }
        let auto = edit.auto ? PhotoRenderer.autoFilters(for: full) : nil
        var mask: CIImage? = nil
        if edit.subject != .none {
            if let pm = previewMask, pm.extent.width > 0 {
                mask = pm.transformed(by: CGAffineTransform(scaleX: full.extent.width / pm.extent.width, y: full.extent.height / pm.extent.height))
            } else {
                mask = r.subjectMask(for: full)
            }
        }
        let out = r.apply(edit, to: full, auto: auto, mask: mask)
        try r.write(out, to: dest, type: type, metadataFrom: source)
    }

    @MainActor
    static func savePhoto(_ item: MediaItem, edit: PhotoEdit, previewMask: CIImage?, store: Store) async throws -> Result {
        guard let src = await ImageLoader.shared.fileURL(item) else { throw EditError.source }
        let (type, ext) = photoType(original: src, transparent: edit.needsTransparency)
        if item.filePath != nil {
            let dest = destination(for: src, ext: ext)
            try await Task.detached(priority: .userInitiated) {
                try renderPhoto(source: src, edit: edit, previewMask: previewMask, to: dest, type: type)
            }.value
            return try addFile(dest, store: store)
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        try await Task.detached(priority: .userInitiated) {
            try renderPhoto(source: src, edit: edit, previewMask: previewMask, to: tmp, type: type)
        }.value
        defer { try? FileManager.default.removeItem(at: tmp) }
        return try await addToPhotos(tmp, like: item, video: false, store: store)
    }

    // MARK: Video

    @MainActor
    static func saveVideo(_ item: MediaItem, main: AVAsset, appended: [AVAsset], edit: VideoEdit, store: Store,
                          progress: @escaping @Sendable (Double) -> Void) async throws -> Result {
        let built = try await VideoComposer.build(main: main, appended: appended, edit: edit)
        let original = item.filePath.map { URL(fileURLWithPath: $0) }
        let ext = (original?.pathExtension.lowercased() == "mov") ? "mov" : "mp4"
        if let original {
            let dest = destination(for: original, ext: ext)
            try await VideoComposer.export(built, metadataFrom: main, to: dest, progress: progress)
            return try addFile(dest, store: store)
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        try await VideoComposer.export(built, metadataFrom: main, to: tmp, progress: progress)
        defer { try? FileManager.default.removeItem(at: tmp) }
        return try await addToPhotos(tmp, like: item, video: true, store: store)
    }

    // MARK: Catalogo

    static func addFile(_ url: URL, store: Store) throws -> Result {
        guard var m = LibraryScanner.item(forFile: url) else { throw EditError.write }
        m.source = .edited
        _ = try store.upsert(m)
        return Result(item: (try store.media(key: m.key)) ?? m, url: url)
    }

    static func addToPhotos(_ file: URL, like original: MediaItem, video: Bool, store: Store) async throws -> Result {
        guard await LibraryScanner.requestPhotos() else { throw EditError.write }
        let src = original.assetId.flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: nil).firstObject }
        let date = src?.creationDate, location = src?.location
        let box = IdBox()
        try await PHPhotoLibrary.shared().performChanges {
            let r = PHAssetCreationRequest.forAsset()
            let o = PHAssetResourceCreationOptions()
            o.originalFilename = EditNaming.copyName(for: original.name, ext: file.pathExtension) { _ in false }
            r.addResource(with: video ? .video : .photo, fileURL: file, options: o)
            r.creationDate = date
            r.location = location
            box.id = r.placeholderForCreatedAsset?.localIdentifier
        }
        guard let id = box.id, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { throw EditError.write }
        var m = LibraryScanner.item(for: asset)
        m.source = .edited
        _ = try store.upsert(m)
        return Result(item: (try store.media(key: m.key)) ?? m, url: nil)
    }

    private final class IdBox: @unchecked Sendable { var id: String? }
}
