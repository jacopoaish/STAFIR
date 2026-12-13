import XCTest
@testable import StafirKit

final class ParserTests: XCTestCase {
    let tz = TimeZone(identifier: "Europe/Rome")!
    lazy var places = PlaceDirectory.of([
        PlaceFilter(.city, "Roma"), PlaceFilter(.city, "Reggio Emilia"), PlaceFilter(.region, "Sicilia"), PlaceFilter(.country, "Italia"),
    ])
    lazy var parser = ItalianQueryParser(places: places, timeZone: tz, today: { Day(2026, 11, 6) })
    func ms(_ y: Int, _ m: Int, _ d: Int) -> Int64 { Day(y, m, d).startMs(tz) }

    func testReceiptsInRomeIn2024() {
        let q = parser.parse("scontrini di ristoranti a Roma nel 2024")
        XCTAssertEqual(q.concepts.map(\.id), ["receipts"])
        XCTAssertEqual(q.places, [PlaceFilter(.city, "Roma")])
        XCTAssertEqual(q.dateRange?.fromMs, ms(2024, 1, 1))
        XCTAssertEqual(q.dateRange?.toMs, ms(2025, 1, 1))
        XCTAssertEqual(q.freeText, ["ristoranti"])
    }

    func testVideoInMountainsWithSnow() {
        let q = parser.parse("video in montagna con la neve")
        XCTAssertEqual(q.mediaType, .videos)
        XCTAssertEqual(Set(q.concepts.map(\.id)), ["mountain", "snow"])
        XCTAssertTrue(q.freeText.isEmpty)
    }

    func testCommandNotYetRunnable() {
        let q = parser.parse("crea un carosello con le 10 foto migliori della Sicilia")
        XCTAssertEqual(q.commandVerb, "crea")
        XCTAssertEqual(q.mediaType, .photos)
        XCTAssertEqual(q.places, [PlaceFilter(.region, "Sicilia")])
    }

    func testMonths() {
        XCTAssertEqual(parser.parse("foto di dicembre").dateRange?.fromMs, ms(2025, 12, 1))
        XCTAssertEqual(parser.parse("foto di agosto").dateRange?.fromMs, ms(2026, 8, 1))
        let q = parser.parse("agosto 2023 spiaggia")
        XCTAssertEqual(q.dateRange?.fromMs, ms(2023, 8, 1))
        XCTAssertEqual(q.dateRange?.toMs, ms(2023, 9, 1))
        XCTAssertEqual(q.concepts.map(\.id), ["sea"])
    }

    func testRelativeDates() {
        XCTAssertEqual(parser.parse("ieri").dateRange?.fromMs, ms(2026, 11, 5))
        XCTAssertEqual(parser.parse("l'anno scorso").dateRange?.fromMs, ms(2025, 1, 1))
        XCTAssertEqual(parser.parse("mese scorso").dateRange?.fromMs, ms(2026, 10, 1))
        XCTAssertEqual(parser.parse("negli ultimi 30 giorni").dateRange?.fromMs, ms(2026, 10, 8))
        XCTAssertEqual(parser.parse("dal 2020 al 2022").dateRange?.fromMs, ms(2020, 1, 1))
        XCTAssertEqual(parser.parse("dal 2020 al 2022").dateRange?.toMs, ms(2023, 1, 1))
        XCTAssertEqual(parser.parse("questa settimana").dateRange?.fromMs, ms(2026, 11, 2)) // lunedì
        XCTAssertEqual(parser.parse("estate 2023").dateRange?.fromMs, ms(2023, 6, 1))
    }

    func testSourcesFavoritesPlaces() {
        let q = parser.parse("screenshot preferiti")
        XCTAssertEqual(q.sources, [.screenshot])
        XCTAssertTrue(q.favoritesOnly)
        XCTAssertEqual(parser.parse("foto sfocate di whatsapp").sources, [.whatsapp])
        let t = parser.parse("tramonto a reggio emilia")
        XCTAssertEqual(t.places, [PlaceFilter(.city, "Reggio Emilia")])
        XCTAssertEqual(t.concepts.map(\.id), ["sunset"])
    }

    func testAccentsPluralsAndEmpty() {
        XCTAssertEqual(Set(parser.parse("CITTÀ di notte").concepts.map(\.id)), ["city", "night"])
        XCTAssertEqual(parser.parse("cani").concepts.map(\.id), ["dog"])
        XCTAssertEqual(parser.parse("gatti").concepts.map(\.id), ["cat"])
        XCTAssertEqual(parser.parse("montagne").concepts.map(\.id), ["mountain"])
        XCTAssertTrue(parser.parse("   ").isEmpty)
        XCTAssertEqual(parser.parse("foto e video del mare").mediaType, .any)
        let m = parser.parse("mar")
        XCTAssertNil(m.dateRange)
        XCTAssertEqual(m.freeText, ["mar"])
    }

