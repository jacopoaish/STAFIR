import Foundation

/** Elenco dei luoghi conosciuti (quelli presenti nell'archivio), per riconoscerli nelle frasi. */
public struct PlaceDirectory: Sendable {
    private let map: [String: PlaceFilter]
    public static let empty = PlaceDirectory(map: [:])
    init(map: [String: PlaceFilter]) { self.map = map }

    public static func of(_ places: [PlaceFilter], aliases: [String: PlaceFilter] = [:]) -> PlaceDirectory {
        var m: [String: PlaceFilter] = [:]
        // a parità di nome il paese vince sulla regione, che vince sulla città
        for p in places.sorted(by: { $0.level.rawValue > $1.level.rawValue }) {
            let k = TextNormalizer.normalize(p.value); if m[k] == nil { m[k] = p }
        }
        for (k, v) in aliases { let n = TextNormalizer.normalize(k); if m[n] == nil { m[n] = v } }
        return PlaceDirectory(map: m)
    }
    public func lookup(_ normalizedPhrase: String) -> PlaceFilter? { map[normalizedPhrase] }
}

/** Persone con un nome, per riconoscerle nelle frasi. */
public struct PersonDirectory: Sendable {
    private let map: [String: PersonFilter]
    public static let empty = PersonDirectory(map: [:])
    init(map: [String: PersonFilter]) { self.map = map }
    public static func of(_ people: [PersonFilter]) -> PersonDirectory {
        var m: [String: PersonFilter] = [:]
        for p in people { let k = TextNormalizer.normalize(p.name); if m[k] == nil { m[k] = p } }
        return PersonDirectory(map: m)
    }
    public func lookup(_ normalizedPhrase: String) -> PersonFilter? { map[normalizedPhrase] }
}

/** Comprende frasi in italiano naturale e le trasforma in una SearchQuery (a regole, < 1 ms). */
public struct ItalianQueryParser: Sendable {
    let places: PlaceDirectory
    let people: PersonDirectory
    let timeZone: TimeZone
    let today: @Sendable () -> Day

    public init(places: PlaceDirectory = .empty, people: PersonDirectory = .empty, timeZone: TimeZone = .current, today: (@Sendable () -> Day)? = nil) {
        self.places = places; self.people = people; self.timeZone = timeZone
        let tz = timeZone
        self.today = today ?? { Day.today(tz) }
    }

