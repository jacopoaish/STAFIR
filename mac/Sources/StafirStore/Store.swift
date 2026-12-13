import Foundation
import StafirKit

/** Una foto o un video nel catalogo. `key` è "ph:<id PhotoKit>" oppure "file:<percorso>". */
public struct MediaItem: Equatable, Hashable, Sendable, Identifiable {
    public var id: Int64
    public var key: String
    public var name: String
    public var isVideo: Bool
    public var width: Int
    public var height: Int
    public var durationMs: Int64
    public var dateTaken: Int64
    public var dateModified: Int64
    public var size: Int64
    public var isFavorite: Bool
    public var source: Source
    public var lat: Double?
    public var lon: Double?
    public var city: String?
    public var region: String?
    public var country: String?
    public var analysisVersion: Int

    public init(id: Int64 = 0, key: String, name: String, isVideo: Bool = false, width: Int = 0, height: Int = 0,
                durationMs: Int64 = 0, dateTaken: Int64, dateModified: Int64 = 0, size: Int64 = 0, isFavorite: Bool = false,
                source: Source = .other, lat: Double? = nil, lon: Double? = nil, city: String? = nil, region: String? = nil,
                country: String? = nil, analysisVersion: Int = 0) {
        self.id = id; self.key = key; self.name = name; self.isVideo = isVideo; self.width = width; self.height = height
        self.durationMs = durationMs; self.dateTaken = dateTaken; self.dateModified = dateModified; self.size = size
        self.isFavorite = isFavorite; self.source = source; self.lat = lat; self.lon = lon; self.city = city
        self.region = region; self.country = country; self.analysisVersion = analysisVersion
    }

    public var isPhotoKit: Bool { key.hasPrefix("ph:") }
    public var filePath: String? { key.hasPrefix("file:") ? String(key.dropFirst(5)) : nil }
    public var assetId: String? { key.hasPrefix("ph:") ? String(key.dropFirst(3)) : nil }
}

public struct LabelScore: Equatable, Sendable {
    public var label: String; public var confidence: Double
    public init(_ label: String, _ confidence: Double) { self.label = label; self.confidence = confidence }
}

public struct FaceRecord: Equatable, Sendable {
    public var id: Int64
    public var mediaId: Int64
    public var box: (l: Double, t: Double, r: Double, b: Double)
    public var embedding: [Float]
    public var quality: Double
    public var personId: Int64?
    public var confirmed: Bool
    public init(id: Int64 = 0, mediaId: Int64, box: (Double, Double, Double, Double), embedding: [Float], quality: Double,
                personId: Int64? = nil, confirmed: Bool = false) {
        self.id = id; self.mediaId = mediaId; self.box = box; self.embedding = embedding; self.quality = quality
        self.personId = personId; self.confirmed = confirmed
    }
    public static func == (a: FaceRecord, b: FaceRecord) -> Bool {
        a.id == b.id && a.mediaId == b.mediaId && a.box == b.box && a.embedding == b.embedding && a.personId == b.personId
    }
}

public struct Person: Equatable, Hashable, Sendable, Identifiable {
    public var id: Int64
    public var name: String?
    public var faceCount: Int
    public var mediaCount: Int
    public var coverFaceId: Int64?
    public var coverMediaId: Int64?
    public var coverBox: [Double]
    public var displayName: String { name ?? L("Persona senza nome") }
}

public struct Album: Equatable, Hashable, Sendable, Identifiable {
    public var id: Int64
    public var name: String
    public var count: Int
    public var coverMediaId: Int64?
}

public struct MonthCount: Equatable, Sendable { public var month: String; public var count: Int }

/** Il catalogo locale di Stafir per Mac (SQLite, FTS5). */
public final class Store: @unchecked Sendable {
    public let db: SQLiteDB
    public static let schemaVersion: Int64 = 1

    public init(path: String) throws {
        db = try SQLiteDB(path: path)
        try migrate()
    }

    /** Database in memoria (test e auto-verifica). */
    public static func inMemory() throws -> Store { try Store(path: ":memory:") }

