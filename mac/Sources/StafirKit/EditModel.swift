import Foundation

/**
 * Regolazioni di una foto. Ogni valore va da -1 a 1 (0 = nessuna modifica),
 * tranne mono, sepia, deblur e motion che vanno da 0 a 1.
 */
public struct Adjustments: Equatable, Hashable, Sendable {
    public var exposure: Double = 0, brightness: Double = 0, contrast: Double = 0
    public var highlights: Double = 0, shadows: Double = 0
    public var saturation: Double = 0, vibrance: Double = 0
    public var warmth: Double = 0, tint: Double = 0
    public var fade: Double = 0, vignette: Double = 0, sharpness: Double = 0
    public var mono: Double = 0, sepia: Double = 0
    /** Correzione della sfocatura (0..1). */
    public var deblur: Double = 0
    /** Correzione del mosso (0..1) lungo la direzione motionAngle (gradi, 0 = orizzontale). */
    public var motion: Double = 0, motionAngle: Double = 0

    public init(exposure: Double = 0, brightness: Double = 0, contrast: Double = 0, highlights: Double = 0, shadows: Double = 0,
                saturation: Double = 0, vibrance: Double = 0, warmth: Double = 0, tint: Double = 0, fade: Double = 0,
                vignette: Double = 0, sharpness: Double = 0, mono: Double = 0, sepia: Double = 0, deblur: Double = 0,
                motion: Double = 0, motionAngle: Double = 0) {
        self.exposure = exposure; self.brightness = brightness; self.contrast = contrast; self.highlights = highlights
        self.shadows = shadows; self.saturation = saturation; self.vibrance = vibrance; self.warmth = warmth; self.tint = tint
        self.fade = fade; self.vignette = vignette; self.sharpness = sharpness; self.mono = mono; self.sepia = sepia
        self.deblur = deblur; self.motion = motion; self.motionAngle = motionAngle
    }

    public var isIdentity: Bool { self == Adjustments() }

    static func c(_ v: Double) -> Double { min(1, max(-1, v)) }
    static func u(_ v: Double) -> Double { min(1, max(0, v)) }

    /** Somma (filtro + ritocchi), restando nei limiti. */
    public static func + (a: Adjustments, o: Adjustments) -> Adjustments {
        Adjustments(exposure: c(a.exposure + o.exposure), brightness: c(a.brightness + o.brightness), contrast: c(a.contrast + o.contrast),
                    highlights: c(a.highlights + o.highlights), shadows: c(a.shadows + o.shadows), saturation: c(a.saturation + o.saturation),
                    vibrance: c(a.vibrance + o.vibrance), warmth: c(a.warmth + o.warmth), tint: c(a.tint + o.tint), fade: c(a.fade + o.fade),
                    vignette: c(a.vignette + o.vignette), sharpness: c(a.sharpness + o.sharpness), mono: u(a.mono + o.mono),
                    sepia: u(a.sepia + o.sepia), deblur: u(a.deblur + o.deblur), motion: u(a.motion + o.motion),
                    motionAngle: o.motion > 0 ? o.motionAngle : a.motionAngle)
    }

    /** Le stesse regolazioni più leggere o più forti (intensità di un filtro). */
    public func scaled(_ k: Double) -> Adjustments {
        Adjustments(exposure: exposure * k, brightness: brightness * k, contrast: contrast * k, highlights: highlights * k,
                    shadows: shadows * k, saturation: saturation * k, vibrance: vibrance * k, warmth: warmth * k, tint: tint * k,
                    fade: fade * k, vignette: vignette * k, sharpness: sharpness * k, mono: Self.u(mono * k), sepia: Self.u(sepia * k),
                    deblur: Self.u(deblur * k), motion: Self.u(motion * k), motionAngle: motionAngle)
    }

    /** I cursori dell'editor, nell'ordine in cui compaiono. */
    public enum Slider: String, CaseIterable, Sendable {
        case exposure, brightness, contrast, highlights, shadows, saturation, vibrance, warmth, tint, fade, vignette, sharpness
        public var italian: String {
            switch self {
            case .exposure: return "Esposizione"
            case .brightness: return "Luminosità"
            case .contrast: return "Contrasto"
            case .highlights: return "Luci"
            case .shadows: return "Ombre"
            case .saturation: return "Saturazione"
            case .vibrance: return "Vividezza"
            case .warmth: return "Calore"
            case .tint: return "Tinta"
            case .fade: return "Sbiadito"
            case .vignette: return "Vignettatura"
            case .sharpness: return "Nitidezza"
            }
        }
        public var keyPath: WritableKeyPath<Adjustments, Double> {
            switch self {
            case .exposure: return \.exposure
            case .brightness: return \.brightness
            case .contrast: return \.contrast
            case .highlights: return \.highlights
            case .shadows: return \.shadows
            case .saturation: return \.saturation
            case .vibrance: return \.vibrance
            case .warmth: return \.warmth
            case .tint: return \.tint
            case .fade: return \.fade
            case .vignette: return \.vignette
            case .sharpness: return \.sharpness
            }
        }
    }
}