    public func parse(_ text: String) -> SearchQuery {
        let tokens = TextNormalizer.tokens(text)
        if tokens.isEmpty { return SearchQuery() }
        var wantsPhotos = false, wantsVideos = false
        var dateRange: DateRange? = nil
        var sources = Set<Source>()
        var placeFilters: [PlaceFilter] = []
        var personFilters: [PersonFilter] = []
        var concepts: [Concept] = []
        var favorites = false
        var free: [String] = []
        var command: String? = nil
        let now = today()
        var i = 0
        while i < tokens.count {
            let t = tokens[i]
            // 1) comandi (solo come prime parole)
            if command == nil && i <= 1, let cmd = Self.commands[t] { command = cmd; i += 1; continue }
            // 2) date
            if let (range, used) = DateExpressions.match(tokens, i, today: now, tz: timeZone)
                ?? DateExpressions.matchEnglish(tokens, i, today: now, tz: timeZone) {
                if let d = dateRange { dateRange = DateRange(min(d.fromMs, range.fromMs), max(d.toMs, range.toMs), "\(d.label) – \(range.label)") }
                else { dateRange = range }
                i += used; continue
            }
            // 3) tipo
            if Self.videoWords.contains(t) { wantsVideos = true; i += 1; continue }
            if Self.photoWords.contains(t) { wantsPhotos = true; i += 1; continue }
            // 4) provenienza (anche due parole)
            if i + 1 < tokens.count, let s = Self.sourceWords["\(t) \(tokens[i + 1])"] { sources.insert(s); i += 2; continue }
            if let s = Self.sourceWords[t] { sources.insert(s); i += 1; continue }
            // 5) preferiti
            if Self.favoriteWords.contains(t) { favorites = true; i += 1; continue }
            // 5b) persone con un nome (anche di più parole)
            var matched = false
            for len in stride(from: 3, through: 1, by: -1) where i + len <= tokens.count {
                if let p = people.lookup(tokens[i..<(i + len)].joined(separator: " ")) { personFilters.append(p); i += len; matched = true; break }
            }
            if matched { continue }
            // 6) luoghi su più parole
            for len in stride(from: 4, through: 2, by: -1) where i + len <= tokens.count {
                if let p = places.lookup(tokens[i..<(i + len)].joined(separator: " ")) { placeFilters.append(p); i += len; matched = true; break }
            }
            if matched { continue }
            // 7) parole vuote
            if Self.stopwords.contains(t) || t.allSatisfy(\.isNumber) { i += 1; continue }
            if command != nil && Self.commandObjects.contains(t) { i += 1; continue }
            // 8a) concetti di due parole inglesi («living room»)
            if i + 1 < tokens.count, let c = Vocabulary.concept(forPhrase: "\(t) \(tokens[i + 1])") {
                if !concepts.contains(where: { $0.id == c.id }) { concepts.append(c) }
                i += 2; continue
            }
            // 8) concetti
            if let c = Vocabulary.concept(forWord: t) ?? Self.singularCandidates(t).lazy.compactMap({ Vocabulary.concept(forWord: $0) }).first {
                if !concepts.contains(where: { $0.id == c.id }) { concepts.append(c) }
                i += 1; continue
            }
            // 9) luogo di una parola
            if let p = places.lookup(t) { placeFilters.append(p); i += 1; continue }
            // 10) testo libero
            if t.count >= 2 { free.append(t) }
            i += 1
        }
        let type: MediaTypeFilter = wantsVideos && !wantsPhotos ? .videos : (wantsPhotos && !wantsVideos ? .photos : .any)
        func uniq<T: Hashable>(_ a: [T]) -> [T] { var s = Set<T>(); return a.filter { s.insert($0).inserted } }
        var people: [PersonFilter] = []
        for p in personFilters where !people.contains(where: { $0.id == p.id }) { people.append(p) }
        return SearchQuery(mediaType: type, dateRange: dateRange, sources: sources, places: uniq(placeFilters), people: people,
                           concepts: concepts, favoritesOnly: favorites, freeText: uniq(free), commandVerb: command)
    }

    static func singularCandidates(_ t: String) -> [String] {
        guard t.count >= 4 else { return [] }
        let base = String(t.dropLast())
        if t.hasSuffix("i") { return [base + "o", base + "e", base + "a"] }
        if t.hasSuffix("he") { return [String(t.dropLast(2)) + "a"] }
        if t.hasSuffix("ies") { return [String(t.dropLast(3)) + "y"] }               // puppies → puppy
        if t.hasSuffix("es") { return [String(t.dropLast(2)), base, base + "a", base + "o"] }  // beaches → beach
        if t.hasSuffix("s") { return [base] }                                         // dogs → dog
        if t.hasSuffix("e") { return [base + "a", base + "o"] }
        return []
    }

