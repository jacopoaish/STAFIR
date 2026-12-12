import Foundation

public enum TextNormalizer {
    /** minuscolo, senza accenti, solo lettere/numeri/apostrofi/spazi. */
    public static func normalize(_ text: String) -> String {
        let folded = text.lowercased().folding(options: [.diacriticInsensitive], locale: Locale(identifier: "it_IT"))
        var out = ""
        out.reserveCapacity(folded.count)
        var lastSpace = true
        for ch in folded.unicodeScalars {
            let ok = (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "'"
            if ok { out.unicodeScalars.append(ch); lastSpace = false }
            else if !lastSpace { out.append(" "); lastSpace = true }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /** Divide in parole, separando anche gli articoli apostrofati ("all'alba" -> "all", "alba"). */
    public static func tokens(_ text: String) -> [String] {
        normalize(text).replacingOccurrences(of: "'", with: " ").split(separator: " ").map(String.init)
    }
}
