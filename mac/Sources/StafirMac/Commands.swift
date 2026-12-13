import Foundation
import AppKit
import Photos
import StafirKit
import StafirStore

/** Esecuzione dei comandi ("crea l'album…", "aggiungi ai preferiti…", "sposta nel cestino…") e delle azioni sulla selezione. */
extension AppModel {
    static let maxShare = 500

    func runPending() {
        guard let p = pending else { return }
        let list = (try? store.search(p.query)) ?? []
        pending = nil
        searchText = ""
        Task { await perform(p.command.action, target: p.command.target, items: list) }
    }

    func cancelPending() { pending = nil; searchText = ""; refresh() }

    func performOnSelection(_ action: Action, target: String? = nil) {
        let list = selectedItems
        Task { await perform(action, target: target, items: list) }
    }

    func perform(_ action: Action, target: String?, items list: [MediaItem]) async {
        guard !list.isEmpty else { message = L("Nessun elemento corrisponde alla ricerca"); return }
        switch action {
        case .createAlbum, .addToAlbum:
            let name = target ?? L("Nuovo album")
            if let id = createAlbum(name, with: list.map(\.id)) {
                message = L("Album «%@»: %@", name, Fmt.count(list.count, "elemento", "elementi"))
                sidebar = .album(id)
            }
        case .favorite, .unfavorite:
            let fav = action == .favorite
            let assets = list.compactMap(\.assetId)
            if !assets.isEmpty {
                let fetched = PHAsset.fetchAssets(withLocalIdentifiers: assets, options: nil)
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        fetched.enumerateObjects { a, _, _ in PHAssetChangeRequest(for: a).isFavorite = fav }
                    }
                } catch { message = L("Foto non ha permesso di cambiare i preferiti: %@", error.localizedDescription); return }
            }
            try? store.setFavorite(list.map(\.id), fav)
            message = fav ? L("%@ ai preferiti", Fmt.count(list.count, "elemento aggiunto", "elementi aggiunti"))
                          : L("%@ dai preferiti", Fmt.count(list.count, "elemento tolto", "elementi tolti"))
        case .trash:
            var removed: [Int64] = []
            let files = list.filter { $0.filePath != nil }
            for m in files {
                if (try? FileManager.default.trashItem(at: URL(fileURLWithPath: m.filePath!), resultingItemURL: nil)) != nil { removed.append(m.id) }
            }
            let photos = list.filter { $0.assetId != nil }
            if !photos.isEmpty {
                let fetched = PHAsset.fetchAssets(withLocalIdentifiers: photos.compactMap(\.assetId), options: nil)
                do {
                    try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(fetched) }
                    removed += photos.map(\.id)
                } catch { }
            }
            try? store.deleteCompletely(removed)
            message = removed.isEmpty ? L("Nessun elemento spostato nel cestino")
                : L("%@ nel cestino (si possono ancora recuperare)", Fmt.count(removed.count, "elemento spostato", "elementi spostati"))
        case .share:
            let chosen = Array(list.prefix(Self.maxShare))
            var urls: [URL] = []
            for m in chosen { if let u = await ImageLoader.shared.fileURL(m) { urls.append(u) } }
            guard !urls.isEmpty, let view = NSApp.keyWindow?.contentView else { message = L("Niente da condividere"); return }
            let picker = NSSharingServicePicker(items: urls)
            picker.show(relativeTo: CGRect(x: view.bounds.midX, y: view.bounds.maxY - 60, width: 1, height: 1), of: view, preferredEdge: .minY)
            if list.count > Self.maxShare { message = L("Condivisi i primi %@ elementi", "\(Self.maxShare)") }
        case .moveToFolder:
            let name = (target ?? L("Archivio")).replacingOccurrences(of: "/", with: "-")
            var moved = 0
            // File: nella cartella Immagini/<nome>.
            let files = list.filter { $0.filePath != nil }
            if !files.isEmpty {
                let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first!
                let dir = pictures.appendingPathComponent(name, isDirectory: true)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                for m in files {
                    let src = URL(fileURLWithPath: m.filePath!)
                    var dest = dir.appendingPathComponent(src.lastPathComponent)
                    var i = 1
                    while FileManager.default.fileExists(atPath: dest.path) {
                        dest = dir.appendingPathComponent("\(src.deletingPathExtension().lastPathComponent) (\(i)).\(src.pathExtension)"); i += 1
                    }
                    if (try? FileManager.default.moveItem(at: src, to: dest)) != nil {
                        try? store.setKey(m.id, key: "file:" + dest.standardizedFileURL.path, name: dest.lastPathComponent)
                        moved += 1
                    }
                }
                if !folders.contains(where: { dir.path.hasPrefix($0) }) { folders.append(dir.path) }
            }
            // Libreria Foto: le foto non si spostano, si mettono in un album di Foto con quel nome.
            let photos = list.compactMap(\.assetId)
            if !photos.isEmpty {
                let fetched = PHAsset.fetchAssets(withLocalIdentifiers: photos, options: nil)
                let opts = PHFetchOptions(); opts.predicate = NSPredicate(format: "title = %@", name)
                let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: opts).firstObject
                do {
                    try await PHPhotoLibrary.shared().performChanges {
                        let req = existing.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                            ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
                        req.addAssets(fetched)
                    }
                    moved += photos.count
                } catch { }
            }
            message = L("%@ in «%@»", Fmt.count(moved, "elemento spostato", "elementi spostati"), name)
        }
        refresh()
        reloadCollections()
    }

    func revealInFinder(_ m: MediaItem) {
        if let p = m.filePath { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
        else if let url = URL(string: "photos://") { NSWorkspace.shared.open(url) }
    }
}