    static let videoWords: Set<String> = ["video", "filmato", "filmati", "filmino", "filmini", "clip", "registrazione", "registrazioni",
                                          "videos", "movie", "movies", "clips", "footage", "recording", "recordings", "film", "films"]
    static let photoWords: Set<String> = ["foto", "fotografia", "fotografie", "immagine", "immagini", "scatto", "scatti", "fotine",
                                          "photo", "photos", "picture", "pictures", "pic", "pics", "image", "images", "shot", "shots", "photograph", "photographs"]
    static let favoriteWords: Set<String> = ["preferita", "preferite", "preferito", "preferiti", "cuore", "stella", "stellina",
                                             "favorite", "favorites", "favourite", "favourites", "starred", "loved", "hearted"]
    static let sourceWords: [String: Source] = ["whatsapp": .whatsapp, "wa": .whatsapp, "whats": .whatsapp, "telegram": .telegram, "signal": .messaging, "messenger": .messaging, "messaggi": .messaging, "screenshot": .screenshot, "screen": .screenshot, "schermata": .screenshot, "schermate": .screenshot, "catture": .screenshot, "registrazioni schermo": .screenRecording, "registrazione schermo": .screenRecording, "download": .download, "scaricate": .download, "scaricati": .download, "scaricata": .download, "scaricato": .download, "fotocamera": .camera, "camera": .camera, "scattate": .camera, "scattati": .camera, "instagram": .social, "facebook": .social, "tiktok": .social, "social": .social, "modificate": .edited, "modificati": .edited,
        "screenshots": .screenshot, "screen recording": .screenRecording, "screen recordings": .screenRecording, "downloads": .download, "downloaded": .download,
        "edited": .edited, "messages": .messaging, "imessage": .messaging]
    /** Verbi di comandi (quelli eseguibili li gestisce CommandParser prima di arrivare qui). */
    static let commands: [String: String] = ["crea": "crea", "componi": "crea", "sposta": "sposta", "metti": "sposta", "aggiungi": "aggiungi", "elimina": "elimina", "cancella": "elimina", "nascondi": "nascondi", "converti": "converti", "ridimensiona": "ridimensiona", "ritaglia": "ritaglia", "esporta": "esporta", "rinomina": "rinomina", "condividi": "condividi", "proponi": "proponi", "ogni": "automazione",
        "create": "create", "make": "create", "move": "move", "put": "move", "add": "add", "delete": "delete", "remove": "delete", "hide": "hide",
        "convert": "convert", "resize": "resize", "crop": "crop", "export": "export", "rename": "rename", "share": "share", "every": "automation"]
    static let commandObjects: Set<String> = ["carosello", "caroselli", "storia", "storie", "reel", "collage", "presentazione", "album", "cartella", "cartelle", "privata", "privato", "cestino", "jpg", "jpeg", "heic", "png", "formato", "instagram", "post", "didascalia", "hashtag", "nuovo", "nuova", "nuovi", "nuove", "settimana", "folder", "folders", "trash", "bin", "new", "private", "caption", "story", "stories", "slideshow", "format"]
    public static let stopwords: Set<String> = ["il", "lo", "la", "i", "gli", "le", "l", "un", "uno", "una", "un'", "di", "del", "dello", "della", "dei", "degli", "delle", "dell", "d", "a", "al", "allo", "alla", "ai", "agli", "alle", "all", "da", "dal", "dallo", "dalla", "dai", "dagli", "dalle", "dall", "in", "nel", "nello", "nella", "nei", "negli", "nelle", "nell", "su", "sul", "sullo", "sulla", "sui", "sugli", "sulle", "sull", "con", "col", "per", "tra", "fra", "e", "ed", "o", "oppure", "anche", "che", "chi", "dove", "quando", "mio", "mia", "miei", "mie", "tuo", "tua", "suo", "sua", "nostro", "nostra", "tutto", "tutta", "tutti", "tutte", "qualche", "alcune", "alcuni", "ogni", "mostra", "mostrami", "fammi", "vedere", "vedi", "cerca", "cercami", "trova", "trovami", "voglio", "vorrei", "ho", "hai", "ha", "abbiamo", "sono", "era", "erano", "c", "ci", "ce", "fatto", "fatta", "fatte", "fatti", "migliori", "migliore", "belle", "bella", "belli", "bello", "piu", "meno", "solo", "soltanto", "questo", "questa", "questi", "queste", "quel", "quella", "quelle", "quelli", "quest", "me", "mi", "noi", "periodo", "durante", "dentro", "fuori", "presso", "vicino", "sotto", "sopra", "senza", "dietro", "sfondo", "davanti", "spalle", "insieme", "assieme",
        "the", "an", "of", "from", "on", "at", "with", "and", "or", "my", "our", "your", "his", "her", "their", "some", "any", "every",
        "show", "find", "search", "look", "get", "give", "see", "want", "where", "when", "which", "that", "this", "these", "those", "is", "are",
        "was", "were", "it", "its", "we", "us", "you", "they", "them", "by", "near", "to", "for", "during", "inside", "outside", "behind",
        "background", "front", "together", "best", "nice", "beautiful", "only", "just", "more", "less", "about", "around", "like", "into",
        "taken", "made", "have", "has", "had", "been", "be", "please", "can", "could", "would", "there", "here", "under", "over", "without",
        "while", "out", "up", "down", "back", "also", "too", "very", "one", "ones", "lots", "lot", "many", "may", "let"]
}
