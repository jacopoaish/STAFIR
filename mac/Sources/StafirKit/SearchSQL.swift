import Foundation

/** Un valore da passare a SQLite. */
public enum SQLValue: Equatable, Sendable {
    case int(Int64), double(Double), text(String), blob(Data), null
}

/** Trasforma una SearchQuery in SQL sul database locale (stessa logica dell'app Android). */
public enum SearchSQL {
    public struct Clause: Equatable { public var whereSQL: String; public var args: [SQLValue] }

    /** Selfie dai volti: foto con al massimo 3 volti, di cui uno grande e vicino. */
    public static let selfieByFace =
        "(isVideo = 0 AND source != 'SCREENSHOT' AND id IN (SELECT mediaId FROM face WHERE frameMs < 0 " +
        "GROUP BY mediaId HAVING COUNT(*) <= 3 AND MAX((boxRight - boxLeft) * (boxBottom - boxTop)) >= 0.06))"

    public static func clause(_ q: SearchQuery, minConfidence: Double) -> Clause {
        var clauses: [String] = ["hidden = 0"]
        var args: [SQLValue] = []
        switch q.mediaType {
        case .photos: clauses.append("isVideo = 0")
        case .videos: clauses.append("isVideo = 1")
        case .any: break
        }
        if let d = q.dateRange {
            clauses.append("dateTaken >= ? AND dateTaken < ?"); args += [.int(d.fromMs), .int(d.toMs)]
        }
        if !q.sources.isEmpty {
            let s = Source.allCases.filter { q.sources.contains($0) }
            clauses.append("source IN (\(s.map { _ in "?" }.joined(separator: ",")))"); args += s.map { .text($0.rawValue) }
        }
        if !q.places.isEmpty {
            let parts = q.places.map { p -> String in
                args.append(.text(p.value))
                switch p.level { case .city: return "city = ?"; case .region: return "region = ?"; case .country: return "country = ?" }
            }
            clauses.append("(" + parts.joined(separator: " OR ") + ")")
        }
        if q.favoritesOnly { clauses.append("isFavorite = 1") }
        if let a = q.albumId { clauses.append("id IN (SELECT mediaId FROM album_item WHERE albumId = ?)"); args.append(.int(a)) }
        for p in q.people { clauses.append("id IN (SELECT mediaId FROM face WHERE personId = ?)"); args.append(.int(p.id)) }
        for c in q.concepts where !c.labels.isEmpty {
            let labels = c.labels.filter { $0 != Vocabulary.selfieFace }.sorted()
            let lc = "id IN (SELECT mediaId FROM media_label WHERE label IN (\(labels.map { _ in "?" }.joined(separator: ","))) AND confidence >= ?)"
            args += labels.map { .text($0) }; args.append(.double(minConfidence))
            clauses.append(c.labels.contains(Vocabulary.selfieFace) ? "(\(lc) OR \(selfieByFace))" : lc)
        }
        let terms = q.freeText.map { TextNormalizer.normalize($0).replacingOccurrences(of: " ", with: "") }.filter { !$0.isEmpty }
        if !terms.isEmpty {
            clauses.append("id IN (SELECT rowid FROM media_fts WHERE media_fts MATCH ?)")
            args.append(.text(terms.map { "\($0)*" }.joined(separator: " ")))
        }
        return Clause(whereSQL: "WHERE " + clauses.joined(separator: " AND "), args: args)
    }

    /** Mese di scatto ("2024-08") nel fuso del computer. */
    public static let month = "strftime('%Y-%m', dateTaken / 1000, 'unixepoch', 'localtime')"
}
