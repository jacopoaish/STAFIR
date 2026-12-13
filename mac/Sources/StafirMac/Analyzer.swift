import Foundation
import Vision
import CoreML
import CoreGraphics
import Accelerate
import StafirKit
import StafirStore

/**
 Analisi sul Mac con Apple Vision (Neural Engine): cosa c'è nella foto, testo leggibile, volti.
 I volti vengono trasformati in un'impronta di 128 numeri dallo stesso modello FaceNet dell'app Android (Core ML).
 */
final class Analyzer: @unchecked Sendable {
    static let version = 1
    /** Quante foto analizzare insieme: Vision e Core ML usano Neural Engine e GPU, la CPU prepara le immagini. */
    static let parallelism = min(max(2, ProcessInfo.processInfo.activeProcessorCount - 2), 8)
    static let workSize = 1024
    static let faceSize = 160
    static let faceMargin: CGFloat = 1.25
    static let minFacePx: CGFloat = 40

    let geocoder: OfflineGeocoder?
    private let faceModel: MLModel?
    private let modelLock = NSLock()

    var faceModelAvailable: Bool { faceModel != nil }

    init(geocoder: OfflineGeocoder?, faceModelURL: URL) {
        self.geocoder = geocoder
        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        faceModel = try? MLModel(contentsOf: faceModelURL, configuration: cfg)
    }

    struct Output {
        var result: Store.AnalysisResult
        var ms: Double
        var debug: [String] = []
    }