    func testPeopleByName() {
        let p = ItalianQueryParser(places: places, people: .of([PersonFilter(1, "Marco"), PersonFilter(2, "Zia Maria")]), timeZone: tz, today: { Day(2026, 11, 6) })
        let q = p.parse("Marco al mare")
        XCTAssertEqual(q.people, [PersonFilter(1, "Marco")])
        XCTAssertEqual(q.concepts.map(\.id), ["sea"])
        XCTAssertTrue(q.freeText.isEmpty)
        let q2 = p.parse("zia maria e marco a Roma nel 2024")
        XCTAssertEqual(Set(q2.people.map(\.id)), [1, 2])
        XCTAssertTrue(q2.explain().contains("👤 Marco"))
    }

    func testDetailedRequests() {
        XCTAssertEqual(Set(parser.parse("selfie col mare dietro").concepts.map(\.id)), ["selfie", "sea"])
        XCTAssertEqual(parser.parse("tutti gli scontrini").concepts.map(\.id), ["receipts"])
    }
}

final class CommandTests: XCTestCase {
    func p(_ s: String) -> ActionCommand? { CommandParser.parse(s) }

    func testAlbums() {
        XCTAssertEqual(p("crea un album Canada con le foto in Canada"), ActionCommand(.createAlbum, "Canada", "le foto in Canada"))
        XCTAssertEqual(p("Crea un album chiamato «Vacanze al mare» con foto del mare 2023"), ActionCommand(.createAlbum, "Vacanze al mare", "foto del mare 2023"))
        XCTAssertEqual(p("crea l'album famiglia"), ActionCommand(.createAlbum, "Famiglia", ""))
        XCTAssertEqual(p("per favore fai un nuovo album Viaggi con i video in Colombia"), ActionCommand(.createAlbum, "Viaggi", "i video in Colombia"))
        XCTAssertEqual(p("metti le foto di Marco nell'album Famiglia"), ActionCommand(.addToAlbum, "Famiglia", "le foto di Marco"))
        XCTAssertEqual(p("aggiungi gli scontrini del 2024 all'album lavoro"), ActionCommand(.addToAlbum, "Lavoro", "gli scontrini del 2024"))
    }

    func testOtherActions() {
        XCTAssertEqual(p("sposta gli screenshot del 2022 nella cartella Archivio"), ActionCommand(.moveToFolder, "Archivio", "gli screenshot del 2022"))
        XCTAssertEqual(p("aggiungi ai preferiti i selfie in Colombia"), ActionCommand(.favorite, nil, "i selfie in Colombia"))
        XCTAssertEqual(p("metti tra i preferiti le foto di Marco"), ActionCommand(.favorite, nil, "le foto di Marco"))
        XCTAssertEqual(p("togli dai preferiti gli screenshot"), ActionCommand(.unfavorite, nil, "gli screenshot"))
        XCTAssertEqual(p("elimina gli screenshot del 2021"), ActionCommand(.trash, nil, "gli screenshot del 2021"))
        XCTAssertEqual(p("sposta nel cestino i video di WhatsApp"), ActionCommand(.trash, nil, "i video di WhatsApp"))
        XCTAssertEqual(p("condividi le foto del mare di agosto"), ActionCommand(.share, nil, "le foto del mare di agosto"))
    }

    func testSearchesAreNotCommands() {
        XCTAssertNil(p("foto del mare 2023"))
        XCTAssertNil(p("album di famiglia"))
        XCTAssertNil(p(""))
        XCTAssertNil(p("crea un carosello con le foto del mare"))
    }
}

final class HelpersTests: XCTestCase {
    func testSourceClassifier() {
        XCTAssertEqual(SourceClassifier.classify(path: "Pictures/", name: "IMG-20240110-WA0003.jpg"), .whatsapp)
        XCTAssertEqual(SourceClassifier.classify(path: "DCIM/Camera/", name: "IMG_20240502_173000.jpg"), .camera)
        XCTAssertEqual(SourceClassifier.classify(path: "Desktop/", name: "Screenshot 2024-05-02 alle 17.30.00.png"), .screenshot)
        XCTAssertEqual(SourceClassifier.classify(path: "DCIM/Camera/", name: "IMG_20240502_173000 modificata 2.jpg"), .edited)
        XCTAssertEqual(SourceClassifier.classify(path: "Desktop/", name: "IMG_1 edited.heic"), .edited)
        XCTAssertEqual(SourceClassifier.classify(path: "Downloads/", name: "a.jpg"), .download)
    }

