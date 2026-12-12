import Foundation
import CoreImage
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import StafirKit
import StafirStore

final class BlockingBox<T>: @unchecked Sendable { var r: Result<T, Error>? }

/** Auto-verifica del fotoritocco e del montaggio video (sulla GPU e con il codificatore hardware del Mac). */
extension SelfTest {

    /** Esegue codice asincrono aspettando il risultato (l'auto-verifica gira prima che l'app parta). */
    static func blocking<T: Sendable>(_ f: @escaping @Sendable () async throws -> T) throws -> T {
        let box = BlockingBox<T>(), sem = DispatchSemaphore(value: 0)
        Task.detached {
            do { box.r = .success(try await f()) } catch { box.r = .failure(error) }
            sem.signal()
        }
        sem.wait()
        return try box.r!.get()
    }

    /** Media dei canali (0…255) su una versione 32×32 dell'immagine. */
    static func stats(_ img: CIImage) -> (r: Double, g: Double, b: Double, a: Double, grayness: Double) {
        let s = 32.0
        let small = img.transformed(by: CGAffineTransform(scaleX: s / img.extent.width, y: s / img.extent.height))
        var px = [UInt8](repeating: 0, count: 32 * 32 * 4)
        PhotoRenderer.shared.context.render(small, toBitmap: &px, rowBytes: 32 * 4, bounds: CGRect(x: small.extent.minX, y: small.extent.minY, width: 32, height: 32),
                                            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var r = 0.0, g = 0.0, b = 0.0, a = 0.0, gray = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let R = Double(px[i]), G = Double(px[i + 1]), B = Double(px[i + 2])
            r += R; g += G; b += B; a += Double(px[i + 3]); gray += abs(R - G) + abs(G - B)
        }
        let n = Double(32 * 32)
        return (r / n, g / n, b / n, a / n, gray / n)
    }