    private func migrate() throws {
        let v = try db.scalar("PRAGMA user_version")
        if v >= Store.schemaVersion { return }
        try db.exec("""
        CREATE TABLE IF NOT EXISTS media (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          key TEXT NOT NULL UNIQUE,
          name TEXT NOT NULL,
          isVideo INTEGER NOT NULL DEFAULT 0,
          width INTEGER NOT NULL DEFAULT 0,
          height INTEGER NOT NULL DEFAULT 0,
          durationMs INTEGER NOT NULL DEFAULT 0,
          dateTaken INTEGER NOT NULL,
          dateModified INTEGER NOT NULL DEFAULT 0,
          size INTEGER NOT NULL DEFAULT 0,
          isFavorite INTEGER NOT NULL DEFAULT 0,
          hidden INTEGER NOT NULL DEFAULT 0,
          source TEXT NOT NULL DEFAULT 'OTHER',
          lat REAL, lon REAL, city TEXT, region TEXT, country TEXT,
          analysisVersion INTEGER NOT NULL DEFAULT 0,
          seen INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS media_date ON media(dateTaken DESC);
        CREATE INDEX IF NOT EXISTS media_analysis ON media(analysisVersion);
        CREATE INDEX IF NOT EXISTS media_city ON media(city);
        CREATE TABLE IF NOT EXISTS media_label (
          mediaId INTEGER NOT NULL, label TEXT NOT NULL, confidence REAL NOT NULL,
          PRIMARY KEY (mediaId, label)
        ) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS label_idx ON media_label(label, confidence);
        CREATE VIRTUAL TABLE IF NOT EXISTS media_fts USING fts5(content, tokenize = 'unicode61 remove_diacritics 2');
        CREATE TABLE IF NOT EXISTS face (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          mediaId INTEGER NOT NULL, frameMs INTEGER NOT NULL DEFAULT -1,
          boxLeft REAL NOT NULL, boxTop REAL NOT NULL, boxRight REAL NOT NULL, boxBottom REAL NOT NULL,
          embedding BLOB NOT NULL, quality REAL NOT NULL DEFAULT 0,
          personId INTEGER, confirmed INTEGER NOT NULL DEFAULT 0, rejectedPersonId INTEGER
        );
        CREATE INDEX IF NOT EXISTS face_media ON face(mediaId);
        CREATE INDEX IF NOT EXISTS face_person ON face(personId);
        CREATE TABLE IF NOT EXISTS person (
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, hidden INTEGER NOT NULL DEFAULT 0,
          coverFaceId INTEGER, updatedAt INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS album (
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL COLLATE NOCASE UNIQUE, createdAt INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS album_item (
          albumId INTEGER NOT NULL, mediaId INTEGER NOT NULL, addedAt INTEGER NOT NULL,
          PRIMARY KEY (albumId, mediaId)
        ) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS album_item_media ON album_item(mediaId);
        CREATE TABLE IF NOT EXISTS media_text (mediaId INTEGER PRIMARY KEY, text TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS setting (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        PRAGMA user_version = \(Store.schemaVersion);
        """)
    }

    // MARK: - Media

    static let cols = "id, key, name, isVideo, width, height, durationMs, dateTaken, dateModified, size, isFavorite, source, lat, lon, city, region, country, analysisVersion"

    static func item(_ r: Row) -> MediaItem {
        MediaItem(id: r.int(0), key: r.text(1) ?? "", name: r.text(2) ?? "", isVideo: r.bool(3), width: Int(r.int(4)),
                  height: Int(r.int(5)), durationMs: r.int(6), dateTaken: r.int(7), dateModified: r.int(8), size: r.int(9),
                  isFavorite: r.bool(10), source: Source(rawValue: r.text(11) ?? "") ?? .other, lat: r.optDouble(12),
                  lon: r.optDouble(13), city: r.text(14), region: r.text(15), country: r.text(16),
                  analysisVersion: Int(r.int(17)))
    }

    public enum UpsertResult: Equatable { case inserted(Int64), changed(Int64), unchanged(Int64) }

