import Foundation

/** Un giorno del calendario (come LocalDate), con il fuso orario per convertirlo in millisecondi. */
public struct Day: Equatable, Sendable {
    public var year: Int, month: Int, day: Int
    public init(_ y: Int, _ m: Int, _ d: Int) { year = y; month = m; day = d }

    static func cal(_ tz: TimeZone) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = tz; c.firstWeekday = 2; return c }

    public static func today(_ tz: TimeZone) -> Day {
        let c = cal(tz).dateComponents([.year, .month, .day], from: Date())
        return Day(c.year!, c.month!, c.day!)
    }

    func date(_ tz: TimeZone) -> Date { Day.cal(tz).date(from: DateComponents(year: year, month: month, day: day))! }
    public func startMs(_ tz: TimeZone) -> Int64 { Int64((date(tz).timeIntervalSince1970 * 1000).rounded()) }

    func adding(_ comp: Calendar.Component, _ n: Int, _ tz: TimeZone) -> Day {
        let d = Day.cal(tz).date(byAdding: comp, value: n, to: date(tz))!
        let c = Day.cal(tz).dateComponents([.year, .month, .day], from: d)
        return Day(c.year!, c.month!, c.day!)
    }

    /** Lunedì della settimana di questo giorno. */
    func monday(_ tz: TimeZone) -> Day {
        let wd = Day.cal(tz).component(.weekday, from: date(tz)) // 1 = domenica
        let back = (wd + 5) % 7
        return adding(.day, -back, tz)
    }
}

/** Riconosce espressioni di data in italiano a partire dalla parola [start]. */
enum DateExpressions {
    static let months = ["gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno",
                         "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre"]
    static let seasons: Set<String> = ["estate", "inverno", "primavera", "autunno"]

    private static func month(_ t: String) -> Int? { months.firstIndex(of: t).map { $0 + 1 } }
    private static func year(_ t: String?) -> Int? {
        guard let t, t.count == 4, let y = Int(t), (1900...2100).contains(y) else { return nil }
        return y
    }

    /** L'intervallo trovato e quante parole ha consumato, oppure nil. */
    static func match(_ tokens: [String], _ start: Int, today: Day, tz: TimeZone) -> (DateRange, Int)? {
        func at(_ k: Int) -> String? { start + k < tokens.count ? tokens[start + k] : nil }
        func range(_ from: Day, _ to: Day, _ label: String) -> DateRange { DateRange(from.startMs(tz), to.startMs(tz), label) }
        func season(_ name: String, _ y: Int) -> DateRange? {
            switch name {
            case "primavera": return range(Day(y, 3, 21), Day(y, 6, 21), "primavera \(y)")
            case "estate": return range(Day(y, 6, 1), Day(y, 9, 21), "estate \(y)")
            case "autunno": return range(Day(y, 9, 21), Day(y, 12, 21), "autunno \(y)")
            case "inverno": return range(Day(y - 1, 12, 1), Day(y, 3, 21), "inverno \(y)")
            default: return nil
            }
        }
        guard let t0 = at(0) else { return nil }
        let t1 = at(1), t2 = at(2)
        let tomorrow = today.adding(.day, 1, tz)

        switch t0 {
        case "oggi", "stamattina", "stasera", "stanotte": return (range(today, tomorrow, "oggi"), 1)
        case "ieri": return (range(today.adding(.day, -1, tz), today, "ieri"), 1)
        default: break
        }
        if t0 == "questa" && t1 == "settimana" { return (range(today.monday(tz), tomorrow, "questa settimana"), 2) }
        if t0 == "questo" && t1 == "mese" { return (range(Day(today.year, today.month, 1), tomorrow, "questo mese"), 2) }
        if (t0 == "quest" || t0 == "questo") && t1 == "anno" { return (range(Day(today.year, 1, 1), tomorrow, "quest'anno"), 2) }
        if t0 == "quest" && t1 == "estate" { return season("estate", today.year).map { ($0, 2) } }

        let pair: Set<String?> = [t0, t1]
        if pair.contains("scorsa") && pair.contains("settimana") {
            let m = today.monday(tz)
            return (range(m.adding(.day, -7, tz), m, "settimana scorsa"), 2)
        }
        if pair.contains("scorso") && pair.contains("mese") {
            let first = Day(today.year, today.month, 1)
            return (range(first.adding(.month, -1, tz), first, "mese scorso"), 2)
        }
        if pair.contains("scorso") && pair.contains("anno") {
            return (range(Day(today.year - 1, 1, 1), Day(today.year, 1, 1), "anno scorso"), 2)
        }
        if t0 == "scorsa", let s = t1, seasons.contains(s) { return season(s, today.year - 1).map { ($0, 2) } }

        if ["ultimi", "ultime", "ultimo", "ultima", "negli"].contains(t0) {
            var k = 1
            if t0 == "negli" { if t1 != "ultimi" { return nil }; k = 2 }
            let n = at(k).flatMap { Int($0) }
            let unit = n != nil ? at(k + 1) : at(k)
            let count = n ?? 1
            let used = k + (n != nil ? 2 : 1)
            let from: Day
            switch unit {
            case "giorni", "giorno": from = today.adding(.day, -(count - 1), tz)
            case "settimane", "settimana": from = today.adding(.day, -7 * count, tz)
            case "mesi", "mese": from = today.adding(.month, -count, tz)
            case "anni", "anno": from = today.adding(.year, -count, tz)
            default: return nil
            }
            return (range(from, tomorrow, "ultimi \(count) \(unit!)"), used)
        }

        if (t0 == "dal" || t0 == "da"), let y1 = year(t1), (t2 == "al" || t2 == "a"), let y2 = year(at(3)) {
            return (range(Day(min(y1, y2), 1, 1), Day(max(y1, y2) + 1, 1, 1), "\(y1)–\(y2)"), 4)
        }

        if seasons.contains(t0) {
            if let y = year(t1) { return season(t0, y).map { ($0, 2) } }
            if let candidate = season(t0, today.year) {
                return (candidate.fromMs <= today.startMs(tz) ? candidate : season(t0, today.year - 1)!, 1)
            }
        }

        if let m = month(t0) {
            if let y = year(t1) {
                let from = Day(y, m, 1)
                return (range(from, from.adding(.month, 1, tz), "\(months[m - 1]) \(y)"), 2)
            }
            let yy = m <= today.month ? today.year : today.year - 1
            let from = Day(yy, m, 1)
            return (range(from, from.adding(.month, 1, tz), "\(months[m - 1]) \(yy)"), 1)
        }

        if let y = year(t0) { return (range(Day(y, 1, 1), Day(y + 1, 1, 1), "\(y)"), 1) }
        return nil
    }
}
