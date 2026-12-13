import Foundation

/** Le azioni che Stafir sa eseguire da una frase. */
public enum Action: String, Sendable, CaseIterable {
    case createAlbum, addToAlbum, moveToFolder, trash, share, favorite, unfavorite

    public var italian: String {
        switch self {
        case .createAlbum: return "Crea l'album"
        case .addToAlbum: return "Aggiungi all'album"
        case .moveToFolder: return "Sposta nella cartella"
        case .trash: return "Sposta nel cestino"
        case .share: return "Condividi"
        case .favorite: return "Aggiungi ai preferiti"
        case .unfavorite: return "Togli dai preferiti"
        }
    }
}

/** Un comando eseguibile: cosa fare, su quale album/cartella, e la parte di frase che descrive i file. */
public struct ActionCommand: Equatable, Sendable {
    public var action: Action
    public var target: String?
    public var query: String
    public init(_ action: Action, _ target: String?, _ query: String) { self.action = action; self.target = target; self.query = query }
    public var title: String { target.map { "\(L(action.italian)) «\($0)»" } ?? L(action.italian) }
}

/** Riconosce i comandi nelle frasi: «crea un album Canada con le foto in Canada», «elimina gli screenshot del 2021»… */
public enum CommandParser {
    // Italiano e inglese
    static let create: Set<String> = ["crea", "creami", "fai", "fammi", "componi", "nuovo", "prepara",
                                      "create", "make", "new", "build", "start"]
    static let put: Set<String> = ["aggiungi", "metti", "inserisci", "sposta", "spostami", "salva",
                                   "add", "put", "move", "insert", "save", "place"]
    static let trashVerbs: Set<String> = ["elimina", "cancella", "cestina", "butta", "rimuovi",
                                          "delete", "trash", "erase", "bin", "remove"]
    static let shareVerbs: Set<String> = ["condividi", "manda", "invia", "inviami", "mandami", "share", "send"]
    static let removeVerbs: Set<String> = ["togli", "leva", "rimuovi", "remove", "take"]
    static let favoriteVerbs: Set<String> = ["favorite", "favourite", "star", "heart"]
    static let unfavoriteVerbs: Set<String> = ["unfavorite", "unfavourite", "unstar"]
    static let polite: Set<String> = ["per", "favore", "puoi", "potresti", "mi", "ora", "adesso", "dai",
                                      "please", "can", "could", "would", "you", "now", "just", "pls"]
    static let nameEnd: Set<String> = ["con", "che", "usando", "contenente", "dove", "per", "e", "mettendo", "mettendoci", "dentro",
                                       "with", "containing", "using", "of", "from", "that", "where", "and", "for", "including"]
    static let nameIntro: Set<String> = ["chiamato", "chiamata", "nominato", "nominata", "intitolato", "intitolata", "di", "nome", "dal", "col", "il",
                                         "called", "named", "titled", "the"]
    static let leadFiller: Set<String> = ["un", "uno", "una", "l", "il", "lo", "la", "nuovo", "nuova", "con", "che", "contenente", "usando", "dentro", "mettendo", "mettendoci", "e", "tutte", "tutti",
                                          "a", "an", "the", "new", "with", "containing", "using", "and", "all", "of", "my", "out"]
    static let trailFiller: Set<String> = ["nell", "nella", "nel", "nello", "nei", "nelle", "in", "all", "alla", "al", "allo", "ai", "alle", "a", "dentro", "l", "un", "una", "e",
                                           "into", "to", "the", "an", "and", "my", "as", "from", "out", "of"]