    /**
     Inserisce o aggiorna un elemento letto dalla libreria. Se il file è cambiato (data di modifica o dimensione)
     l'analisi viene rifatta; i preferiti e la posizione già calcolata restano se non arrivano dati nuovi.
     */
    @discardableResult
    public func upsert(_ m: MediaItem, scanId: Int64 = 0) throws -> UpsertResult {
        if let old = try db.query("SELECT id, dateModified, size, dateTaken, isFavorite, name FROM media WHERE key = ?", [.text(m.key)], {
            (id: $0.int(0), mod: $0.int(1), size: $0.int(2), date: $0.int(3), fav: $0.bool(4), name: $0.text(5) ?? "")
        }).first {
            let changed = old.mod != m.dateModified || old.size != m.size
            if changed {
                try db.run("""
                UPDATE media SET name=?, isVideo=?, width=?, height=?, durationMs=?, dateTaken=?, dateModified=?, size=?,
                  isFavorite=?, source=?, lat=?, lon=?, city=NULL, region=NULL, country=NULL, analysisVersion=0, hidden=0, seen=?
                WHERE id=?
                """, [.text(m.name), .int(m.isVideo ? 1 : 0), .int(Int64(m.width)), .int(Int64(m.height)), .int(m.durationMs),
                      .int(m.dateTaken), .int(m.dateModified), .int(m.size), .int(m.isFavorite ? 1 : 0), .text(m.source.rawValue),
                      m.lat.map { .double($0) } ?? .null, m.lon.map { .double($0) } ?? .null, .int(scanId), .int(old.id)])
                try clearAnalysis(old.id)
                return .changed(old.id)
            }
            try db.run("UPDATE media SET seen=?, hidden=0, isFavorite=?, dateTaken=?, name=? WHERE id=?",
                       [.int(scanId), .int(m.isFavorite ? 1 : 0), .int(m.dateTaken), .text(m.name), .int(old.id)])
            return .unchanged(old.id)
        }
        try db.run("""
        INSERT INTO media (key, name, isVideo, width, height, durationMs, dateTaken, dateModified, size, isFavorite, source, lat, lon, seen)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        """, [.text(m.key), .text(m.name), .int(m.isVideo ? 1 : 0), .int(Int64(m.width)), .int(Int64(m.height)), .int(m.durationMs),
              .int(m.dateTaken), .int(m.dateModified), .int(m.size), .int(m.isFavorite ? 1 : 0), .text(m.source.rawValue),
              m.lat.map { .double($0) } ?? .null, m.lon.map { .double($0) } ?? .null, .int(scanId)])
        return .inserted(db.lastInsertId)
    }

    /** Toglie dal catalogo ciò che non è stato visto nell'ultima scansione di quella sorgente (prefisso della chiave). */
    @discardableResult
    public func removeUnseen(keyPrefix: String, scanId: Int64) throws -> Int {
        let ids = try db.query("SELECT id FROM media WHERE key LIKE ? AND seen != ?", [.text(keyPrefix + "%"), .int(scanId)]) { $0.int(0) }
        try deleteCompletely(ids)
        return ids.count
    }

    public func deleteCompletely(_ ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try db.transaction {
            for chunk in stride(from: 0, to: ids.count, by: 500).map({ Array(ids[$0..<min($0 + 500, ids.count)]) }) {
                let ph = chunk.map { _ in "?" }.joined(separator: ","), a = chunk.map { SQLValue.int($0) }
                try db.run("DELETE FROM media_label WHERE mediaId IN (\(ph))", a)
                try db.run("DELETE FROM media_fts WHERE rowid IN (\(ph))", a)
                try db.run("DELETE FROM media_text WHERE mediaId IN (\(ph))", a)
                try db.run("DELETE FROM face WHERE mediaId IN (\(ph))", a)
                try db.run("DELETE FROM album_item WHERE mediaId IN (\(ph))", a)
                try db.run("DELETE FROM media WHERE id IN (\(ph))", a)
            }
        }
    }

    /** Nasconde subito gli elementi (es. dopo averli spostati nel Cestino) finché la prossima scansione non li ritrova. */
    public func hide(_ ids: [Int64]) throws {
        for id in ids { try db.run("UPDATE media SET hidden = 1 WHERE id = ?", [.int(id)]) }
    }

