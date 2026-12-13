import XCTest
@testable import StafirKit

final class EnglishTests: XCTestCase {
    let tz = TimeZone(identifier: "Europe/Rome")!
    lazy var places = PlaceDirectory.of([PlaceFilter(.city, "Roma"), PlaceFilter(.region, "Sicilia"), PlaceFilter(.country, "Italia")],
                                        aliases: ["Rome": PlaceFilter(.city, "Roma"), "Sicily": PlaceFilter(.region, "Sicilia")])
    lazy var parser = ItalianQueryParser(places: places, people: .of([PersonFilter(7, "Anna")]), timeZone: tz, today: { Day(2026, 11, 6) })

    func ids(_ q: SearchQuery) -> [String] { q.concepts.map(\.id).sorted() }

    func testEnglishSearches() {
        var q = parser.parse("dogs at the beach last summer")
        XCTAssertEqual(ids(q), ["dog", "sea"])
        XCTAssertEqual(q.dateRange?.label, "summer 2026")
        XCTAssertTrue(q.freeText.isEmpty, "\(q.freeText)")

        q = parser.parse("videos from Rome in March 2024")
        XCTAssertEqual(q.mediaType, .videos)
        XCTAssertEqual(q.places, [PlaceFilter(.city, "Roma")])
        XCTAssertEqual(q.dateRange?.label, "March 2024")

        q = parser.parse("photos with Anna in Sicily")
        XCTAssertEqual(q.people.map(\.id), [7])
        XCTAssertEqual(q.places, [PlaceFilter(.region, "Sicilia")])
        XCTAssertEqual(q.mediaType, .photos)

        q = parser.parse("whatsapp screenshots from the last 3 weeks")
        XCTAssertEqual(q.sources, [.whatsapp, .screenshot])
        XCTAssertEqual(q.dateRange?.label, "last 3 weeks")

        q = parser.parse("my favorite pictures of cats and puppies")
        XCTAssertTrue(q.favoritesOnly)
        XCTAssertEqual(ids(q), ["cat", "dog"])

        q = parser.parse("receipts from may 2024")
        XCTAssertEqual(ids(q), ["receipts"])
        XCTAssertEqual(q.dateRange?.label, "May 2024")

        q = parser.parse("selfies yesterday")
        XCTAssertEqual(ids(q), ["selfie"]); XCTAssertEqual(q.dateRange?.label, "yesterday")

        q = parser.parse("sunset in the mountains this year")
        XCTAssertEqual(ids(q), ["mountain", "sunset"]); XCTAssertEqual(q.dateRange?.label, "this year")

        q = parser.parse("photos from 2019 to 2021")
        XCTAssertEqual(q.dateRange?.label, "2019–2021")

        q = parser.parse("may I see the carbonara")
        XCTAssertNil(q.dateRange)
        XCTAssertEqual(q.freeText, ["carbonara"])

        q = parser.parse("living room")
        XCTAssertEqual(ids(q), ["indoor"])
    }

    func testItalianStillWorks() {
        let q = parser.parse("cani al mare l'estate scorsa a Roma")
        XCTAssertEqual(ids(q), ["dog", "sea"])
        XCTAssertEqual(q.places, [PlaceFilter(.city, "Roma")])
        XCTAssertEqual(q.dateRange?.label, "estate 2026")
        XCTAssertEqual(parser.parse("la scorsa primavera").dateRange?.label, "primavera 2026")
        XCTAssertEqual(parser.parse("l'inverno scorso").dateRange?.label, "inverno 2026")
        XCTAssertEqual(parser.parse("last autumn").dateRange?.label, "autumn 2025")
    }

