import Foundation

public struct Place: Equatable, Sendable {
    public var city: String?
    public var region: String?
    public var country: String?
    public var countryCode: String?
    public init(city: String?, region: String?, country: String?, countryCode: String?) {
        self.city = city; self.region = region; self.country = country; self.countryCode = countryCode
    }
}

/** Nomi italiani per luoghi che GeoNames riporta in inglese. */
public enum ItalianNames {
    static let regions: [String: String] = [
        "Lombardy": "Lombardia",
        "Piedmont": "Piemonte",
        "Apulia": "Puglia",
        "Sardinia": "Sardegna",
        "Sicily": "Sicilia",
        "Tuscany": "Toscana",
        "Aosta Valley": "Valle d'Aosta",
        "Trentino-Alto Adige": "Trentino-Alto Adige",
        "Friuli Venezia Giulia": "Friuli-Venezia Giulia",
        "Emilia-Romagna": "Emilia-Romagna",
        "Latium": "Lazio",
        "The Marches": "Marche",
        "Bavaria": "Baviera",
        "Catalonia": "Catalogna",
        "Andalusia": "Andalusia",
        "Brittany": "Bretagna",
        "Normandy": "Normandia",
        "Provence-Alpes-Côte d'Azur": "Provenza-Alpi-Costa Azzurra",
        "Corsica": "Corsica",
        "Canary Islands": "Canarie",
        "Balearic Islands": "Baleari",
        "Crete": "Creta",
        "England": "Inghilterra",
        "Scotland": "Scozia",
        "Wales": "Galles",
        "Ile-de-France": "Île-de-France",
        "Île-de-France": "Île-de-France",
    ]
    static let cities: [String: String] = [
        "Rome": "Roma",
        "Milan": "Milano",
        "Naples": "Napoli",
        "Turin": "Torino",
        "Florence": "Firenze",
        "Venice": "Venezia",
        "Genoa": "Genova",
        "Padua": "Padova",
        "Syracuse": "Siracusa",
        "Mantua": "Mantova",
        "Leghorn": "Livorno",
        "London": "Londra",
        "Paris": "Parigi",
        "Munich": "Monaco di Baviera",
        "Lisbon": "Lisbona",
        "Athens": "Atene",
        "Barcelona": "Barcellona",
        "Seville": "Siviglia",
        "Brussels": "Bruxelles",
        "Geneva": "Ginevra",
        "Zurich": "Zurigo",
        "Moscow": "Mosca",
        "New York City": "New York",
        "Berlin": "Berlino",
        "Prague": "Praga",
        "Warsaw": "Varsavia",
        "Copenhagen": "Copenaghen",
        "Stockholm": "Stoccolma",
        "Edinburgh": "Edimburgo",
        "Marseille": "Marsiglia",
        "Nice": "Nizza",
        "Cologne": "Colonia",
        "Hamburg": "Amburgo",
        "Beijing": "Pechino",
        "Cairo": "Il Cairo",
        "Vienna": "Vienna",
        "Lyon": "Lione",
        "Bern": "Berna",
        "Lucerne": "Lucerna",
        "Dubrovnik": "Ragusa (Dubrovnik)",
        "Split": "Spalato",
        "Ljubljana": "Lubiana",
        "Nuremberg": "Norimberga",
        "The Hague": "L'Aia",
        "Bucharest": "Bucarest",
        "Belgrade": "Belgrado",
        "Istanbul": "Istanbul",
        "Saint Petersburg": "San Pietroburgo",
    ]
    public static func region(_ n: String) -> String { regions[n] ?? n }
    public static func city(_ n: String) -> String { cities[n] ?? n }
    /** Alias per la ricerca: anche il nome inglese porta al luogo italiano. */
    public static var searchAliases: [String: String] { cities.merging(regions) { a, _ in a } }

    static let countryNames: [String: String] = [
        "IT": "Italia", "FR": "Francia", "ES": "Spagna", "DE": "Germania", "GB": "Regno Unito", "US": "Stati Uniti",
        "CH": "Svizzera", "AT": "Austria", "PT": "Portogallo", "GR": "Grecia", "NL": "Paesi Bassi", "BE": "Belgio",
        "HR": "Croazia", "SI": "Slovenia", "SM": "San Marino", "VA": "Città del Vaticano", "MT": "Malta",
        "IE": "Irlanda", "CZ": "Cechia", "PL": "Polonia", "HU": "Ungheria", "DK": "Danimarca", "SE": "Svezia",
        "NO": "Norvegia", "FI": "Finlandia", "TR": "Turchia", "EG": "Egitto", "MA": "Marocco", "TN": "Tunisia",
        "JP": "Giappone", "CN": "Cina", "BR": "Brasile", "AR": "Argentina", "MX": "Messico", "CA": "Canada",
        "AU": "Australia", "RU": "Russia", "AL": "Albania", "MC": "Monaco", "LU": "Lussemburgo", "RO": "Romania",
        "BG": "Bulgaria", "RS": "Serbia", "ME": "Montenegro", "BA": "Bosnia ed Erzegovina", "TH": "Thailandia",
        "AE": "Emirati Arabi Uniti", "IN": "India", "IS": "Islanda", "CY": "Cipro", "IL": "Israele",
    ]
    private static let toEnglish: [String: String] = {
        var m: [String: String] = [:]
        for (en, it) in cities where en != it { m[it] = en }
        for (en, it) in regions where en != it { if m[it] == nil { m[it] = en } }
        for (code, it) in countryNames { m[it] = Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? it }
        m["Città del Vaticano"] = "Vatican City"
        return m
    }()