    static func editorChecks(fixtures: URL, out: URL) throws {
        let r = PhotoRenderer.shared
        let dir = out.appendingPathComponent("editor", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // --- Foto ---
        let srcURL = dir.appendingPathComponent("IMG_20240502_173000.jpg")
        try FileManager.default.copyItem(at: fixtures.appendingPathComponent("IMG_20240502_173000.jpg"), to: srcURL)
        guard let img = PhotoRenderer.loadPreview(srcURL, maxPixel: 1600) else { ok(false, "Fotoritocco: foto non caricata"); return }
        let W = Int(img.extent.width), H = Int(img.extent.height)
        let base = stats(img)

        var e = PhotoEdit()
        e.filter = .vivid; e.adjust.exposure = 0.2; e.crop = NRect(0.1, 0.1, 0.9, 0.9); e.adjust.vignette = 0.3
        _ = r.cgImage(r.apply(e, to: img))
        var t = CFAbsoluteTimeGetCurrent()
        for i in 0..<20 { e.adjust.contrast = Double(i) / 40; _ = r.cgImage(r.apply(e, to: img)) }
        let perFrame = Double(ms(since: t)) / 20
        note("Anteprima del ritocco (\(W)×\(H), filtro + luce + ritaglio + vignettatura): \(String(format: "%.1f", perFrame)) ms per resa")
        ok(perFrame < 250, "Fotoritocco: anteprima resa sulla GPU in \(String(format: "%.0f", perFrame)) ms (meno di 250)")

        var mono = PhotoEdit(); mono.filter = .mono
        let m = stats(r.apply(mono, to: img))
        ok(m.grayness < 3 && base.grayness > 10, "Filtro Bianco e nero: colore \(String(format: "%.1f", m.grayness)) (era \(String(format: "%.1f", base.grayness)))")

        var warm = PhotoEdit(); warm.adjust.warmth = 0.8
        let w = stats(r.apply(warm, to: img))
        ok(w.r - w.b > base.r - base.b + 5, "Calore: rosso−blu da \(Int(base.r - base.b)) a \(Int(w.r - w.b))")

        var bright = PhotoEdit(); bright.adjust.exposure = 0.7
        let b = stats(r.apply(bright, to: img))
        ok(b.g > base.g + 10, "Esposizione: luminosità da \(Int(base.g)) a \(Int(b.g))")

        var geo = PhotoEdit(); geo.rotation = 90; geo.crop = NRect(0, 0, 0.5, 1)
        let g = r.apply(geo, to: img)
        let want = geo.outputSize(width: W, height: H)
        ok(abs(Int(g.extent.width) - want.0) <= 1 && abs(Int(g.extent.height) - want.1) <= 1,
           "Ruota e ritaglia: \(Int(g.extent.width))×\(Int(g.extent.height)) (attesi \(want.0)×\(want.1))")

        var st = PhotoEdit(); st.straighten = 8
        let s = r.apply(st, to: img)
        ok(Int(s.extent.width) == W && Int(s.extent.height) == H, "Raddrizza: stesse dimensioni \(Int(s.extent.width))×\(Int(s.extent.height))")

        var fix = PhotoEdit(); fix.adjust.deblur = 0.8; fix.adjust.motion = 0.7; fix.adjust.motionAngle = 30
        t = CFAbsoluteTimeGetCurrent()
        let f = r.apply(fix, to: img)
        let fcg = r.cgImage(f)
        ok(fcg != nil && Int(f.extent.width) == W, "Correggi sfocatura e mosso: resa in \(ms(since: t)) ms")

        let auto = PhotoRenderer.autoFilters(for: img)
        var au = PhotoEdit(); au.auto = true
        ok(r.cgImage(r.apply(au, to: img, auto: auto)) != nil, "Migliora automaticamente: \(auto.count) correzioni calcolate dal Mac")

        // soggetto (Vision)
        let portraitURL = fixtures.appendingPathComponent("IMG_20240610_120000.jpg")
        if let p = PhotoRenderer.loadPreview(portraitURL, maxPixel: 1200) {
            t = CFAbsoluteTimeGetCurrent()
            let mask = r.subjectMask(for: p)
            ok(mask != nil, "Soggetto riconosciuto (cane) in \(ms(since: t)) ms")
            if let mask {
                var tr = PhotoEdit(); tr.subject = .transparentBackground
                let out = r.apply(tr, to: p, mask: mask)
                let corner = stats(out.cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40)))
                let whole = stats(out)
                ok(corner.a < 60 && whole.a > 20, "Sfondo trasparente: angolo trasparente (\(Int(corner.a))), soggetto visibile (\(Int(whole.a)))")
                let png = dir.appendingPathComponent("trasparente.png")
                try r.write(out, to: png, type: .png, metadataFrom: portraitURL)
                ok(FileManager.default.fileExists(atPath: png.path), "Sfondo trasparente salvato in PNG")
                var bl = PhotoEdit(); bl.subject = .blurBackground
                ok(r.cgImage(r.apply(bl, to: p, mask: mask)) != nil, "Sfondo sfocato")
            }
        }