    public func setFavorite(_ ids: [Int64], _ fav: Bool) throws {
        for id in ids { try db.run("UPDATE media SET isFavorite = ? WHERE id = ?", [.int(fav ? 1 : 0), .int(id)]) }
    }

    public func setKey(_ id: Int64, key: String, name: String) throws {
        try db.run("UPDATE media SET key = ?, name = ? WHERE id = ?", [.text(key), .text(name), .int(id)])
    }

    public func media(_ id: Int64) throws -> MediaItem? {
        try db.query("SELECT \(Store.cols) FROM media WHERE id = ?", [.int(id)], Store.item).first
    }

    public func media(key: String) throws -> MediaItem? {
        try db.query("SELECT \(Store.cols) FROM media WHERE key = ?", [.text(key)], Store.item).first
    }

    public func media(ids: [Int64]) throws -> [MediaItem] {
        guard !ids.isEmpty else { return [] }
        var out: [MediaItem] = []
        for chunk in stride(from: 0, to: ids.count, by: 500).map({ Array(ids[$0..<min($0 + 500, ids.count)]) }) {
            out += try db.query("SELECT \(Store.cols) FROM media WHERE id IN (\(chunk.map { _ in "?" }.joined(separator: ",")))",
                                chunk.map { .int($0) }, Store.item)
        }
        let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return out.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
    }

    public func totalCount() throws -> Int { Int(try db.scalar("SELECT COUNT(*) FROM media WHERE hidden = 0")) }

    // MARK: - Ricerca

    public var minConfidence: Double = 0.30

    /** Tutti i risultati (dal più recente). Sono solo righe leggere: anche 100.000 elementi sono pochi MB. */
    public func search(_ q: SearchQuery, limit: Int? = nil) throws -> [MediaItem] {
        let c = SearchSQL.clause(q, minConfidence: minConfidence)
        let lim = limit.map { " LIMIT \($0)" } ?? ""
        return try db.query("SELECT \(Store.cols) FROM media \(c.whereSQL) ORDER BY dateTaken DESC, id DESC\(lim)", c.args, Store.item)
    }

    public func count(_ q: SearchQuery) throws -> Int {
        let c = SearchSQL.clause(q, minConfidence: minConfidence)
        return Int(try db.scalar("SELECT COUNT(*) FROM media \(c.whereSQL)", c.args))
    }

    public func ids(_ q: SearchQuery) throws -> [Int64] {
        let c = SearchSQL.clause(q, minConfidence: minConfidence)
        return try db.query("SELECT id FROM media \(c.whereSQL) ORDER BY dateTaken DESC, id DESC", c.args) { $0.int(0) }
    }

    // MARK: - Analisi

    /** Elementi da analizzare (versione vecchia), i più recenti per primi. */
    public func pendingAnalysis(version: Int, limit: Int) throws -> [MediaItem] {
        try db.query("SELECT \(Store.cols) FROM media WHERE hidden = 0 AND analysisVersion < ? ORDER BY dateTaken DESC LIMIT ?",
                     [.int(Int64(version)), .int(Int64(limit))], Store.item)
    }

    public func pendingCount(version: Int) throws -> Int {
        Int(try db.scalar("SELECT COUNT(*) FROM media WHERE hidden = 0 AND analysisVersion < ?", [.int(Int64(version))]))
    }

    private func clearAnalysis(_ id: Int64) throws {
        try db.run("DELETE FROM media_label WHERE mediaId = ?", [.int(id)])
        try db.run("DELETE FROM media_fts WHERE rowid = ?", [.int(id)])
        try db.run("DELETE FROM media_text WHERE mediaId = ?", [.int(id)])
        try db.run("DELETE FROM face WHERE mediaId = ? AND confirmed = 0", [.int(id)])
    }

