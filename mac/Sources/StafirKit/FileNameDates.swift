import Foundation

/**
 * Ricava la data di scatto dal nome del file quando i metadati mancano.
 * Esempi: IMG_20240502_173000.jpg, IMG-20240110-WA0003.jpg, Screenshot_2024-05-02-17-30-00.jpg,
 * «Screenshot 2024-05-02 alle 17.30.00.png» (Mac).
 */
public enum FileNameDates {
    private static let dateTimeCompact = try! NSRegularExpression(pattern: "(?:^|\\D)(\\d{4})(\\d{2})(\\d{2})[_\\-. ]?(\\d{2})(\\d{2})(\\d{2})\\d{0,3}(?:\\D|$)")
    private static let dateTimeDashed = try! NSRegularExpression(pattern: "(?:^|\\D)(\\d{4})-(\\d{2})-(\\d{2})(?:[_\\- ]| alle | at )(\\d{2})[\\-.:](\\d{2})[\\-.:](\\d{2})(?:\\D|$)")
    private static let dateCompact = try! NSRegularExpression(pattern: "(?:^|\\D)(\\d{4})(\\d{2})(\\d{2})(?:\\D|$)")
    private static let dateDashed = try! NSRegularExpression(pattern: "(?:^|\\D)(\\d{4})-(\\d{2})-(\\d{2})(?:\\D|$)")

    public static func parse(_ name: String?, timeZone: TimeZone = .current) -> Int64? {
        guard let name, !name.isEmpty else { return nil }
        let r = NSRange(name.startIndex..., in: name)
        func groups(_ m: NSTextCheckingResult) -> [Int] {
            (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: name).flatMap { Int(name[$0]) } }
        }
        for re in [dateTimeCompact, dateTimeDashed] {
            if let m = re.firstMatch(in: name, range: r) {
                let g = groups(m)
                if g.count == 6, let ms = toMillis(g[0], g[1], g[2], g[3], g[4], g[5], timeZone) { return ms }
            }
        }
        for re in [dateCompact, dateDashed] {
            if let m = re.firstMatch(in: name, range: r) {
                let g = groups(m)
                // solo la data: mezzogiorno, così il giorno resta giusto anche in fusi vicini
                if g.count == 3, let ms = toMillis(g[0], g[1], g[2], 12, 0, 0, timeZone) { return ms }
            }
        }
        return nil
    }

    static func toMillis(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int, _ tz: TimeZone) -> Int64? {
        guard (1990...2100).contains(y), (1...12).contains(mo), (1...31).contains(d), h <= 23, mi <= 59, s <= 59 else { return nil }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let c = DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s)
        guard c.isValidDate(in: cal), let date = cal.date(from: c) else { return nil }
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}
