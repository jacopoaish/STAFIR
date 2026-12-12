import Foundation

/** Filtro sul tipo di elemento. */
public enum MediaTypeFilter: String, Sendable { case any, photos, videos }

/** Da dove arriva un file (ricavato dal percorso e dal nome). */
public enum Source: String, CaseIterable, Sendable {
    case camera = "CAMERA", whatsapp = "WHATSAPP", telegram = "TELEGRAM", messaging = "MESSAGING",
         screenshot = "SCREENSHOT", screenRecording = "SCREEN_RECORDING", download = "DOWNLOAD",
         social = "SOCIAL", edited = "EDITED", other = "OTHER"

    public var italian: String {
        switch self {
        case .camera: return "Fotocamera"
        case .whatsapp: return "WhatsApp"
        case .telegram: return "Telegram"
        case .messaging: return "Altre app di messaggi"
        case .screenshot: return "Screenshot"
        case .screenRecording: return "Registrazioni schermo"
        case .download: return "Download"
        case .social: return "Social"
        case .edited: return "Modificate"
        case .other: return "Altro"
        }
    }

    /** Nome nella lingua dell'interfaccia. */
    public var localized: String { L(italian) }
}

/** Intervallo di date in millisecondi epoch: [fromMs, toMs). */
public struct DateRange: Equatable, Hashable, Sendable {
    public var fromMs: Int64
    public var toMs: Int64
    public var label: String
    public init(_ fromMs: Int64, _ toMs: Int64, _ label: String) { self.fromMs = fromMs; self.toMs = toMs; self.label = label }
}

public enum PlaceLevel: Int, Sendable { case city = 0, region = 1, country = 2 }

public struct PlaceFilter: Equatable, Hashable, Sendable {
    public var level: PlaceLevel
    public var value: String
    public init(_ level: PlaceLevel, _ value: String) { self.level = level; self.value = value }
}

/** Una persona con un nome (i suoi volti sono riconosciuti in foto e video). */
public struct PersonFilter: Equatable, Hashable, Sendable {
    public var id: Int64
    public var name: String
    public init(_ id: Int64, _ name: String) { self.id = id; self.name = name }
}

/** Ricerca strutturata: il risultato della comprensione di una frase e/o dei filtri toccati. */
public struct SearchQuery: Equatable, Hashable, Sendable {
    public var mediaType: MediaTypeFilter = .any
    public var dateRange: DateRange? = nil
    public var sources: Set<Source> = []
    public var places: [PlaceFilter] = []
    /** Tutte le persone indicate devono comparire. */
    public var people: [PersonFilter] = []
    public var concepts: [Concept] = []
    public var favoritesOnly = false
    public var freeText: [String] = []
    /** Verbo di un comando non ancora eseguibile (es. «crea un carosello»). */
    public var commandVerb: String? = nil
    public var albumId: Int64? = nil

    public init(mediaType: MediaTypeFilter = .any, dateRange: DateRange? = nil, sources: Set<Source> = [], places: [PlaceFilter] = [],
                people: [PersonFilter] = [], concepts: [Concept] = [], favoritesOnly: Bool = false, freeText: [String] = [],
                commandVerb: String? = nil, albumId: Int64? = nil) {
        self.mediaType = mediaType; self.dateRange = dateRange; self.sources = sources; self.places = places
        self.people = people; self.concepts = concepts; self.favoritesOnly = favoritesOnly; self.freeText = freeText
        self.commandVerb = commandVerb; self.albumId = albumId
    }

    public var isEmpty: Bool {
        mediaType == .any && dateRange == nil && sources.isEmpty && places.isEmpty && people.isEmpty &&
            concepts.isEmpty && !favoritesOnly && freeText.isEmpty && albumId == nil
    }

    /** Unisce due ricerche (es. testo scritto + filtri toccati). */
    public func merged(with o: SearchQuery) -> SearchQuery {
        func uniq<T: Hashable>(_ a: [T]) -> [T] { var seen = Set<T>(); return a.filter { seen.insert($0).inserted } }
        var people = self.people
        for p in o.people where !people.contains(where: { $0.id == p.id }) { people.append(p) }
        var concepts = self.concepts
        for c in o.concepts where !concepts.contains(where: { $0.id == c.id }) { concepts.append(c) }
        return SearchQuery(
            mediaType: o.mediaType != .any ? o.mediaType : mediaType,
            dateRange: o.dateRange ?? dateRange,
            sources: sources.union(o.sources),
            places: uniq(places + o.places),
            people: people, concepts: concepts,
            favoritesOnly: favoritesOnly || o.favoritesOnly,
            freeText: uniq(freeText + o.freeText),
            commandVerb: commandVerb ?? o.commandVerb,
            albumId: o.albumId ?? albumId)
    }

    /** Spiegazione leggibile di cosa è stato capito («Ho capito: …»). */
    public func explain() -> [String] {
        var out: [String] = []
        if let v = commandVerb { out.append("⚙️ " + L("Comando: %@", v)) }
        switch mediaType { case .photos: out.append(L("Solo foto")); case .videos: out.append(L("Solo video")); case .any: break }
        people.forEach { out.append("👤 \($0.name)") }
        concepts.forEach { out.append("\($0.emoji) \($0.name)".trimmingCharacters(in: .whitespaces)) }
        places.forEach { out.append("📍 " + ItalianNames.display($0.value)) }
        if let d = dateRange { out.append("📅 \(d.label)") }
        Source.allCases.filter { sources.contains($0) }.forEach { out.append(L("Da %@", $0.localized)) }
        if favoritesOnly { out.append("★ " + L("Preferiti")) }
        freeText.forEach { out.append("\"\($0)\"") }
        return out
    }
}