    static let wordRe = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+|«[^»]*»|\"[^\"]*\"|“[^”]*”")
    static let favoritesRe = try! NSRegularExpression(pattern: "\\b(?:(?:a|ai|nei|tra|fra|dai|dei|nelle|alle|dalle|in|to|from|into|as|among)\\s+(?:i\\s+|le\\s+|my\\s+|the\\s+|a\\s+)?)?(?:preferiti|preferite|preferito|preferita|favorites|favourites|favorite|favourite)\\b", options: .caseInsensitive)
    static let trashRe = try! NSRegularExpression(pattern: "\\b(?:nel|nella|in|al|to|into)\\s+(?:the\\s+)?(?:cestino|trash|bin|recycle bin)\\b", options: .caseInsensitive)
    static let spaces = try! NSRegularExpression(pattern: "\\s+")
    static let firstWord = try! NSRegularExpression(pattern: "^([\\p{L}]+)'?\\s*")
    static let lastWord = try! NSRegularExpression(pattern: "\\s*\\b([\\p{L}]+)'?$")

    struct Word { let text: String; let lower: String; let range: NSRange }

    public static func parse(_ text: String) -> ActionCommand? {
        let ns = text as NSString
        let words = wordRe.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            let s = ns.substring(with: $0.range); return Word(text: s, lower: s.lowercased(), range: $0.range)
        }
        if words.isEmpty { return nil }
        var v = 0
        while v < words.count && v < 3 && polite.contains(words[v].lower) { v += 1 }
        if v >= words.count { return nil }
        let verb = words[v].lower
        let afterVerb = v + 1
        let albumAt = words.firstIndex { $0.lower == "album" }
        let folderAt = words.firstIndex { $0.lower == "cartella" || $0.lower == "folder" }
        let hasFavorites = favoritesRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil

        if create.contains(verb), let a = albumAt {
            let (name, end) = nameAfter(words, a)
            return ActionCommand(.createAlbum, name, remove(ns, words, [0..<afterVerb, a..<end]))
        }
        if put.contains(verb), let a = albumAt {
            let (name, end) = nameAfter(words, a)
            return ActionCommand(.addToAlbum, name, remove(ns, words, [0..<afterVerb, a..<end]))
        }
        if put.contains(verb), let f = folderAt {
            let (name, end) = nameAfter(words, f)
            return ActionCommand(.moveToFolder, name, remove(ns, words, [0..<afterVerb, f..<end]))
        }
        if unfavoriteVerbs.contains(verb) { return ActionCommand(.unfavorite, nil, replacing(favoritesRe, in: remove(ns, words, [0..<afterVerb]))) }
        if favoriteVerbs.contains(verb) && !hasFavorites { return ActionCommand(.favorite, nil, remove(ns, words, [0..<afterVerb])) }
        if removeVerbs.contains(verb) && hasFavorites {
            return ActionCommand(.unfavorite, nil, replacing(favoritesRe, in: remove(ns, words, [0..<afterVerb])))
        }
        if (put.contains(verb) || favoriteVerbs.contains(verb)) && hasFavorites {
            return ActionCommand(.favorite, nil, replacing(favoritesRe, in: remove(ns, words, [0..<afterVerb])))
        }
        if trashVerbs.contains(verb) || (put.contains(verb) && words.contains { ["cestino", "trash", "bin"].contains($0.lower) }) {
            return ActionCommand(.trash, nil, replacing(trashRe, in: remove(ns, words, [0..<afterVerb])))
        }
        if shareVerbs.contains(verb) { return ActionCommand(.share, nil, remove(ns, words, [0..<afterVerb])) }
        return nil
    }

    static func isQuoted(_ s: String) -> Bool { s.count >= 2 && ["«", "\"", "“"].contains(s.first!) }

    static func nameAfter(_ words: [Word], _ at: Int) -> (String?, Int) {
        var i = at + 1
        while i < words.count && nameIntro.contains(words[i].lower) && !isQuoted(words[i].text) { i += 1 }
        if i < words.count && isQuoted(words[i].text) {
            let name = String(words[i].text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            return (name.isEmpty ? nil : name, i + 1)
        }
        let start = i
        while i < words.count && !nameEnd.contains(words[i].lower) { i += 1 }
        if i == start { return (nil, start) }
        let name = words[start..<i].map(\.text).joined(separator: " ")
        return (name.prefix(1).uppercased() + name.dropFirst(), i)
    }

    static func remove(_ text: NSString, _ words: [Word], _ ranges: [Range<Int>]) -> String {
        let cuts = ranges.filter { !$0.isEmpty }.map { r -> NSRange in
            let s = words[r.lowerBound].range.location
            let e = NSMaxRange(words[r.upperBound - 1].range)
            return NSRange(location: s, length: e - s)
        }.sorted { $0.location < $1.location }
        var out = ""
        var from = 0
        for c in cuts {
            if c.location > from { out += text.substring(with: NSRange(location: from, length: c.location - from)) }
            out += " "
            from = max(from, NSMaxRange(c))
        }
        if from < text.length { out += text.substring(from: from) }
        return trimFiller(out)
    }

    static func replacing(_ re: NSRegularExpression, in s: String) -> String {
        trimFiller(re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " "))
    }

    static func trimFiller(_ s: String) -> String {
        var t = spaces.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " ")
            .trimmingCharacters(in: .whitespaces)
        while true {
            let ns = t as NSString
            guard let m = firstWord.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) else { break }
            let w = ns.substring(with: m.range(at: 1)).lowercased()
            if !leadFiller.contains(w) || m.range.length >= ns.length { break }
            t = ns.substring(from: m.range.length)
        }
        while true {
            let ns = t as NSString
            guard let m = lastWord.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) else { break }
            let w = ns.substring(with: m.range(at: 1)).lowercased()
            if !trailFiller.contains(w) { break }
            t = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}
