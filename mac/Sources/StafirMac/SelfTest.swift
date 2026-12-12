import Foundation
import AppKit
import SwiftUI
import StafirKit
import StafirStore

/**
 Auto-verifica usata dalla CI su un Mac Apple Silicon: legge le foto di prova, le analizza con Vision e Core ML,
 e controlla date, luoghi, ricerca in italiano, testo letto, volti, album e comandi.
 Uso: Stafir --self-test <cartella foto di prova> <cartella risultati>
 */
@MainActor
enum SelfTest {
    static var lines: [String] = []
    static var failures = 0

    static func ok(_ cond: Bool, _ s: String) {
        let l = (cond ? "✅ " : "❌ ") + s
        lines.append(l); print(l)
        if !cond { failures += 1 }
    }
    static func note(_ s: String) { lines.append("ℹ️ " + s); print("ℹ️ " + s) }

    static func ms(since t: CFAbsoluteTime) -> Int { Int((CFAbsoluteTimeGetCurrent() - t) * 1000) }

    static func run(fixtures: URL, out: URL) -> Int32 {
        do { return try runChecks(fixtures: fixtures, out: out) }
        catch { ok(false, "Errore: \(error)"); write(out); return 1 }
    }

    static func runChecks(fixtures: URL, out: URL) throws -> Int32 {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let dbURL = out.appendingPathComponent("selftest.sqlite")
        for ext in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbURL.path + ext) }
        let store = try Store(path: dbURL.path)
        let scanner = LibraryScanner(store: store)

        // 1) Lettura della cartella
        var t = CFAbsoluteTimeGetCurrent()
        let n = try scanner.scanFolder(fixtures)
        let total = try store.totalCount()
        ok(n == 19 && total == 19, "Lettura della cartella: \(total) elementi in \(ms(since: t)) ms (attesi 19)")
        var byName: [String: MediaItem] = [:]
        func reload() { byName = Dictionary(((try? store.search(SearchQuery())) ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }) }
        reload()
        var c = DateComponents(); c.year = 2024; c.month = 5; c.day = 2; c.hour = 17; c.minute = 30
        let expected = Int64(Calendar.current.date(from: c)!.timeIntervalSince1970 * 1000)
        ok(byName["IMG_20240502_173000.jpg"]?.dateTaken == expected, "Data di scatto letta dall'EXIF (2 maggio 2024, 17:30)")
        ok(byName["IMG-20240110-WA0003.jpg"]?.source == .whatsapp, "Provenienza riconosciuta: WhatsApp")
        let video = byName["VID_20230815_102000.mp4"]
        ok(video?.isVideo == true && abs((video?.durationMs ?? 0) - 4000) < 300, "Video: durata \(video?.durationMs ?? 0) ms (attesi 4000)")
        ok(abs((video?.lat ?? 0) - 38.1938) < 0.01, "Video: posizione GPS letta dai metadati (\(video?.lat ?? 0), \(video?.lon ?? 0))")

        // 2) Analisi con Vision + Core ML
        let geocoder = OfflineGeocoder(url: AppPaths.cities)
        ok((geocoder?.count ?? 0) > 20000, "Dati geografici offline: \(geocoder?.count ?? 0) città")
        let analyzer = Analyzer(geocoder: geocoder, faceModelURL: AppPaths.faceModel)
        ok(analyzer.faceModelAvailable, "Modello dei volti Core ML caricato")
        let pending = try store.pendingAnalysis(version: Analyzer.version, limit: 1000)
        t = CFAbsoluteTimeGetCurrent()
        var outputs = [Analyzer.Output?](repeating: nil, count: pending.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: pending.count) { i in
            let img = ImageLoader.shared.image(pending[i], maxPixel: Analyzer.workSize)
            let o = analyzer.analyze(pending[i], image: img)
            lock.lock(); outputs[i] = o; lock.unlock()
        }
        let analysisMs = ms(since: t)
        for (m, o) in zip(pending, outputs) { if let o { try store.saveAnalysis(m.id, o.result, version: Analyzer.version, name: m.name) } }
        let left = try store.pendingCount(version: Analyzer.version)
        let analyzed = pending.count - left
        ok(analyzed == 19, "Analisi: \(analyzed) di \(pending.count) in \(analysisMs) ms (\(analysisMs / max(pending.count, 1)) ms per elemento, in parallelo)")
        let perPhoto = outputs.compactMap { $0?.ms }
        if !perPhoto.isEmpty { note("Tempo di una singola analisi: media \(Int(perPhoto.reduce(0, +) / Double(perPhoto.count))) ms") }
        t = CFAbsoluteTimeGetCurrent()
        try store.clusterFaces()
        note("Raggruppamento dei volti: \(ms(since: t)) ms")
        reload()

        for (m, o) in zip(pending, outputs) where m.name.hasPrefix("IMG_202503") {
            note("Volti in \(m.name): " + (o?.debug.joined(separator: "; ") ?? "—"))
        }
        for name in byName.keys.sorted() {
            guard let m = byName[name] else { continue }
            let labels = try store.labels(m.id).prefix(6).map { "\(Vocabulary.italianLabel($0.label)) \(Int($0.confidence * 100))%" }
            let faces = try store.faces(media: m.id).count
            note("\(name): \(labels.joined(separator: ", "))" + (faces > 0 ? " · \(faces) volti" : "") + (m.city.map { " · 📍 \($0)" } ?? ""))
        }

        // 3) Luoghi
        let places: [(String, String)] = [("IMG_20240502_173000.jpg", "Roma"), ("IMG_20230815_101500.jpg", "Palermo"),
                                         ("IMG_20240610_120000.jpg", "Milano"), ("IMG_20210704_190000.jpg", "Firenze"),
                                         ("IMG_20191020_210000.jpg", "Barcellona"), ("VID_20230815_102000.mp4", "Palermo")]
        for (f, city) in places { ok(byName[f]?.city == city, "Luogo di \(f): \(byName[f]?.city ?? "—") (atteso \(city))") }
        ok(byName["IMG_20230815_101500.jpg"]?.region == "Sicilia", "Regione in italiano: \(byName["IMG_20230815_101500.jpg"]?.region ?? "—") (attesa Sicilia)")
        let receipt = byName["IMG_20240412_213500.jpg"]
        let text = receipt.flatMap { try? store.ocrText($0.id) } ?? ""
        ok(text.uppercased().contains("CARBONARA") && text.uppercased().contains("TOTALE"), "Testo letto nello scontrino (\(text.count) caratteri)")
        note("Testo letto: " + text.replacingOccurrences(of: "\n", with: " | "))

        // 4) Ricerca in italiano
        let parser = try store.parser()
        func search(_ s: String) -> Set<String> { Set(((try? store.search(parser.parse(s))) ?? []).map(\.name)) }
        func expect(_ s: String, contains: Set<String>, excludes: Set<String> = [], exactly: Bool = false) {
            let r = search(s)
            let good = contains.isSubset(of: r) && excludes.isDisjoint(with: r) && (!exactly || r == contains)
            ok(good, "Ricerca «\(s)»: \(r.count) risultati \(r.sorted().joined(separator: ", "))")
        }
        expect("cani", contains: ["IMG_20240502_173000.jpg", "IMG_20240610_120000.jpg"])
        expect("cani a Roma", contains: ["IMG_20240502_173000.jpg"], excludes: ["IMG_20240610_120000.jpg"])
        expect("mare", contains: ["IMG_20230815_101500.jpg"])
        expect("video", contains: ["VID_20230815_102000.mp4"], exactly: true)
        expect("Sicilia", contains: ["IMG_20230815_101500.jpg", "VID_20230815_102000.mp4"])
        expect("scontrini", contains: ["IMG_20240412_213500.jpg"])
        expect("carbonara", contains: ["IMG_20240412_213500.jpg"], exactly: true)
        expect("foto di whatsapp", contains: ["IMG-20240110-WA0003.jpg"], exactly: true)
        expect("estate 2023", contains: ["IMG_20230815_101500.jpg", "VID_20230815_102000.mp4"], exactly: true)
        expect("cibo", contains: ["IMG-20240110-WA0003.jpg"])
        expect("foto a Barcellona", contains: ["IMG_20191020_210000.jpg"], exactly: true)
        t = CFAbsoluteTimeGetCurrent()
        for _ in 0..<50 { _ = try store.search(parser.parse("cani al mare l'estate scorsa a Roma")) }
        note("Frase capita e cercata in \(String(format: "%.2f", Double(ms(since: t)) / 50)) ms")

        // 5) Persone
        let people = try store.people(minMedia: 2)
        var groups: [Int64: Set<String>] = [:]
        for p in people {
            let faces = try store.faces(person: p.id)
            groups[p.id] = Set(faces.compactMap { f in byName.values.first { $0.id == f.mediaId }?.name })
        }
        func files(_ days: ClosedRange<Int>) -> Set<String> { Set(days.map { String(format: "IMG_202503%02d_100000.jpg", $0) }) }
        let expectedGroups = [("Roosevelt", files(1...4)), ("Douglass", files(5...7)), ("Lincoln", files(8...9))]
        note("Gruppi di volti: " + groups.values.map { $0.sorted().map { String($0.dropFirst(10).prefix(2)) }.joined(separator: "+") }.joined(separator: " / "))
        ok(people.count == 3, "Persone trovate: \(people.count) (attese 3)")
        for (who, set) in expectedGroups {
            ok(groups.values.contains { set.isSubset(of: $0) && $0.count == set.count }, "\(who): tutte e \(set.count) le foto nello stesso gruppo, senza estranei")
        }
        if let teddy = groups.first(where: { $0.value.contains("IMG_20250301_100000.jpg") })?.key {
            try store.renamePerson(teddy, "Teddy")
            let p2 = try store.parser()
            let found = try store.search(p2.parse("foto con Teddy"))
            let r = Set(found.map(\.name))
            ok(r == files(1...4), "Ricerca «foto con Teddy»: \(r.count) risultati (attesi 4)")
        } else { ok(false, "Ricerca per nome: gruppo di Roosevelt non trovato") }

        // 6) Comandi e album
        let cmd = CommandParser.parse("crea l'album Cani con le foto dei cani")
        ok(cmd?.action == .createAlbum && cmd?.target == "Cani", "Comando capito: \(cmd?.title ?? "—")")
        if let cmd {
            let ids = try store.ids(parser.parse(cmd.query))
            let album = try store.createAlbum(cmd.target ?? "Cani")
            try store.addToAlbum(album, ids)
            let count = try store.album(album)?.count ?? 0
            ok(count >= 2, "Album «Cani» creato con \(count) elementi")
        }
        let fav = CommandParser.parse("aggiungi ai preferiti le foto di Firenze")
        ok(fav?.action == .favorite, "Comando capito: \(fav?.title ?? "—")")
        let trash = CommandParser.parse("sposta nel cestino gli screenshot")
        ok(trash?.action == .trash, "Comando capito: \(trash?.title ?? "—")")

        write(out)
        print(failures == 0 ? "TUTTO OK" : "\(failures) CONTROLLI FALLITI")
        return failures == 0 ? 0 : 1
    }

    static func write(_ out: URL) {
        let ok = lines.filter { $0.hasPrefix("✅") }.count
        let report = "## Auto-verifica su Mac Apple Silicon\n\n**\(ok) controlli superati, \(failures) falliti**\n\n" + lines.map { "- " + $0 }.joined(separator: "\n") + "\n"
        try? report.write(to: out.appendingPathComponent("report.md"), atomically: true, encoding: .utf8)
    }
}

