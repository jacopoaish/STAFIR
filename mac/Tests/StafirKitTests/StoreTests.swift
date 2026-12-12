import XCTest
@testable import StafirKit
@testable import StafirStore

final class StoreTests: XCTestCase {
    func ms(_ y: Int, _ m: Int, _ d: Int) -> Int64 {
        var c = DateComponents(); c.year = y; c.month = m; c.day = d; c.hour = 12
        return Int64(Calendar.current.date(from: c)!.timeIntervalSince1970 * 1000)
    }

    func seeded() throws -> (Store, [Int64]) {
        let s = try Store.inMemory()
        var ids: [Int64] = []
        let items = [
            MediaItem(key: "file:/a/IMG_1.jpg", name: "IMG_1.jpg", dateTaken: ms(2024, 8, 10), size: 10, source: .camera),
            MediaItem(key: "file:/a/IMG_2.jpg", name: "IMG_2.jpg", dateTaken: ms(2024, 8, 12), size: 10, source: .camera),
            MediaItem(key: "file:/a/VID_3.mov", name: "VID_3.mov", isVideo: true, dateTaken: ms(2023, 1, 5), size: 10, source: .camera),
            MediaItem(key: "ph:XYZ", name: "Schermata.png", dateTaken: ms(2024, 9, 1), size: 10, isFavorite: true, source: .screenshot),
        ]
        for m in items {
            if case .inserted(let id) = try s.upsert(m, scanId: 1) { ids.append(id) } else { XCTFail() }
        }
        return (s, ids)
    }

    func testUpsertSearchAndMonths() throws {
        let (s, ids) = try seeded()
        XCTAssertEqual(try s.totalCount(), 4)
        XCTAssertEqual(try s.search(SearchQuery()).map(\.id), [ids[3], ids[1], ids[0], ids[2]])
        XCTAssertEqual(try s.count(SearchQuery(mediaType: .videos)), 1)
        XCTAssertEqual(try s.count(SearchQuery(favoritesOnly: true)), 1)
        XCTAssertEqual(try s.count(SearchQuery(sources: [.screenshot])), 1)
        let aug = DateRange(ms(2024, 8, 1), ms(2024, 9, 1), "agosto 2024")
        XCTAssertEqual(try s.count(SearchQuery(dateRange: aug)), 2)
        XCTAssertEqual(try s.months(SearchQuery()).map(\.month), ["2024-09", "2024-08", "2023-01"])
        // Stesso file: nessun cambiamento; file modificato: analisi da rifare.
        XCTAssertEqual(try s.upsert(MediaItem(key: "file:/a/IMG_1.jpg", name: "IMG_1.jpg", dateTaken: ms(2024, 8, 10), size: 10), scanId: 2), .unchanged(ids[0]))
        try s.saveAnalysis(ids[1], .init(labels: [LabelScore("dog", 0.9)], text: "", faces: []), version: 3, name: "IMG_2.jpg")
        XCTAssertEqual(try s.pendingCount(version: 3), 3)
        XCTAssertEqual(try s.upsert(MediaItem(key: "file:/a/IMG_2.jpg", name: "IMG_2.jpg", dateTaken: ms(2024, 8, 12), size: 99), scanId: 2), .changed(ids[1]))
        XCTAssertEqual(try s.labels(ids[1]), [])
        XCTAssertEqual(try s.pendingCount(version: 3), 4)
        // Rimozione di ciò che non c'è più nella cartella.
        XCTAssertEqual(try s.removeUnseen(keyPrefix: "file:/a/", scanId: 2), 1)
        XCTAssertNil(try s.media(ids[2]))
        XCTAssertNotNil(try s.media(ids[3]))
    }

