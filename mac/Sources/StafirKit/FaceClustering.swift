import Foundation

/** Operazioni sulle "impronte" dei volti (vettori di numeri, uno per volto). */
public enum FaceMath {
    public static func normalize(_ v: [Float]) -> [Float] {
        var s: Float = 0
        for x in v { s += x * x }
        let n = s.squareRoot()
        guard n > 1e-6 else { return v }
        return v.map { $0 / n }
    }

    /** Somiglianza tra due impronte normalizzate: 1 = identiche. */
    public static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<min(a.count, b.count) { s += a[i] * b[i] }
        return s
    }

    public static func toData(_ v: [Float]) -> Data { v.withUnsafeBufferPointer { Data(buffer: $0) } }
    public static func fromData(_ d: Data) -> [Float] {
        d.withUnsafeBytes { raw in Array(raw.bindMemory(to: Float.self)) }
    }
}

/** Un gruppo di volti della stessa persona: [sum] è la somma delle impronte (il centro è sum normalizzata). */
public final class FaceGroup {
    public let id: Int64
    public var sum: [Float]
    public var count: Int
    public var named: Bool
    public init(id: Int64, sum: [Float], count: Int, named: Bool) { self.id = id; self.sum = sum; self.count = count; self.named = named }
    public var centroid: [Float] { FaceMath.normalize(sum) }
    public func add(_ v: [Float]) {
        if sum.isEmpty { sum = [Float](repeating: 0, count: v.count) }
        for i in 0..<v.count { sum[i] += v[i] }
        count += 1
    }
}

/** Raggruppa i volti della stessa persona, con prudenza (meglio due gruppi che due persone mescolate). */
public struct FaceClusterer: Sendable {
    public var threshold: Float
    public var namedThreshold: Float
    public var mergeThreshold: Float
    public init(threshold: Float = 0.48, namedThreshold: Float = 0.45, mergeThreshold: Float = 0.6) {
        self.threshold = threshold; self.namedThreshold = namedThreshold; self.mergeThreshold = mergeThreshold
    }

    public func bestMatch(_ face: [Float], _ groups: [FaceGroup], excluded: Set<Int64> = []) -> (id: Int64, similarity: Float)? {
        var best: (Int64, Float)? = nil
        for g in groups where !excluded.contains(g.id) && g.count > 0 {
            let s = FaceMath.cosine(face, g.centroid)
            let t = g.named ? namedThreshold : threshold
            if s >= t && (best == nil || s > best!.1) { best = (g.id, s) }
        }
        return best.map { (id: $0.0, similarity: $0.1) }
    }

    /** Coppie (resta, confluisce) di gruppi da unire. */
    public func mergeCandidates(_ groups: [FaceGroup], limit: Int = 1500) -> [(Int64, Int64)] {
        let top = Array(groups.filter { $0.count > 0 }.sorted { $0.count > $1.count }.prefix(limit))
        let cents = top.map(\.centroid)
        var absorbed = Set<Int64>()
        var out: [(Int64, Int64)] = []
        for a in 0..<top.count where !absorbed.contains(top[a].id) {
            for b in (a + 1)..<max(a + 1, top.count) where !absorbed.contains(top[b].id) {
                if top[a].named && top[b].named { continue }
                if FaceMath.cosine(cents[a], cents[b]) >= mergeThreshold {
                    let (keep, drop) = top[b].named && !top[a].named ? (top[b], top[a]) : (top[a], top[b])
                    out.append((keep.id, drop.id)); absorbed.insert(drop.id)
                }
            }
        }
        return out
    }
}