    public struct AnalysisResult: Sendable {
        public var labels: [LabelScore]
        /** Testo letto nella foto, così com'è. */
        public var text: String
        /** Parole in più per la ricerca (es. «scontrino»). */
        public var keywords: String
        public var faces: [FaceRecord]
        public var place: (city: String?, region: String?, country: String?)?
        public init(labels: [LabelScore], text: String, keywords: String = "", faces: [FaceRecord], place: (String?, String?, String?)? = nil) {
            self.labels = labels; self.text = text; self.keywords = keywords; self.faces = faces
            self.place = place.map { (city: $0.0, region: $0.1, country: $0.2) }
        }
    }

    /** Salva il risultato dell'analisi di un elemento (etichette, testo, volti, luogo) in un colpo solo. */
    public func saveAnalysis(_ id: Int64, _ r: AnalysisResult, version: Int, name: String) throws {
        try db.transaction {
            try clearAnalysis(id)
            for l in r.labels {
                try db.run("INSERT OR REPLACE INTO media_label (mediaId, label, confidence) VALUES (?,?,?)",
                           [.int(id), .text(l.label), .double(l.confidence)])
            }
            let place = [r.place?.city, r.place?.region, r.place?.country].compactMap { $0 }.joined(separator: " ")
            let content = [TextNormalizer.normalize(name.replacingOccurrences(of: "_", with: " ")), TextNormalizer.normalize(r.text),
                           TextNormalizer.normalize(r.keywords), TextNormalizer.normalize(place)].filter { !$0.isEmpty }.joined(separator: " ")
            if !content.isEmpty {
                try db.run("INSERT INTO media_fts (rowid, content) VALUES (?, ?)", [.int(id), .text(content)])
            }
            if !r.text.isEmpty {
                try db.run("INSERT OR REPLACE INTO media_text (mediaId, text) VALUES (?, ?)", [.int(id), .text(r.text)])
            }
            for f in r.faces {
                try db.run("""
                INSERT INTO face (mediaId, frameMs, boxLeft, boxTop, boxRight, boxBottom, embedding, quality, personId)
                VALUES (?, -1, ?, ?, ?, ?, ?, ?, NULL)
                """, [.int(id), .double(f.box.l), .double(f.box.t), .double(f.box.r), .double(f.box.b),
                      .blob(FaceMath.toData(f.embedding)), .double(f.quality)])
            }
            if let p = r.place {
                try db.run("UPDATE media SET city=?, region=?, country=? WHERE id=?",
                           [p.city.map { .text($0) } ?? .null, p.region.map { .text($0) } ?? .null,
                            p.country.map { .text($0) } ?? .null, .int(id)])
            }
            try db.run("UPDATE media SET analysisVersion = ? WHERE id = ?", [.int(Int64(version)), .int(id)])
        }
    }

    public func labels(_ id: Int64) throws -> [LabelScore] {
        try db.query("SELECT label, confidence FROM media_label WHERE mediaId = ? ORDER BY confidence DESC", [.int(id)]) {
            LabelScore($0.text(0) ?? "", $0.double(1))
        }
    }

    public func ftsContent(_ id: Int64) throws -> String? {
        try db.query("SELECT content FROM media_fts WHERE rowid = ?", [.int(id)]) { $0.text(0) }.first ?? nil
    }

    /** Il testo letto nella foto, così com'è (per mostrarlo). */
    public func ocrText(_ id: Int64) throws -> String? {
        try db.query("SELECT text FROM media_text WHERE mediaId = ?", [.int(id)]) { $0.text(0) }.first ?? nil
    }

    /** Etichette presenti nel catalogo, con quante foto le hanno (per i suggerimenti). */
    public func labelCounts(minConfidence: Double) throws -> [(String, Int)] {
        try db.query("""
        SELECT label, COUNT(*) c FROM media_label JOIN media m ON m.id = mediaId
        WHERE confidence >= ? AND m.hidden = 0 GROUP BY label ORDER BY c DESC
        """, [.double(minConfidence)]) { ($0.text(0) ?? "", Int($0.int(1))) }
    }

    /** Luoghi noti (città, regioni, paesi) per il riconoscimento nelle frasi. */
    public func knownPlaces() throws -> (cities: [String], regions: [String], countries: [String]) {
        func list(_ col: String) throws -> [String] {
            try db.query("SELECT DISTINCT \(col) FROM media WHERE \(col) IS NOT NULL AND hidden = 0") { $0.text(0) ?? "" }
        }
        return (try list("city"), try list("region"), try list("country"))
    }