    func testEnglishCommands() {
        var c = CommandParser.parse("create an album called Sea with beach photos")
        XCTAssertEqual(c?.action, .createAlbum); XCTAssertEqual(c?.target, "Sea"); XCTAssertEqual(c?.query, "beach photos")
        c = CommandParser.parse("add the photos of Rome to album Trips")
        XCTAssertEqual(c?.action, .addToAlbum); XCTAssertEqual(c?.target, "Trips"); XCTAssertEqual(c?.query, "photos of Rome")
        c = CommandParser.parse("add the dog photos to favorites")
        XCTAssertEqual(c?.action, .favorite); XCTAssertEqual(c?.query, "dog photos")
        c = CommandParser.parse("remove screenshots from favorites")
        XCTAssertEqual(c?.action, .unfavorite); XCTAssertEqual(c?.query, "screenshots")
        c = CommandParser.parse("move the screenshots of 2022 to the trash")
        XCTAssertEqual(c?.action, .trash); XCTAssertEqual(c?.query, "screenshots of 2022")
        c = CommandParser.parse("delete blurry photos")
        XCTAssertEqual(c?.action, .trash)
        c = CommandParser.parse("please share yesterday's photos")
        XCTAssertEqual(c?.action, .share)
        c = CommandParser.parse("move the receipts to folder Taxes")
        XCTAssertEqual(c?.action, .moveToFolder); XCTAssertEqual(c?.target, "Taxes"); XCTAssertEqual(c?.query, "receipts")
        XCTAssertNil(CommandParser.parse("dogs at the beach"))
        XCTAssertNil(CommandParser.parse("photos of the new year party"))
    }

    func testLocalization() {
        let saved = Lang.current
        defer { Lang.current = saved }
        Lang.current = .en
        XCTAssertEqual(L("Libreria"), "Library")
        XCTAssertEqual(L("Album «%@»: %@", "Sea", "3 items"), "Album «Sea»: 3 items")
        XCTAssertEqual(Vocabulary.concept(id: "dog")?.name, "Dogs")
        XCTAssertEqual(ItalianNames.display("Roma"), "Rome")
        XCTAssertEqual(ItalianNames.display("Italia"), "Italy")
        XCTAssertEqual(Source.whatsapp.localized, "WhatsApp")
        Lang.current = .it
        XCTAssertEqual(L("Libreria"), "Libreria")
        XCTAssertEqual(ItalianNames.display("Roma"), "Roma")
        let d = UserDefaults(suiteName: "stafir-test")!
        d.removeObject(forKey: "language")
        XCTAssertEqual(Lang.detect(defaults: d, preferred: ["en-GB"]), .en)
        XCTAssertEqual(Lang.detect(defaults: d, preferred: ["it-IT"]), .it)
        d.set("it", forKey: "language")
        XCTAssertEqual(Lang.detect(defaults: d, preferred: ["en-US"]), .it)
    }

    /** Ogni scritta dell'interfaccia del Mac (L("…")) deve avere la traduzione inglese. */
    func testEveryUIStringHasEnglish() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources")
        let re = try NSRegularExpression(pattern: "\\bL\\(\"((?:[^\"\\\\]|\\\\.)*)\"")
        var missing: [String] = []
        let fm = FileManager.default
        for dir in ["StafirMac", "StafirKit", "StafirStore"] {
            for f in (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(dir).path)) ?? [] where f.hasSuffix(".swift") {
                let s = try String(contentsOf: root.appendingPathComponent(dir).appendingPathComponent(f), encoding: .utf8)
                for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                    let key = String(s[Range(m.range(at: 1), in: s)!]).replacingOccurrences(of: "\\\"", with: "\"")
                    if Strings.en[key] == nil && !missing.contains(key) { missing.append(key) }
                }
            }
        }
        // anche le parole passate a Fmt.count e i nomi delle azioni e delle provenienze
        let countWords = ["elemento", "elementi", "foto", "risultato", "risultati", "selezionato", "selezionati", "elemento aggiunto", "elementi aggiunti", "elemento tolto", "elementi tolti", "elemento spostato", "elementi spostati"]
        let dynamic = Adjustments.Slider.allCases.map(\.italian) + PhotoFilter.allCases.map(\.italian) + SubjectEffect.allCases.map(\.italian)
        for k in countWords + dynamic + Action.allCases.map(\.italian) + Source.allCases.map(\.italian) where Strings.en[k] == nil && !missing.contains(k) { missing.append(k) }
        XCTAssertEqual(missing, [], "Scritte senza inglese:\n" + missing.joined(separator: "\n"))
    }
}