/** Fotografie della finestra vera dell'app (per la CI): Stafir --ui-shots <database> <cartella>. */
@MainActor
enum UIShots {
    static var database: String?
    static var outDir: URL?

    static func run(_ m: AppModel) async {
        m.usePhotos = false
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        NSApp.activate(ignoringOtherApps: true)
        _ = window()
        await shot("01-libreria", wait: 4)
        await search(m, "cani", "02-cerca-cani")
        await search(m, "scontrini", "03-cerca-scontrini")
        await search(m, "estate 2023", "04-cerca-estate-2023")
        m.searchText = ""; m.sidebar = .people
        await shot("05-persone")
        m.sidebar = .places
        await shot("06-luoghi")
        m.sidebar = .library; m.refresh()
        if let i = m.items.firstIndex(where: { $0.name == "IMG_20240412_213500.jpg" }) { m.viewerIndex = i }
        await shot("07-visualizzatore", wait: 3)
        m.viewerIndex = nil
        await search(m, "crea l'album Mare con le foto della spiaggia", "08-comando")
        m.runPending()
        await shot("09-album-creato", wait: 2)
        m.sidebar = .albums
        await shot("10-album")
        m.sidebar = .settings
        await shot("11-impostazioni")
        NSApp.terminate(nil)
    }