    public func placeCounts() throws -> [(city: String, country: String?, count: Int, coverId: Int64)] {
        try db.query("""
        SELECT city, country, COUNT(*), MAX(id) FROM media WHERE city IS NOT NULL AND hidden = 0
        GROUP BY city, country ORDER BY COUNT(*) DESC
        """) { (city: $0.text(0) ?? "", country: $0.text(1), count: Int($0.int(2)), coverId: $0.int(3)) }
    }

    public func months(_ q: SearchQuery) throws -> [MonthCount] {
        let c = SearchSQL.clause(q, minConfidence: minConfidence)
        return try db.query("SELECT \(SearchSQL.month) m, COUNT(*) FROM media \(c.whereSQL) GROUP BY m ORDER BY m DESC", c.args) {
            MonthCount(month: $0.text(0) ?? "", count: Int($0.int(1)))
        }
    }

    // MARK: - Volti e persone

    public func faces(media id: Int64) throws -> [FaceRecord] {
        try db.query("SELECT id, mediaId, boxLeft, boxTop, boxRight, boxBottom, embedding, quality, personId, confirmed FROM face WHERE mediaId = ?",
                     [.int(id)], Store.face)
    }

    static func face(_ r: Row) -> FaceRecord {
        FaceRecord(id: r.int(0), mediaId: r.int(1), box: (r.double(2), r.double(3), r.double(4), r.double(5)),
                   embedding: FaceMath.fromData(r.blob(6)), quality: r.double(7), personId: r.optInt(8), confirmed: r.bool(9))
    }

    /** Raggruppa in persone i volti non ancora assegnati (stessa logica dell'app Android). */
    @discardableResult
    public func clusterFaces(_ clusterer: FaceClusterer = FaceClusterer(), minQuality: Double = 0.0) throws -> Int {
        try db.transaction {
            // Gruppi esistenti.
            var groups: [Int64: FaceGroup] = [:]
            let named = Set(try db.query("SELECT id FROM person WHERE name IS NOT NULL") { $0.int(0) })
            for f in try db.query("SELECT id, mediaId, boxLeft, boxTop, boxRight, boxBottom, embedding, quality, personId, confirmed FROM face WHERE personId IS NOT NULL", [], Store.face) {
                guard let p = f.personId, !f.embedding.isEmpty else { continue }
                if let g = groups[p] { g.add(f.embedding) }
                else { groups[p] = FaceGroup(id: p, sum: FaceMath.normalize(f.embedding), count: 1, named: named.contains(p)) }
            }
            let pending = try db.query("""
            SELECT id, mediaId, boxLeft, boxTop, boxRight, boxBottom, embedding, quality, personId, confirmed, rejectedPersonId
            FROM face WHERE personId IS NULL AND quality >= ? ORDER BY quality DESC
            """, [.double(minQuality)]) { (Store.face($0), $0.optInt(10)) }
            var assigned = 0
            for (f, rejected) in pending where !f.embedding.isEmpty {
                let list = Array(groups.values)
                let pid: Int64
                if let m = clusterer.bestMatch(f.embedding, list, excluded: rejected.map { [$0] } ?? []) {
                    pid = m.id; groups[pid]!.add(f.embedding)
                } else {
                    try db.run("INSERT INTO person (name, coverFaceId, updatedAt) VALUES (NULL, ?, ?)", [.int(f.id), .int(Store.now)])
                    pid = db.lastInsertId
                    groups[pid] = FaceGroup(id: pid, sum: FaceMath.normalize(f.embedding), count: 1, named: false)
                }
                try db.run("UPDATE face SET personId = ? WHERE id = ?", [.int(pid), .int(f.id)])
                assigned += 1
            }
            // Unisce i gruppi senza nome molto simili.
            for (a, b) in clusterer.mergeCandidates(Array(groups.values)) {
                try mergeInto(keep: a, drop: b)
                if let gb = groups[b], let ga = groups[a] {
                    for i in 0..<ga.sum.count where i < gb.sum.count { ga.sum[i] += gb.sum[i] }
                    ga.count += gb.count; groups[b] = nil
                }
            }
            try db.run("DELETE FROM person WHERE name IS NULL AND id NOT IN (SELECT DISTINCT personId FROM face WHERE personId IS NOT NULL)")
            return assigned
        }
    }