/** Filtri pronti (gli stessi dell'app Android). */
public enum PhotoFilter: String, CaseIterable, Sendable {
    case original, vivid, warm, cool, drama, vintage, pastel, night, mono, noir, sepia

    public var italian: String {
        switch self {
        case .original: return "Originale"
        case .vivid: return "Vivace"
        case .warm: return "Caldo"
        case .cool: return "Freddo"
        case .drama: return "Drammatico"
        case .vintage: return "Vintage"
        case .pastel: return "Pastello"
        case .night: return "Notte"
        case .mono: return "Bianco e nero"
        case .noir: return "Noir"
        case .sepia: return "Seppia"
        }
    }

    public var adjustments: Adjustments {
        switch self {
        case .original: return Adjustments()
        case .vivid: return Adjustments(contrast: 0.15, saturation: 0.3, vibrance: 0.2)
        case .warm: return Adjustments(saturation: 0.1, warmth: 0.45, fade: 0.1)
        case .cool: return Adjustments(contrast: 0.05, warmth: -0.4, tint: -0.05)
        case .drama: return Adjustments(contrast: 0.4, highlights: -0.3, shadows: -0.15, saturation: -0.1, vignette: 0.4)
        case .vintage: return Adjustments(contrast: -0.1, saturation: -0.25, warmth: 0.25, fade: 0.45, vignette: 0.3)
        case .pastel: return Adjustments(brightness: 0.15, contrast: -0.2, saturation: -0.15, fade: 0.35)
        case .night: return Adjustments(contrast: 0.2, shadows: 0.2, warmth: -0.3, tint: 0.1, vignette: 0.35)
        case .mono: return Adjustments(contrast: 0.15, mono: 1)
        case .noir: return Adjustments(contrast: 0.5, shadows: -0.2, vignette: 0.5, mono: 1)
        case .sepia: return Adjustments(fade: 0.15, vignette: 0.25, sepia: 1)
        }
    }
}

/** Effetti che usano il soggetto della foto (riconosciuto sul Mac). */
public enum SubjectEffect: String, CaseIterable, Sendable {
    case none, blurBackground, colorPop, whiteBackground, transparentBackground
    public var italian: String {
        switch self {
        case .none: return "Nessuno"
        case .blurBackground: return "Sfondo sfocato"
        case .colorPop: return "Colore solo sul soggetto"
        case .whiteBackground: return "Sfondo bianco"
        case .transparentBackground: return "Sfondo trasparente"
        }
    }
}

/** Riquadro in frazioni dell'immagine (0..1, origine in alto a sinistra). */
public struct NRect: Equatable, Hashable, Sendable {
    public var left: Double, top: Double, right: Double, bottom: Double
    public init(_ left: Double = 0, _ top: Double = 0, _ right: Double = 1, _ bottom: Double = 1) {
        self.left = left; self.top = top; self.right = right; self.bottom = bottom
    }
    public var width: Double { right - left }
    public var height: Double { bottom - top }
    public var isFull: Bool { left <= 0 && top <= 0 && right >= 1 && bottom >= 1 }
}

/** Calcoli del riquadro di ritaglio mentre lo si trascina. */
public enum CropMath {
    public static let minSize = 0.08

    public static func move(_ r: NRect, _ dx: Double, _ dy: Double) -> NRect {
        let nx = min(max(r.left + dx, 0), 1 - r.width), ny = min(max(r.top + dy, 0), 1 - r.height)
        return NRect(nx, ny, nx + r.width, ny + r.height)
    }

    /** Trascina un angolo (0 alto-sx, 1 alto-dx, 2 basso-dx, 3 basso-sx); l'opposto resta fermo. aspect = larghezza/altezza in frazioni. */
    public static func resize(_ r: NRect, corner: Int, _ dx: Double, _ dy: Double, aspect: Double? = nil) -> NRect {
        let left = corner == 0 || corner == 3, top = corner == 0 || corner == 1
        let ax = left ? r.right : r.left, ay = top ? r.bottom : r.top
        let cx = min(max((left ? r.left : r.right) + dx, 0), 1), cy = min(max((top ? r.top : r.bottom) + dy, 0), 1)
        var w = max(left ? ax - cx : cx - ax, minSize), h = max(top ? ay - cy : cy - ay, minSize)
        let maxW = left ? ax : 1 - ax, maxH = top ? ay : 1 - ay
        if let aspect {
            if w / h > aspect { h = w / aspect } else { w = h * aspect }
            let k = min(1, maxW / w, maxH / h)
            w *= k; h *= k
        } else {
            w = min(w, maxW); h = min(h, maxH)
        }
        let l = left ? ax - w : ax, t = top ? ay - h : ay
        return NRect(l, t, l + w, t + h)
    }

    /** Il riquadro più grande con le proporzioni date (in pixel), centrato. */
    public static func centered(aspect pixelAspect: Double, imageWidth: Double, imageHeight: Double) -> NRect {
        let a = pixelAspect / (imageWidth / imageHeight)  // proporzioni in frazioni
        if a >= 1 { let h = 1 / a; return NRect(0, (1 - h) / 2, 1, (1 + h) / 2) }
        return NRect((1 - a) / 2, 0, (1 + a) / 2, 1)
    }
}

