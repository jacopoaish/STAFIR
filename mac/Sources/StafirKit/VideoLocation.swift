import Foundation

/** Posizione GPS scritta nei video MP4/MOV (box «©xyz» delle fotocamere Android, formato ISO 6709). */
public enum VideoLocation {
    /** "+38.1938+013.3275/" → (38.1938, 13.3275) */
    public static func parseISO6709(_ s: String) -> (Double, Double)? {
        let re = try! NSRegularExpression(pattern: "([+-]\\d{1,2}(?:\\.\\d+)?)([+-]\\d{1,3}(?:\\.\\d+)?)")
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s),
              let la = Double(s[a]), let lo = Double(s[b]), abs(la) <= 90, abs(lo) <= 180 else { return nil }
        return (la, lo)
    }

    /** Legge solo il box «moov» del file (non i dati video) e cerca la posizione. */
    public static func read(_ url: URL) -> (Double, Double)? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        let fileSize = (try? fh.seekToEnd()) ?? 0
        var pos: UInt64 = 0
        while pos + 8 <= fileSize {
            try? fh.seek(toOffset: pos)
            guard let h = try? fh.read(upToCount: 16), h.count >= 8 else { return nil }
            var size = UInt64(h.prefix(4).reduce(0) { $0 << 8 | UInt32($1) })
            let type = String(decoding: h[4..<8], as: UTF8.self)
            var header: UInt64 = 8
            if size == 1, h.count >= 16 { size = h[8..<16].reduce(0) { $0 << 8 | UInt64($1) }; header = 16 }
            if size == 0 { size = fileSize - pos }
            if size < header { return nil }
            if type == "moov" {
                guard size < 200_000_000 else { return nil }
                try? fh.seek(toOffset: pos + header)
                guard let moov = try? fh.read(upToCount: Int(size - header)) else { return nil }
                return find(in: moov)
            }
            pos += size
        }
        return nil
    }

    static func find(in d: Data) -> (Double, Double)? {
        let bytes = [UInt8](d)
        let tag: [UInt8] = [0xA9, 0x78, 0x79, 0x7A]   // ©xyz
        if bytes.count > 8 {
            for i in 0..<(bytes.count - 8) where bytes[i] == tag[0] && bytes[i + 1] == tag[1] && bytes[i + 2] == tag[2] && bytes[i + 3] == tag[3] {
                let len = Int(bytes[i + 4]) << 8 | Int(bytes[i + 5])
                let start = i + 8
                if len > 0, start + len <= bytes.count, let ll = parseISO6709(String(decoding: bytes[start..<start + len], as: UTF8.self)) { return ll }
            }
        }
        // Altri formati (es. com.apple.quicktime.location.ISO6709): cerca il testo
        let text = String(decoding: bytes.map { $0 >= 32 && $0 < 127 ? $0 : 32 }, as: UTF8.self)
        let re = try! NSRegularExpression(pattern: "[+-]\\d{2}\\.\\d{3,}[+-]\\d{3}\\.\\d{3,}")
        if let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let r = Range(m.range, in: text) {
            return parseISO6709(String(text[r]))
        }
        return nil
    }
}