    private func mergeInto(keep: Int64, drop: Int64) throws {
        try db.run("UPDATE face SET personId = ? WHERE personId = ?", [.int(keep), .int(drop)])
        try db.run("DELETE FROM person WHERE id = ?", [.int(drop)])
    }

    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /** Persone con almeno [minMedia] foto, prima quelle con il nome, poi le più frequenti. */
    public func people(minMedia: Int = 2, includeHidden: Bool = false) throws -> [Person] {
        try db.query("""
        SELECT p.id, p.name, COUNT(f.id), COUNT(DISTINCT f.mediaId),
          COALESCE(p.coverFaceId, MAX(f.id)) cover
        FROM person p JOIN face f ON f.personId = p.id JOIN media m ON m.id = f.mediaId AND m.hidden = 0
        WHERE (? = 1 OR p.hidden = 0)
        GROUP BY p.id HAVING COUNT(DISTINCT f.mediaId) >= ? OR p.name IS NOT NULL
        ORDER BY p.name IS NULL, COUNT(DISTINCT f.mediaId) DESC
        """, [.int(includeHidden ? 1 : 0), .int(Int64(minMedia))]) { r in
            Person(id: r.int(0), name: r.text(1), faceCount: Int(r.int(2)), mediaCount: Int(r.int(3)), coverFaceId: r.optInt(4),
                   coverMediaId: nil, coverBox: [])
        }.map { p in
            var p = p
            if let fid = p.coverFaceId, let f = try db.query("SELECT mediaId, boxLeft, boxTop, boxRight, boxBottom FROM face WHERE id = ?", [.int(fid)], {
                ($0.int(0), [$0.double(1), $0.double(2), $0.double(3), $0.double(4)])
            }).first {
                p.coverMediaId = f.0; p.coverBox = f.1
            }
            return p
        }
    }

    public func namedPeople() throws -> [(id: Int64, name: String)] {
        try db.query("SELECT id, name FROM person WHERE name IS NOT NULL AND hidden = 0") { (id: $0.int(0), name: $0.text(1) ?? "") }
    }

    /** Dà un nome a una persona; se esiste già qualcuno con lo stesso nome i due gruppi vengono uniti. */
    public func renamePerson(_ id: Int64, _ name: String) throws {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try db.transaction {
            if n.isEmpty { try db.run("UPDATE person SET name = NULL WHERE id = ?", [.int(id)]); return }
            if let other = try db.query("SELECT id FROM person WHERE name = ? COLLATE NOCASE AND id != ?", [.text(n), .int(id)], { $0.int(0) }).first {
                try mergeInto(keep: other, drop: id)
                try db.run("UPDATE person SET name = ?, updatedAt = ? WHERE id = ?", [.text(n), .int(Store.now), .int(other)])
            } else {
                try db.run("UPDATE person SET name = ?, updatedAt = ? WHERE id = ?", [.text(n), .int(Store.now), .int(id)])
            }
            try db.run("UPDATE face SET confirmed = 1 WHERE personId = (SELECT id FROM person WHERE name = ? COLLATE NOCASE)", [.text(n)])
        }
    }

    public func setPersonHidden(_ id: Int64, _ hidden: Bool) throws {
        try db.run("UPDATE person SET hidden = ? WHERE id = ?", [.int(hidden ? 1 : 0), .int(id)])
    }

    /** "Non è questa persona": il volto viene staccato e non verrà più rimesso lì. */
    public func rejectFace(_ faceId: Int64) throws {
        try db.run("UPDATE face SET rejectedPersonId = personId, personId = NULL, confirmed = 0 WHERE id = ?", [.int(faceId)])
    }

    public func faces(person id: Int64) throws -> [FaceRecord] {
        try db.query("SELECT id, mediaId, boxLeft, boxTop, boxRight, boxBottom, embedding, quality, personId, confirmed FROM face WHERE personId = ? ORDER BY quality DESC",
                     [.int(id)], Store.face)
    }