    static var own: NSWindow?

    /** La finestra dell'app; se SwiftUI non l'ha aperta (avvio dal Terminale della CI) ne apre una con la stessa interfaccia. */
    static func window() -> NSWindow {
        if let w = NSApp.windows.filter({ $0.isVisible && $0.frame.width > 500 }).max(by: { $0.frame.width < $1.frame.width }) { return w }
        if let own { return own }
        print("finestre: " + NSApp.windows.map { "\($0.className) \(Int($0.frame.width))×\(Int($0.frame.height)) visibile=\($0.isVisible)" }.joined(separator: ", "))
        let host = NSHostingController(rootView: ContentView().environmentObject(Shared.model).frame(width: 1300, height: 850))
        host.sceneBridgingOptions = [.toolbars, .title]
        let w = NSWindow(contentViewController: host)
        w.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
        w.setContentSize(NSSize(width: 1300, height: 850))
        w.title = "Stafir"
        w.center()
        w.makeKeyAndOrderFront(nil)
        own = w
        return w
    }

    static func search(_ m: AppModel, _ text: String, _ name: String) async {
        if !m.showsGrid { m.sidebar = .library }
        m.searchText = text
        m.refresh()
        await shot(name)
    }

    static func shot(_ name: String, wait: Double = 1.5) async {
        try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        guard let out = outDir else { return }
        let w = window()
        guard let content = w.contentView else { print("nessuna finestra per \(name)"); return }
        let view = content.superview ?? content
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
        print("schermata \(name)")
    }
}