        // salvataggio a piena risoluzione, accanto all'originale, con i metadati
        var save = PhotoEdit(); save.rotation = 90; save.crop = NRect(0.2, 0, 1, 1); save.filter = .warm
        let dest = EditSaver.destination(for: srcURL, ext: "jpg")
        t = CFAbsoluteTimeGetCurrent()
        try EditSaver.renderPhoto(source: srcURL, edit: save, previewMask: nil, to: dest, type: .jpeg)
        let saveMs = ms(since: t)
        let full = PhotoRenderer.loadFull(srcURL)!
        let wantFull = save.outputSize(width: Int(full.extent.width), height: Int(full.extent.height))
        var props: [CFString: Any] = [:]
        if let src = CGImageSourceCreateWithURL(dest as CFURL, nil) { props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:] }
        let pw = props[kCGImagePropertyPixelWidth] as? Int ?? 0, ph = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        ok(dest.lastPathComponent.hasPrefix("IMG_20240502_173000 ") && abs(pw - wantFull.0) <= 1 && abs(ph - wantFull.1) <= 1,
           "Copia salvata «\(dest.lastPathComponent)» \(pw)×\(ph) in \(saveMs) ms (attesi \(wantFull.0)×\(wantFull.1))")
        ok(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:05:02 17:30:00" && gps != nil && (props[kCGImagePropertyOrientation] as? Int ?? 1) == 1,
           "La copia conserva data di scatto e posizione GPS")
        let mem = try Store.inMemory()
        let added = try EditSaver.addFile(dest, store: mem)
        ok(added.item.source == .edited && added.item.id > 0 && added.item.lat != nil, "La copia entra nel catalogo tra le «Modificate», con la posizione")
        ok(FileManager.default.contentsEqual(atPath: srcURL.path, andPath: fixtures.appendingPathComponent("IMG_20240502_173000.jpg").path),
           "L'originale non è stato toccato")

        // --- Video ---
        let vURL = fixtures.appendingPathComponent("VID_20230815_102000.mp4")
        let main = AVURLAsset(url: vURL)
        func duration(_ u: URL) throws -> Double { try blocking { try await AVURLAsset(url: u).load(.duration).seconds } }

        var v = VideoEdit(duration: 4)
        v.cut(1, 2); v.speed = 2
        let v1 = dir.appendingPathComponent("VID tagliato veloce.mp4")
        t = CFAbsoluteTimeGetCurrent()
        let edit1 = v
        try blocking {
            let b = try await VideoComposer.build(main: main, appended: [], edit: edit1)
            try await VideoComposer.export(b, metadataFrom: main, to: v1) { _ in }
        }
        let d1 = try duration(v1)
        ok(abs(d1 - v.finalDuration) < 0.2, "Video: tolto un pezzo e velocità 2× → \(String(format: "%.2f", d1)) s (attesi \(String(format: "%.2f", v.finalDuration))) in \(ms(since: t)) ms")

        var trim = VideoEdit(duration: 4); trim.start = 0.5; trim.end = 3.5
        let v2 = dir.appendingPathComponent("VID solo tagli.mp4")
        t = CFAbsoluteTimeGetCurrent()
        let edit2 = trim
        let passthrough = try blocking {
            let b = try await VideoComposer.build(main: main, appended: [], edit: edit2)
            try await VideoComposer.export(b, metadataFrom: main, to: v2) { _ in }
            return b.passthrough
        }
        let d2 = try duration(v2)
        ok(passthrough && abs(d2 - 3) < 0.3, "Video: solo tagli copiati senza ricodifica → \(String(format: "%.2f", d2)) s in \(ms(since: t)) ms")
        let loc = VideoLocation.read(v2)
        ok(loc != nil && abs((loc?.0 ?? 0) - 38.1938) < 0.01, "Video modificato: posizione GPS conservata")

        var rot = VideoEdit(duration: 4); rot.rotateRight()
        let v3 = dir.appendingPathComponent("VID ruotato.mp4")
        let edit3 = rot
        let sizes = try blocking { () -> (CGSize, CGSize) in
            let b = try await VideoComposer.build(main: main, appended: [], edit: edit3)
            try await VideoComposer.export(b, metadataFrom: main, to: v3) { _ in }
            func oriented(_ a: AVAsset) async throws -> CGSize {
                guard let tr = try await a.loadTracks(withMediaType: .video).first else { return .zero }
                let (n, x) = try await tr.load(.naturalSize, .preferredTransform)
                let r = CGRect(origin: .zero, size: n).applying(x)
                return CGSize(width: abs(r.width), height: abs(r.height))
            }
            return (try await oriented(main), try await oriented(AVURLAsset(url: v3)))
        }
        ok(Int(sizes.0.width) == Int(sizes.1.height) && Int(sizes.0.height) == Int(sizes.1.width),
           "Video ruotato: \(Int(sizes.0.width))×\(Int(sizes.0.height)) → \(Int(sizes.1.width))×\(Int(sizes.1.height))")

        var join = VideoEdit(duration: 4); join.appended = [4]; join.mute = true
        let v4 = dir.appendingPathComponent("VID unito.mp4")
        let edit4 = join
        t = CFAbsoluteTimeGetCurrent()
        try blocking {
            let b = try await VideoComposer.build(main: main, appended: [AVURLAsset(url: vURL)], edit: edit4)
            try await VideoComposer.export(b, metadataFrom: main, to: v4) { _ in }
        }
        let d4 = try duration(v4)
        let audio = try blocking { try await AVURLAsset(url: v4).loadTracks(withMediaType: .audio).count }
        ok(abs(d4 - 8) < 0.3 && audio == 0, "Video uniti e senza audio → \(String(format: "%.2f", d4)) s in \(ms(since: t)) ms")
    }
}