    // MARK: - Album

    public func albums() throws -> [Album] {
        try db.query("""
        SELECT a.id, a.name, COUNT(m.id),
          (SELECT i.mediaId FROM album_item i JOIN media mm ON mm.id = i.mediaId AND mm.hidden = 0
           WHERE i.albumId = a.id ORDER BY mm.dateTaken DESC LIMIT 1)
        FROM album a LEFT JOIN album_item ai ON ai.albumId = a.id LEFT JOIN media m ON m.id = ai.mediaId AND m.hidden = 0
        GROUP BY a.id ORDER BY a.name COLLATE NOCASE
        """) { Album(id: $0.int(0), name: $0.text(1) ?? "", count: Int($0.int(2)), coverMediaId: $0.optInt(3)) }
    }

    public func album(_ id: Int64) throws -> Album? { try albums().first { $0.id == id } }

    public func album(named name: String) throws -> Album? {
        let n = name.trimmingCharacters(in: .whitespaces)
        return try albums().first { $0.name.compare(n, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    public func albumNames() throws -> [String] { try db.query("SELECT name FROM album") { $0.text(0) ?? "" } }

    public func createAlbum(_ name: String) throws -> Int64 {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = try album(named: n) { return a.id }
        try db.run("INSERT INTO album (name, createdAt) VALUES (?, ?)", [.text(n), .int(Store.now)])
        return db.lastInsertId
    }

    /** Aggiunge elementi all'album; restituisce quanti erano nuovi. */
    @discardableResult
    public func addToAlbum(_ albumId: Int64, _ ids: [Int64]) throws -> Int {
        try db.transaction {
            var added = 0
            let now = Store.now
            for id in ids {
                added += try db.run("INSERT OR IGNORE INTO album_item (albumId, mediaId, addedAt) VALUES (?,?,?)", [.int(albumId), .int(id), .int(now)])
            }
            return added
        }
    }

    public func removeFromAlbum(_ albumId: Int64, _ ids: [Int64]) throws {
        for id in ids { try db.run("DELETE FROM album_item WHERE albumId = ? AND mediaId = ?", [.int(albumId), .int(id)]) }
    }

    public func renameAlbum(_ id: Int64, _ name: String) throws {
        try db.run("UPDATE album SET name = ? WHERE id = ?", [.text(name.trimmingCharacters(in: .whitespacesAndNewlines)), .int(id)])
    }

    public func deleteAlbum(_ id: Int64) throws {
        try db.transaction {
            try db.run("DELETE FROM album_item WHERE albumId = ?", [.int(id)])
            try db.run("DELETE FROM album WHERE id = ?", [.int(id)])
        }
    }

    /** Il parser con i luoghi e le persone del catalogo. */
    public func parser(aliases: [String: PlaceFilter] = [:]) throws -> ItalianQueryParser {
        let k = try knownPlaces()
        let places = k.cities.map { PlaceFilter(.city, $0) } + k.regions.map { PlaceFilter(.region, $0) } + k.countries.map { PlaceFilter(.country, $0) }
        // anche i nomi inglesi portano al luogo (salvato in italiano): «Rome» → Roma, «Sicily» → Sicilia
        var all = aliases
        for p in places { if let en = ItalianNames.english(p.value), all[en] == nil { all[en] = p } }
        return ItalianQueryParser(places: .of(places, aliases: all),
                                  people: .of(try namedPeople().map { PersonFilter($0.id, $0.name) }))
    }

    // MARK: - Impostazioni

    public func setting(_ key: String) throws -> String? {
        try db.query("SELECT value FROM setting WHERE key = ?", [.text(key)]) { $0.text(0) }.first ?? nil
    }

    public func setSetting(_ key: String, _ value: String?) throws {
        if let v = value { try db.run("INSERT OR REPLACE INTO setting (key, value) VALUES (?, ?)", [.text(key), .text(v)]) }
        else { try db.run("DELETE FROM setting WHERE key = ?", [.text(key)]) }
    }
}