    func testLabelsFtsAndParser() throws {
        let (s, ids) = try seeded()
        try s.saveAnalysis(ids[0], .init(labels: [LabelScore("dog", 0.8), LabelScore("beach", 0.6)], text: "Scontrino Caffè Rossi",
                                         faces: [], place: ("Roma", "Lazio", "Italia")), version: 1, name: "IMG_1.jpg")
        try s.saveAnalysis(ids[1], .init(labels: [LabelScore("cat", 0.9)], text: "", faces: []), version: 1, name: "IMG_2.jpg")
        let places = try s.knownPlaces()
        XCTAssertEqual(places.cities, ["Roma"])
        let parser = try s.parser()
        let q = parser.parse("cani al mare a Roma")
        XCTAssertEqual(try s.search(q).map(\.id), [ids[0]])
        XCTAssertEqual(try s.search(parser.parse("gatti")).map(\.id), [ids[1]])
        XCTAssertEqual(try s.search(parser.parse("dogs in Rome")).count, try s.search(parser.parse("cani a Roma")).count)
        XCTAssertEqual(parser.parse("photos in Italy").places, [PlaceFilter(.country, "Italia")])
        XCTAssertEqual(parser.parse("Rome").places, [PlaceFilter(.city, "Roma")])
        // Testo nelle foto, senza accenti e con prefisso.
        XCTAssertEqual(try s.search(SearchQuery(freeText: ["caffe"])).map(\.id), [ids[0]])
        XCTAssertEqual(try s.search(SearchQuery(freeText: ["scontr"])).map(\.id), [ids[0]])
        XCTAssertEqual(try s.search(SearchQuery(freeText: ["pizza"])).count, 0)
        XCTAssertEqual(try s.ocrText(ids[0]), "Scontrino Caffè Rossi")
        try s.saveAnalysis(ids[2], .init(labels: [], text: "Totale 12,50", keywords: "scontrino", faces: []), version: 1, name: "VID_3.mov")
        XCTAssertEqual(try s.search(SearchQuery(freeText: ["scontrino"])).map(\.id).sorted(), [ids[0], ids[2]].sorted())
        XCTAssertEqual(try s.labelCounts(minConfidence: 0.3).count, 3)
        try s.hide([ids[0]])
        XCTAssertEqual(try s.search(q).count, 0)
    }

    func testFacesPeopleAndAlbums() throws {
        let (s, ids) = try seeded()
        func v(_ a: Float, _ b: Float) -> [Float] { FaceMath.normalize([a, b, 0.05, 0.02]) }
        try s.saveAnalysis(ids[0], .init(labels: [], text: "", faces: [FaceRecord(mediaId: ids[0], box: (0.1, 0.1, 0.5, 0.6), embedding: v(1, 0), quality: 0.9)]), version: 1, name: "a")
        try s.saveAnalysis(ids[1], .init(labels: [], text: "", faces: [FaceRecord(mediaId: ids[1], box: (0.1, 0.1, 0.3, 0.3), embedding: v(0.97, 0.05), quality: 0.8),
                                                                    FaceRecord(mediaId: ids[1], box: (0.6, 0.1, 0.7, 0.2), embedding: v(0, 1), quality: 0.7)]), version: 1, name: "b")
        try s.saveAnalysis(ids[2], .init(labels: [], text: "", faces: [FaceRecord(mediaId: ids[2], box: (0.1, 0.1, 0.2, 0.2), embedding: v(0.05, 1), quality: 0.7)]), version: 1, name: "c")
        XCTAssertEqual(try s.clusterFaces(), 4)
        let people = try s.people(minMedia: 2)
        XCTAssertEqual(people.count, 2)
        XCTAssertTrue(people.allSatisfy { $0.mediaCount == 2 && $0.coverMediaId != nil })
        let anna = people.first { p in try! s.faces(person: p.id).contains { $0.mediaId == ids[0] } }!
        try s.renamePerson(anna.id, "Anna")
        XCTAssertEqual(try s.namedPeople().map(\.name), ["Anna"])
        let pq = SearchQuery(people: [PersonFilter(anna.id, "Anna")])
        XCTAssertEqual(Set(try s.ids(pq)), [ids[0], ids[1]])
        let parser = try s.parser()
        XCTAssertEqual(Set(try s.ids(parser.parse("foto con Anna"))), [ids[0], ids[1]])
        // Stesso nome a un'altra persona: i gruppi si uniscono.
        let other = try s.people(minMedia: 1).first { $0.name == nil }!
        try s.renamePerson(other.id, "anna")
        XCTAssertEqual(try s.people(minMedia: 1).count, 1)
        // Volto rifiutato: non torna nella stessa persona.
        let f = try s.faces(media: ids[0]).first!
        try s.rejectFace(f.id)
        try s.clusterFaces()
        XCTAssertNotEqual(try s.faces(media: ids[0]).first!.personId, f.personId)

        // Album.
        let a = try s.createAlbum("Vacanze")
        XCTAssertEqual(try s.createAlbum("vacanze"), a)
        XCTAssertEqual(try s.addToAlbum(a, [ids[0], ids[1]]), 2)
        XCTAssertEqual(try s.addToAlbum(a, [ids[1], ids[3]]), 1)
        XCTAssertEqual(try s.album(a)?.count, 3)
        XCTAssertEqual(try s.album(a)?.coverMediaId, ids[3])
        var q = SearchQuery(mediaType: .photos); q.albumId = a
        XCTAssertEqual(try s.count(q), 3)
        try s.deleteCompletely([ids[3]])
        XCTAssertEqual(try s.album(named: "VACANZE")?.count, 2)
        try s.renameAlbum(a, "Estate"); XCTAssertEqual(try s.albumNames(), ["Estate"])
        try s.deleteAlbum(a); XCTAssertEqual(try s.albums().count, 0)
        try s.setSetting("x", "1"); XCTAssertEqual(try s.setting("x"), "1")
    }
}
