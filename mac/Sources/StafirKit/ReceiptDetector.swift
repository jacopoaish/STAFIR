import Foundation

/** Riconosce uno scontrino (o ricevuta/fattura) dal testo letto: parole tipiche insieme a più prezzi. */
public enum ReceiptDetector {
    private static let words: [NSRegularExpression] = [
        "totale", "subtotale", "iva", "piva", "scontrino", "documento commerciale", "contanti", "resto",
        "pagamento", "bancomat", "pagobancomat", "carta di credito", "importo", "euro", "eur", "cassa",
        "cassiere", "reparto", "sconto", "ricevuta", "fattura", "corrispettivo", "imponibile", "coperto",
        "total", "subtotal", "tax", "vat", "cash", "change", "receipt", "invoice", "amount", "tip",
    ].map { w in
        let body = w.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "\\s+")
        return try! NSRegularExpression(pattern: "(?<![a-z])" + body + "(?![a-z])")
    }
    private static let price = try! NSRegularExpression(pattern: "(?<![\\d.,])\\d{1,5}[.,]\\d{2}(?![\\d])")
    private static let currency = try! NSRegularExpression(pattern: "€|\\beur\\b|\\$|£")

    /** 0 = per niente, 0.9 = quasi certo. */
    public static func score(_ text: String) -> Float {
        let t = text.lowercased().replacingOccurrences(of: "p.iva", with: "piva").replacingOccurrences(of: "p. iva", with: "piva")
        let r = NSRange(t.startIndex..., in: t)
        let kw = words.filter { $0.firstMatch(in: t, range: r) != nil }.count
        let prices = price.numberOfMatches(in: t, range: r)
        let money = currency.firstMatch(in: t, range: r) != nil
        if kw >= 2 && prices >= 2 { return 0.9 }
        if kw >= 1 && prices >= 3 { return 0.75 }
        if money && prices >= 5 { return 0.6 }
        return 0
    }

    public static func isReceipt(_ text: String) -> Bool { score(text) >= 0.6 }
}
