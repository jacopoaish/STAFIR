import Foundation

/** Lingua dell'interfaccia: italiano se il sistema è in italiano, altrimenti inglese (si può forzare nelle Impostazioni). */
public enum Lang: String, Sendable, CaseIterable {
    case it, en

    nonisolated(unsafe) public static var current: Lang = detect()

    /** Scelta salvata: "auto", "it" o "en". */
    public static func detect(defaults: UserDefaults = .standard, preferred: [String] = Locale.preferredLanguages) -> Lang {
        switch defaults.string(forKey: "language") {
        case "it": return .it
        case "en": return .en
        default: return (preferred.first ?? "it").lowercased().hasPrefix("it") ? .it : .en
        }
    }

    public var locale: Locale { Locale(identifier: self == .it ? "it_IT" : "en_US") }
}

/** Traduce una scritta dell'interfaccia (la chiave è il testo italiano). */
public func L(_ s: String) -> String {
    Lang.current == .it ? s : (Strings.en[s] ?? s)
}

/** Traduce e riempie i segnaposto %@ (sempre stringhe). */
public func L(_ s: String, _ args: String...) -> String {
    var out = L(s)
    for a in args {
        guard let r = out.range(of: "%@") else { break }
        out.replaceSubrange(r, with: a)
    }
    return out
}
