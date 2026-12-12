import Foundation

/** Dove trovare i file inclusi nell'app (dati geografici, modello dei volti) e dove salvare il catalogo. */
enum AppPaths {
    static var resources: URL {
        if let env = ProcessInfo.processInfo.environment["STAFIR_RESOURCES"] { return URL(fileURLWithPath: env) }
        return Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
    static var cities: URL { resources.appendingPathComponent("cities.tsv") }
    static var faceModel: URL { resources.appendingPathComponent("FaceNet.mlmodelc") }

    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Stafir", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static var database: URL { support.appendingPathComponent("catalogo.sqlite") }
}

enum Fmt {
    static let monthFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateFormat = "LLLL yyyy"; return f
    }()
    static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateStyle = .full; f.timeStyle = .short; return f
    }()

    /** "2024-08" → "Agosto 2024" */
    static func month(_ key: String) -> String {
        let p = key.split(separator: "-")
        guard p.count == 2, let y = Int(p[0]), let m = Int(p[1]) else { return key }
        var c = DateComponents(); c.year = y; c.month = m; c.day = 1
        guard let d = Calendar.current.date(from: c) else { return key }
        return monthFormatter.string(from: d).capitalized(with: Locale(identifier: "it_IT"))
    }

    static func date(_ ms: Int64) -> String { dayFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000)) }

    static func duration(_ ms: Int64) -> String {
        let s = Int(ms / 1000)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? "1 \(one)" : "\(n.formatted()) \(many)" }
}
