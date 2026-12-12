import Foundation
import SwiftUI
import Photos
import AppKit
import StafirKit
import StafirStore

enum SidebarItem: Hashable {
    case library, favorites, videos, screenshots, people, places, albums, album(Int64), person(Int64), settings
}

struct PlaceCount: Identifiable, Hashable {
    var city: String
    var country: String?
    var count: Int
    var coverId: Int64
    var id: String { city + "|" + (country ?? "") }
}

struct MonthSection: Identifiable {
    var id: String
    var title: String
    var items: [MediaItem]
}

/** Un comando in attesa di conferma ("crea l'album Mare con le foto della spiaggia"). */
struct PendingCommand: Identifiable {
    let id = UUID()
    var command: ActionCommand
    var query: SearchQuery
    var count: Int
    var needsConfirm: Bool { [.trash, .moveToFolder].contains(command.action) }
}

@MainActor
final class AppModel: ObservableObject {
    let store: Store
    let analyzer: Analyzer
    let scanner: LibraryScanner

    // Navigazione e ricerca
    @Published var sidebar: SidebarItem = .library { didSet { if oldValue != sidebar { selection.removeAll(); refresh() } } }
    @Published var searchText = ""
    @Published private(set) var query = SearchQuery()
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var sections: [MonthSection] = []
    @Published var selection: Set<Int64> = []
    @Published var viewerIndex: Int? = nil
    @Published var thumbSize: Double = 150
    @Published var pending: PendingCommand? = nil
    @Published var message: String? = nil
    @Published var searchMs: Double = 0

    // Raccolte
    @Published private(set) var people: [Person] = []
    @Published private(set) var albums: [Album] = []
    @Published private(set) var places: [PlaceCount] = []
    @Published private(set) var total = 0

    // Sorgenti e analisi
    @Published var usePhotos: Bool { didSet { UserDefaults.standard.set(usePhotos, forKey: "usePhotos") } }
    @Published var folders: [String] { didSet { UserDefaults.standard.set(folders, forKey: "folders") } }
    @Published var analyzeOnBattery: Bool { didSet { UserDefaults.standard.set(analyzeOnBattery, forKey: "analyzeOnBattery") } }
    @Published var analysisPaused = false
    @Published private(set) var scanning: String? = nil
    @Published private(set) var pendingAnalysis = 0
    @Published private(set) var analysisStatus = ""
    @Published private(set) var analyzedThisSession = 0
    @Published private(set) var lastSpeed: Double = 0

    private var parser: ItalianQueryParser
    private var analysisTask: Task<Void, Never>? = nil
    private var searchTask: Task<Void, Never>? = nil

    init(store: Store, analyzer: Analyzer) {
        self.store = store
        self.analyzer = analyzer
        self.scanner = LibraryScanner(store: store)
        self.parser = (try? store.parser(aliases: [:])) ?? ItalianQueryParser()
        let d = UserDefaults.standard
        usePhotos = d.object(forKey: "usePhotos") as? Bool ?? true
        folders = d.stringArray(forKey: "folders") ?? []
        analyzeOnBattery = d.bool(forKey: "analyzeOnBattery")
        rebuildParser()
        refresh()
        reloadCollections()
    }

    // MARK: Ricerca

    var baseQuery: SearchQuery {
        var q = SearchQuery()
        switch sidebar {
        case .favorites: q.favoritesOnly = true
        case .videos: q.mediaType = .videos
        case .screenshots: q.sources = [.screenshot]
        case .album(let id): q.albumId = id
        case .person(let id):
            let name = people.first { $0.id == id }?.displayName ?? "Persona"
            q.people = [PersonFilter(id, name)]
        default: break
        }
        return q
    }

    var showsGrid: Bool {
        switch sidebar { case .people, .places, .albums, .settings: return false; default: return true }
    }

    func rebuildParser() {
        let known = (try? store.knownPlaces()) ?? (cities: [], regions: [], countries: [])
        let all = Set(known.cities + known.regions + known.countries)
        var aliases: [String: PlaceFilter] = [:]
        for (alias, it) in ItalianNames.searchAliases where all.contains(it) {
            let level: PlaceLevel = known.countries.contains(it) ? .country : known.regions.contains(it) ? .region : .city
            aliases[alias] = PlaceFilter(level, it)
        }
        parser = (try? store.parser(aliases: aliases)) ?? ItalianQueryParser()
    }

