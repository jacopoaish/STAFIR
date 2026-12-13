import Foundation
import StafirKit
import StafirStore

/** «Misura la velocità»: tempi veri sul Mac dell'utente (anteprime, apertura, analisi, ricerca). */
enum SpeedTest {
    static var chip: String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return String(cString: buf)
    }

    static func ms(_ t: CFAbsoluteTime) -> Double { (CFAbsoluteTimeGetCurrent() - t) * 1000 }
    static func f(_ v: Double) -> String { v < 10 ? String(format: "%.1f", v) : String(format: "%.0f", v) }

    /** Sincrono: chiamarlo fuori dal thread principale. Non modifica il catalogo. */
    static func run(store: Store, analyzer: Analyzer, screenPixel: Int, progress: ((String) -> Void)? = nil) -> [String] {
        var out: [String] = ["\(chip) · \(ProcessInfo.processInfo.activeProcessorCount) core · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"]
        let all = (try? store.search(SearchQuery(), limit: 400)) ?? []
        let photos = all.filter { !$0.isVideo }
        guard !photos.isEmpty else { return out + [L("Nessuna foto nel catalogo da misurare.")] }
        let loader = ImageLoader.shared

        // 1) Anteprime della griglia, a freddo
        progress?(L("Anteprime…"))
        loader.clearMemory()
        let sample = Array(photos.prefix(120))
        var t = CFAbsoluteTimeGetCurrent()
        DispatchQueue.concurrentPerform(iterations: sample.count) { i in _ = loader.image(sample[i], maxPixel: ImageLoader.thumbPixel) }
        let thumbs = ms(t)
        out.append(L("Anteprime della griglia: %@ al secondo (%@ in %@ ms)", f(Double(sample.count) / thumbs * 1000), "\(sample.count)", f(thumbs)))

        // 2) Apertura a schermo intero
        progress?(L("Apertura delle foto…"))
        let open = Array(photos.prefix(10))
        var times: [Double] = []
        for m in open {
            t = CFAbsoluteTimeGetCurrent()
            _ = loader.image(m, maxPixel: screenPixel)
            times.append(ms(t))
        }
        out.append(L("Apertura a schermo intero (%@ px): %@ ms in media, la successiva è già pronta", "\(screenPixel)", f(times.reduce(0, +) / Double(times.count))))

        // 3) Analisi: una alla volta e in parallelo
        progress?(L("Analisi…"))
        let an = Array(photos.prefix(24))
        let imgs = an.map { loader.analysisImage($0) }
        times = []
        for (m, img) in zip(an.prefix(8), imgs.prefix(8)) {
            t = CFAbsoluteTimeGetCurrent(); _ = analyzer.analyze(m, image: img); times.append(ms(t))
        }
        let single = times.reduce(0, +) / Double(max(times.count, 1))
        t = CFAbsoluteTimeGetCurrent()
        DispatchQueue.concurrentPerform(iterations: an.count) { i in _ = analyzer.analyze(an[i], image: imgs[i]) }
        let par = ms(t)
        out.append(L("Analisi (cosa c'è, testo, volti): %@ ms per foto da sola, %@ foto al secondo in parallelo", f(single), f(Double(an.count) / par * 1000)))
        let total = (try? store.totalCount()) ?? 0
        let rate = Double(an.count) / par * 1000
        if total > 0 && rate > 0 {
            let minutes = Double(total) / rate / 60
            out.append(L("Tutta la libreria (%@ elementi): circa %@ minuti di analisi, con il Mac in carica", total.formatted(), f(minutes)))
        }

        // 4) Ricerca
        progress?(L("Ricerca…"))
        let parser = (try? store.parser()) ?? ItalianQueryParser()
        let phrases = ["cani al mare", "scontrini", "foto di whatsapp", "estate scorsa", "video", "selfie", "foto a Roma", "documenti"]
        t = CFAbsoluteTimeGetCurrent()
        var n = 0
        for _ in 0..<5 { for p in phrases { n += ((try? store.search(parser.parse(p))) ?? []).count } }
        out.append(L("Ricerca: %@ ms per frase (capita e cercata in tutta la libreria)", f(ms(t) / Double(phrases.count * 5))))
        loader.clearMemory()
        return out
    }
}