    /** Nome inglese di un luogo salvato in italiano (per cercare «Rome», «Sicily», «Italy»…). */
    public static func english(_ italianName: String) -> String? { toEnglish[italianName] }

    /** Nome del luogo nella lingua dell'interfaccia (nel catalogo i luoghi sono salvati in italiano). */
    public static func display(_ italianName: String) -> String {
        Lang.current == .it ? italianName : (toEnglish[italianName] ?? italianName)
    }

    /** Nome italiano del paese (dal sistema, con un elenco di riserva). */
    public static func country(_ code: String) -> String? {
        if let n = countryNames[code] { return n }
        let n = Locale(identifier: "it_IT").localizedString(forRegionCode: code)
        return (n?.isEmpty == false && n != code) ? n : nil
    }
}

/** Trova città, regione e paese dalle coordinate GPS senza internet (elenco GeoNames delle città). */
public final class OfflineGeocoder: @unchecked Sendable {
    private var lat: [Float] = [], lon: [Float] = [], name: [String] = [], cc: [String] = [], admin: [String] = []
    private var grid: [Int: [Int32]] = [:]

    public var count: Int { name.count }

    /** Carica il file cities.tsv (nome, lat, lon, codice paese, regione). */
    public init(tsv: String) {
        lat.reserveCapacity(40000)
        for line in tsv.split(separator: "\n", omittingEmptySubsequences: true) {
            let p = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard p.count >= 5, let a = Float(p[1]), let o = Float(p[2]) else { continue }
            let i = Int32(name.count)
            name.append(String(p[0])); lat.append(a); lon.append(o); cc.append(String(p[3])); admin.append(String(p[4]))
            grid[Self.cell(Double(a), Double(o)), default: []].append(i)
        }
    }

    public convenience init?(url: URL) {
        guard let s = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        self.init(tsv: s)
    }

    static func cell(_ lat: Double, _ lon: Double) -> Int { (Int(floor(lat)) + 90) * 400 + Int(floor(lon)) + 180 }

    public func lookup(latitude: Double, longitude: Double) -> Place? {
        if latitude == 0 && longitude == 0 { return nil }
        var best = -1
        var bestDist = Double.greatestFiniteMagnitude
        let cosLat = cos(latitude * .pi / 180)
        for radius in 1...3 {
            for da in -radius...radius {
                for db in -radius...radius {
                    if radius > 1 && abs(da) < radius && abs(db) < radius { continue }
                    guard let bucket = grid[Self.cell(latitude + Double(da), longitude + Double(db))] else { continue }
                    for i32 in bucket {
                        let i = Int(i32)
                        let dy = Double(lat[i]) - latitude, dx = (Double(lon[i]) - longitude) * cosLat
                        let d = dx * dx + dy * dy
                        if d < bestDist { bestDist = d; best = i }
                    }
                }
            }
            if best >= 0 && bestDist.squareRoot() * 111 < Double(radius) * 80 { break }
        }
        guard best >= 0 else { return nil }
        // Una grande città conosciuta entro 12 km vince sul comune più vicino (Camp Nou → Barcellona, Pantheon → Roma).
        var famous = -1, famousDist = Double.greatestFiniteMagnitude
        let maxFamous = (12.0 / 111) * (12.0 / 111)
        for da in -1...1 {
            for db in -1...1 {
                guard let bucket = grid[Self.cell(latitude + Double(da), longitude + Double(db))] else { continue }
                for i32 in bucket where ItalianNames.cities[name[Int(i32)]] != nil {
                    let i = Int(i32)
                    let dy = Double(lat[i]) - latitude, dx = (Double(lon[i]) - longitude) * cosLat
                    let d = dx * dx + dy * dy
                    if d < maxFamous && d < famousDist { famousDist = d; famous = i }
                }
            }
        }
        if famous >= 0 { best = famous; bestDist = famousDist }
        let km = bestDist.squareRoot() * 111
        let code = cc[best]
        let region = admin[best].isEmpty ? nil : ItalianNames.region(admin[best])
        // Oltre 40 km dalla città più vicina mostriamo solo regione e paese.
        let city = km <= 40 ? ItalianNames.city(name[best]) : nil
        return Place(city: city, region: region, country: ItalianNames.country(code), countryCode: code)
    }
}