    /** Ricerca mentre si scrive (con una breve attesa per non rifarla a ogni lettera). */
    func searchChanged() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func refresh() {
        let t0 = CFAbsoluteTimeGetCurrent()
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var q = baseQuery
        var command: ActionCommand? = nil
        if !text.isEmpty {
            command = CommandParser.parse(text)
            let parsed = parser.parse(command?.query ?? text)
            q = q.merged(with: parsed)
        }
        query = q
        let list = (try? store.search(q)) ?? []
        items = list
        sections = Self.group(list)
        total = (try? store.totalCount()) ?? 0
        selection = selection.filter { id in list.contains { $0.id == id } }
        if let c = command {
            pending = PendingCommand(command: c, query: q, count: list.count)
        } else if pending != nil {
            pending = nil
        }
        searchMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000
    }

    static func group(_ list: [MediaItem]) -> [MonthSection] {
        var out: [MonthSection] = []
        let cal = Calendar.current
        var currentKey = ""
        for m in list {
            let d = cal.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(m.dateTaken) / 1000))
            let key = String(format: "%04d-%02d", d.year ?? 0, d.month ?? 0)
            if key != currentKey {
                out.append(MonthSection(id: key, title: Fmt.month(key), items: []))
                currentKey = key
            }
            out[out.count - 1].items.append(m)
        }
        return out
    }

    func reloadCollections() {
        people = (try? store.people(minMedia: 2)) ?? []
        albums = (try? store.albums()) ?? []
        places = ((try? store.placeCounts()) ?? []).map { PlaceCount(city: $0.city, country: $0.country, count: $0.count, coverId: $0.coverId) }
        pendingAnalysis = (try? store.pendingCount(version: Analyzer.version)) ?? 0
        total = (try? store.totalCount()) ?? 0
    }

    func filterPlace(_ city: String) {
        sidebar = .library
        searchText = city
        refresh()
    }

    // MARK: Selezione

    func select(_ item: MediaItem, command: Bool, shift: Bool) {
        if shift, let anchor = items.firstIndex(where: { selection.contains($0.id) }), let idx = items.firstIndex(of: item) {
            let r = min(anchor, idx)...max(anchor, idx)
            selection.formUnion(items[r].map(\.id))
        } else if command {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
        } else {
            selection = [item.id]
        }
    }

    /** Le azioni del menu valgono per la selezione; se si clicca fuori dalla selezione, solo per quell'elemento. */
    func ensureSelected(_ item: MediaItem) { if !selection.contains(item.id) { selection = [item.id] } }

    func open(_ item: MediaItem) { viewerIndex = items.firstIndex(of: item) }

    var selectedItems: [MediaItem] { items.filter { selection.contains($0.id) } }

    // MARK: Sorgenti

    func scanAll() {
        guard scanning == nil else { return }
        let photos = usePhotos
        let folders = self.folders
        scanning = "Lettura della libreria…"
        Task.detached(priority: .utility) { [scanner] in
            if photos {
                if !LibraryScanner.photosAuthorized { _ = await LibraryScanner.requestPhotos() }
                _ = try? scanner.scanPhotos { p in
                    Task { @MainActor in self.scanning = "Libreria Foto: \(p.done.formatted()) di \(p.total.formatted())" }
                }
            }
            for f in folders {
                let name = (f as NSString).lastPathComponent
                _ = try? scanner.scanFolder(URL(fileURLWithPath: f)) { p in
                    Task { @MainActor in self.scanning = "Cartella «\(name)»: \(p.done.formatted()) di \(p.total.formatted())" }
                }
            }
            await MainActor.run {
                self.scanning = nil
                self.refresh()
                self.reloadCollections()
                self.startAnalysis()
            }
        }
    }

    func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Aggiungi"
        panel.message = "Scegli le cartelle con foto e video da tenere in ordine"
        if panel.runModal() == .OK {
            for u in panel.urls where !folders.contains(u.path) { folders.append(u.path) }
            scanAll()
        }
    }

    func removeFolder(_ path: String) {
        folders.removeAll { $0 == path }
        var prefix = "file:" + URL(fileURLWithPath: path).standardizedFileURL.path
        if !prefix.hasSuffix("/") { prefix += "/" }
        _ = try? store.removeUnseen(keyPrefix: prefix, scanId: -1)
        refresh(); reloadCollections()
    }

    // MARK: Analisi (in sottofondo, con il Mac in carica)

    func startAnalysis() {
        guard analysisTask == nil else { return }
        analysisTask = Task.detached(priority: .utility) { [weak self] in
            await self?.analysisLoop()
            await MainActor.run { self?.analysisTask = nil }
        }
    }

    nonisolated private func analysisLoop() async {
        let store = await self.store, analyzer = await self.analyzer
        var sinceCluster = 0
        while !Task.isCancelled {
            let (paused, battery) = await MainActor.run { (self.analysisPaused, self.analyzeOnBattery) }
            if paused || (!battery && !Power.onAC) {
                await MainActor.run { self.analysisStatus = paused ? "In pausa" : "In attesa della corrente (si riprende quando colleghi il Mac)" }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                continue
            }
            guard let batch = try? store.pendingAnalysis(version: Analyzer.version, limit: 48), !batch.isEmpty else { break }
            let t0 = CFAbsoluteTimeGetCurrent()
            // Più foto in parallelo: Vision usa il Neural Engine e la GPU, la CPU prepara le immagini.
            let results = await withTaskGroup(of: (MediaItem, Analyzer.Output?).self) { group -> [(MediaItem, Analyzer.Output?)] in
                var out: [(MediaItem, Analyzer.Output?)] = []
                var it = batch.makeIterator()
                for _ in 0..<min(6, batch.count) {
                    if let m = it.next() { group.addTask { (m, analyzer.analyze(m, image: ImageLoader.shared.image(m, maxPixel: Analyzer.workSize))) } }
                }
                while let r = await group.next() {
                    out.append(r)
                    if let m = it.next() { group.addTask { (m, analyzer.analyze(m, image: ImageLoader.shared.image(m, maxPixel: Analyzer.workSize))) } }
                }
                return out
            }
            for (m, o) in results {
                if let o { try? store.saveAnalysis(m.id, o.result, version: Analyzer.version, name: m.name) }
            }
            sinceCluster += results.count
            if sinceCluster >= 300 { _ = try? store.clusterFaces(); sinceCluster = 0 }
            let dt = CFAbsoluteTimeGetCurrent() - t0
            let left = (try? store.pendingCount(version: Analyzer.version)) ?? 0
            await MainActor.run {
                self.analyzedThisSession += results.count
                self.lastSpeed = Double(results.count) / max(dt, 0.001)
                self.pendingAnalysis = left
                self.analysisStatus = "Analisi: ne mancano \(left.formatted()) (\(Int(self.lastSpeed.rounded())) foto al secondo)"
            }
        }
        _ = try? store.clusterFaces()
        await MainActor.run {
            self.analysisStatus = self.pendingAnalysis == 0 ? "Tutto analizzato" : self.analysisStatus
            self.rebuildParser()
            self.reloadCollections()
            self.refresh()
        }
    }

    // MARK: Persone e album

    func renamePerson(_ id: Int64, _ name: String) {
        try? store.renamePerson(id, name)
        rebuildParser(); reloadCollections()
        if case .person = sidebar { sidebar = .people }
    }

    func hidePerson(_ id: Int64) { try? store.setPersonHidden(id, true); reloadCollections() }

    @discardableResult
    func createAlbum(_ name: String, with ids: [Int64] = []) -> Int64? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let id = try? store.createAlbum(n) else { return nil }
        if !ids.isEmpty { try? store.addToAlbum(id, ids) }
        reloadCollections()
        return id
    }

    func addSelection(toAlbum id: Int64) {
        let n = (try? store.addToAlbum(id, Array(selection))) ?? 0
        message = "\(Fmt.count(n, "elemento aggiunto", "elementi aggiunti")) all'album"
        reloadCollections()
    }

    func removeSelectionFromAlbum() {
        guard case .album(let id) = sidebar else { return }
        try? store.removeFromAlbum(id, Array(selection))
        selection.removeAll(); refresh(); reloadCollections()
    }

    func renameAlbum(_ id: Int64, _ name: String) { try? store.renameAlbum(id, name); reloadCollections() }
    func deleteAlbum(_ id: Int64) {
        try? store.deleteAlbum(id)
        if sidebar == .album(id) { sidebar = .albums }
        reloadCollections()
    }
}