    func testFileNameDates() {
        let tz = TimeZone(identifier: "Europe/Rome")!
        XCTAssertEqual(FileNameDates.parse("IMG_20240502_173000.jpg", timeZone: tz), FileNameDates.toMillis(2024, 5, 2, 17, 30, 0, tz))
        XCTAssertEqual(FileNameDates.parse("IMG-20240110-WA0003.jpg", timeZone: tz), FileNameDates.toMillis(2024, 1, 10, 12, 0, 0, tz))
        XCTAssertEqual(FileNameDates.parse("Screenshot 2024-05-02 alle 17.30.00.png", timeZone: tz), FileNameDates.toMillis(2024, 5, 2, 17, 30, 0, tz))
        XCTAssertNil(FileNameDates.parse("vacanze.jpg", timeZone: tz))
    }

    func testReceipts() {
        XCTAssertTrue(ReceiptDetector.isReceipt("ESSELUNGA\nTOTALE EURO 12,50\nCONTANTI 20,00\nRESTO 7,50"))
        XCTAssertFalse(ReceiptDetector.isReceipt("Benvenuti a Roma"))
    }

    func testFaces() {
        let a = FaceMath.normalize([1, 0, 0]), b = FaceMath.normalize([0.9, 0.1, 0]), c = FaceMath.normalize([0, 1, 0])
        let g = FaceGroup(id: 1, sum: [], count: 0, named: false); g.add(a)
        let cl = FaceClusterer()
        XCTAssertEqual(cl.bestMatch(b, [g])?.id, 1)
        XCTAssertNil(cl.bestMatch(c, [g]))
        XCTAssertEqual(FaceMath.fromData(FaceMath.toData(b)), b)
    }

    func testVocabularyAndSQL() {
        XCTAssertEqual(Vocabulary.normalizeLabel("Water_Body"), "water body")
        XCTAssertEqual(Vocabulary.concepts(forLabels: ["seashore"]).map(\.id), ["sea"])
        XCTAssertEqual(Vocabulary.italianLabel("beach"), "spiaggia")
        let c = SearchSQL.clause(SearchQuery(mediaType: .photos, favoritesOnly: true, albumId: 3), minConfidence: 0.5)
        XCTAssertEqual(c.whereSQL, "WHERE hidden = 0 AND isVideo = 0 AND isFavorite = 1 AND id IN (SELECT mediaId FROM album_item WHERE albumId = ?)")
        XCTAssertEqual(c.args, [.int(3)])
    }
}

final class GeocoderTests: XCTestCase {
    func testLookup() {
        let tsv = "Rome\t41.89193\t12.51133\tIT\tLatium\nVatican City\t41.90268\t12.45414\tVA\t\nEsplugues de Llobregat\t41.37732\t2.08809\tES\tCatalonia\nPalermo\t38.13205\t13.33561\tIT\tSicily\nBarcelona\t41.38879\t2.15899\tES\tCatalonia\n"
        let g = OfflineGeocoder(tsv: tsv)
        XCTAssertEqual(g.count, 5)
        XCTAssertEqual(g.lookup(latitude: 41.8986, longitude: 12.4769)?.city, "Roma")
        XCTAssertEqual(g.lookup(latitude: 41.3809, longitude: 2.1228)?.city, "Barcellona")
        XCTAssertEqual(g.lookup(latitude: 41.9022, longitude: 12.4539)?.city, "Roma")
        XCTAssertEqual(g.lookup(latitude: 41.9028, longitude: 12.4964), Place(city: "Roma", region: "Lazio", country: "Italia", countryCode: "IT"))
        XCTAssertEqual(g.lookup(latitude: 38.1938, longitude: 13.3275)?.city, "Palermo")
        XCTAssertEqual(g.lookup(latitude: 41.3809, longitude: 2.1228)?.region, "Catalogna")
        XCTAssertNil(g.lookup(latitude: 39.5, longitude: 12.9)?.city)   // in mare, lontano: niente città
        XCTAssertNil(g.lookup(latitude: 0, longitude: 0))
    }
}

final class VideoLocationTests: XCTestCase {
    func testFixtureVideo() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../tools/smoke/fixtures/VID_20230815_102000.mp4")
        let ll = try XCTUnwrap(VideoLocation.read(url))
        XCTAssertEqual(ll.0, 38.1938, accuracy: 0.0001)
        XCTAssertEqual(ll.1, 13.3275, accuracy: 0.0001)
        XCTAssertNil(VideoLocation.read(url.deletingLastPathComponent().appendingPathComponent("IMG_20240502_173000.jpg")))
        XCTAssertEqual(VideoLocation.parseISO6709("-33.8688+151.2093+012.000/")?.1, 151.2093)
    }
}