    /** Analizza un elemento. Restituisce nil se l'immagine non si può leggere. */
    func analyze(_ item: MediaItem, image: CGImage?) -> Output? {
        let start = CFAbsoluteTimeGetCurrent()
        let place: (String?, String?, String?)? = {
            guard let la = item.lat, let lo = item.lon, let p = geocoder?.lookup(latitude: la, longitude: lo) else { return nil }
            return (p.city, p.region, p.country)
        }()
        guard let cg = image else {
            // Niente immagine (es. file danneggiato): salviamo almeno il luogo, così non si riprova all'infinito.
            return Output(result: Store.AnalysisResult(labels: [], text: "", faces: [], place: place), ms: 0)
        }
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
        let classify = VNClassifyImageRequest()
        let textBoxes = VNDetectTextRectanglesRequest()
        let faces = VNDetectFaceRectanglesRequest()
        faces.revision = VNDetectFaceRectanglesRequestRevision3
        try? handler.perform([classify, textBoxes, faces])

        var labels: [LabelScore] = []
        for o in (classify.results ?? []) where o.confidence >= 0.12 {
            labels.append(LabelScore(Vocabulary.normalizeLabel(o.identifier), Double(o.confidence)))
        }
        labels = Array(labels.sorted { $0.confidence > $1.confidence }.prefix(25))

        // Testo: solo se Vision vede delle righe scritte (la lettura completa è la parte più lenta).
        var text = ""
        let boxes = textBoxes.results?.count ?? 0
        let textLike = labels.contains { Vocabulary.textLikeLabels.contains($0.label) } || item.source == .screenshot
        if boxes >= 3 || (textLike && boxes >= 1) {
            let ocr = VNRecognizeTextRequest()
            ocr.recognitionLevel = .accurate
            ocr.recognitionLanguages = ["it-IT", "en-US"]
            ocr.usesLanguageCorrection = true
            try? handler.perform([ocr])
            text = (ocr.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.filter({ $0.isLetter || $0.isNumber }).count >= 15 { labels.append(LabelScore(Vocabulary.textOCR, 0.9)) }
        let receipt = ReceiptDetector.score(clean)
        if receipt > 0 { labels.append(LabelScore(Vocabulary.receiptOCR, Double(receipt))) }
        let keywords = receipt >= 0.6 ? "scontrino scontrini ricevuta" : ""

        // Volti
        var found: [FaceRecord] = []
        var debug: [String] = []
        if faceModel != nil {
            let W = CGFloat(cg.width), H = CGFloat(cg.height)
            for f in faces.results ?? [] {
                let bb = f.boundingBox   // normalizzato, origine in basso a sinistra
                let rect = CGRect(x: bb.minX * W, y: (1 - bb.maxY) * H, width: bb.width * W, height: bb.height * H)
                let size = min(rect.width, rect.height)
                let yaw = abs((f.yaw?.doubleValue ?? 0) * 180 / .pi)
                let pitch = abs((f.pitch?.doubleValue ?? 0) * 180 / .pi)
                // Volti piccoli o girati danno impronte poco affidabili; un volto grande in primo piano si tiene comunque.
                let big = size >= 0.12 * max(W, H)
                debug.append("volto \(Int(size)) px, girato \(Int(yaw))°/\(Int(pitch))°")
                if size < Self.minFacePx || yaw > (big ? 55 : 40) || pitch > (big ? 45 : 30) { debug[debug.count - 1] += " scartato"; continue }
                let roll = f.roll?.doubleValue ?? 0
                guard let emb = embed(cg, center: CGPoint(x: rect.midX, y: rect.midY), box: max(rect.width, rect.height), roll: roll) else { continue }
                let quality = min(Double(size / max(W, H)), 1) * (1 - yaw / 90)
                found.append(FaceRecord(mediaId: item.id,
                                        box: (Double(rect.minX / W), Double(rect.minY / H), Double(rect.maxX / W), Double(rect.maxY / H)),
                                        embedding: emb, quality: quality))
            }
        }
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000
        if (faces.results ?? []).isEmpty { debug.append("nessun volto visto da Vision") }
        return Output(result: Store.AnalysisResult(labels: labels, text: clean, keywords: keywords, faces: found, place: place), ms: ms, debug: debug)
    }

    /** Ritaglio 160×160 del volto (raddrizzato) → impronta normalizzata. */
    func embed(_ img: CGImage, center: CGPoint, box: CGFloat, roll: Double) -> [Float]? {
        guard let model = faceModel else { return nil }
        let S = Self.faceSize
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
        // Coordinate CoreGraphics: origine in basso a sinistra.
        let scale = CGFloat(S) / (box * Self.faceMargin)
        let cy = CGFloat(img.height) - center.y
        ctx.translateBy(x: CGFloat(S) / 2, y: CGFloat(S) / 2)
        ctx.scaleBy(x: scale, y: scale)
        ctx.rotate(by: CGFloat(-roll))
        ctx.translateBy(x: -center.x, y: -cy)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        guard let data = ctx.data else { return nil }
        let px = data.bindMemory(to: UInt8.self, capacity: S * S * 4)

        // standardizzazione per immagine (come in addestramento FaceNet)
        let n = S * S
        var sum = 0.0, sq = 0.0
        for i in 0..<n {
            for c in 0..<3 { let v = Double(px[i * 4 + c]); sum += v; sq += v * v }
        }
        let count = Double(n * 3)
        let mean = sum / count
        let std = max((sq / count - mean * mean).squareRoot(), 1 / count.squareRoot())
        guard let arr = try? MLMultiArray(shape: [1, NSNumber(value: S), NSNumber(value: S), 3], dataType: .float32) else { return nil }
        let dst = arr.dataPointer.bindMemory(to: Float.self, capacity: n * 3)
        for i in 0..<n {
            for c in 0..<3 { dst[i * 3 + c] = Float((Double(px[i * 4 + c]) - mean) / std) }
        }
        modelLock.lock(); defer { modelLock.unlock() }
        guard let input = try? MLDictionaryFeatureProvider(dictionary: ["face": MLFeatureValue(multiArray: arr)]),
              let out = try? model.prediction(from: input),
              let e = out.featureValue(for: "embedding")?.multiArrayValue else { return nil }
        var v = [Float](repeating: 0, count: e.count)
        if e.dataType == .float32 {
            let p = e.dataPointer.bindMemory(to: Float.self, capacity: e.count)
            for i in 0..<e.count { v[i] = p[i] }
        } else {
            for i in 0..<e.count { v[i] = e[i].floatValue }
        }
        return FaceMath.normalize(v)
    }
}