/** Tutte le modifiche di una foto: solo istruzioni, l'originale non viene mai toccato. */
public struct PhotoEdit: Equatable, Hashable, Sendable {
    /** Rotazione a scatti di 90° in senso orario (0, 90, 180, 270). */
    public var rotation = 0
    public var flipH = false
    /** Raddrizzamento fine in gradi (-45..45). */
    public var straighten = 0.0
    /** Ritaglio in frazioni della foto già ruotata e raddrizzata. */
    public var crop = NRect()
    public var filter = PhotoFilter.original
    public var filterStrength = 1.0
    public var adjust = Adjustments()
    /** «Migliora automaticamente» (correzioni calcolate dal Mac sulla foto). */
    public var auto = false
    public var subject = SubjectEffect.none
    public var subjectStrength = 0.6

    public init() {}

    public var isEdited: Bool { self != PhotoEdit() }
    public var total: Adjustments { filter.adjustments.scaled(filterStrength) + adjust }
    public var needsTransparency: Bool { subject == .transparentBackground }

    public mutating func rotateRight() { rotation = (rotation + 90) % 360; crop = NRect() }
    public mutating func rotateLeft() { rotation = (rotation + 270) % 360; crop = NRect() }

    /** Dimensioni finali in pixel, date quelle dell'originale (già raddrizzato per l'orientamento EXIF). */
    public func outputSize(width: Int, height: Int) -> (Int, Int) {
        let swap = rotation % 180 != 0
        let w = Double(swap ? height : width), h = Double(swap ? width : height)
        return (max(1, Int((w * crop.width).rounded())), max(1, Int((h * crop.height).rounded())))
    }
}

/** Un pezzo tolto dal video (in secondi del video originale). */
public struct VideoCut: Equatable, Hashable, Sendable {
    public var start: Double, end: Double
    public init(_ start: Double, _ end: Double) { self.start = min(start, end); self.end = max(start, end) }
}

/** Le modifiche di un video: tratto tenuto, pezzi tolti, velocità, rotazione, audio, video uniti in coda. */
public struct VideoEdit: Equatable, Hashable, Sendable {
    public var start = 0.0
    public var end: Double
    public var cuts: [VideoCut] = []
    public var speed = 1.0
    /** Rotazione a scatti di 90° in senso orario. */
    public var rotation = 0
    public var mute = false
    /** Durate dei video aggiunti in coda (interi). */
    public var appended: [Double] = []

    public let duration: Double
    public init(duration: Double) { self.duration = duration; end = duration }

    public static let speeds: [Double] = [0.25, 0.5, 1, 1.5, 2, 4]

    public var isEdited: Bool { self != VideoEdit(duration: duration) }

    /** I tratti del video originale che restano, in ordine. */
    public var segments: [(Double, Double)] {
        var out: [(Double, Double)] = []
        var t = start
        for c in cuts.sorted(by: { $0.start < $1.start }) where c.end > t && c.start < end {
            if c.start > t + 0.01 { out.append((t, min(c.start, end))) }
            t = max(t, c.end)
        }
        if end > t + 0.01 { out.append((t, end)) }
        return out
    }

    /** Durata finale (secondi), tenendo conto di pezzi tolti, velocità e video uniti. */
    public var finalDuration: Double {
        (segments.reduce(0) { $0 + $1.1 - $1.0 } + appended.reduce(0, +)) / speed
    }

    /** Toglie il pezzo tra a e b (fondendolo con quelli che tocca). */
    public mutating func cut(_ a: Double, _ b: Double) {
        var c = VideoCut(max(0, a), min(duration, b))
        guard c.end - c.start > 0.05 else { return }
        var rest: [VideoCut] = []
        for o in cuts {
            if o.end < c.start || o.start > c.end { rest.append(o) } else { c = VideoCut(min(o.start, c.start), max(o.end, c.end)) }
        }
        rest.append(c)
        cuts = rest.sorted { $0.start < $1.start }
    }

    public mutating func rotateRight() { rotation = (rotation + 90) % 360 }
}

/** Nome della copia modificata accanto all'originale: «IMG_1234 modificata.jpg», poi «IMG_1234 modificata 2.jpg»… */
public enum EditNaming {
    public static func copyName(for original: String, ext: String, exists: (String) -> Bool) -> String {
        var base = (original as NSString).deletingPathExtension
        let suffix = " " + L("modificata")
        if let r = base.range(of: suffix, options: .backwards) {
            let tail = base[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if tail.isEmpty || Int(tail) != nil { base = String(base[..<r.lowerBound]) }
        }
        var n = 1
        while true {
            let name = base + suffix + (n == 1 ? "" : " \(n)") + "." + ext
            if !exists(name) { return name }
            n += 1
        }
    }
}

/** Formato mm:ss (o h:mm:ss) per le durate dei video. */
public func formatDuration(_ s: Double) -> String {
    let t = max(0, Int(s.rounded()))
    return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
}
