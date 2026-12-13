import Foundation
import CoreImage
import Metal
import Vision
import ImageIO
import UniformTypeIdentifiers
import StafirKit

/**
 * Fotoritocco sulla GPU (Core Image su Metal): la stessa catena serve per l'anteprima (immagine
 * grande quanto lo schermo, pochi millisecondi) e per il salvataggio a piena risoluzione.
 * Ordine: miglioramento automatico → geometria (ruota, specchia, raddrizza, ritaglia) → correzioni di
 * sfocatura e mosso → luce e colore → filtri → effetti sul soggetto.
 */
final class PhotoRenderer: @unchecked Sendable {
    static let shared = PhotoRenderer()
    let context: CIContext

    init() {
        if let dev = MTLCreateSystemDefaultDevice() {
            context = CIContext(mtlDevice: dev, options: [.name: "Stafir", .highQualityDownsample: true])
        } else {
            context = CIContext(options: [.useSoftwareRenderer: false])
        }
    }

    // MARK: Caricamento

    /** L'immagine ridotta per l'anteprima (orientamento EXIF già applicato). */
    static func loadPreview(_ url: URL, maxPixel: Int) -> CIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                  kCGImageSourceThumbnailMaxPixelSize: maxPixel, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, o as CFDictionary) else { return nil }
        return CIImage(cgImage: cg)
    }

    /** L'immagine intera (orientamento EXIF già applicato). */
    static func loadFull(_ url: URL) -> CIImage? {
        CIImage(contentsOf: url, options: [.applyOrientationProperty: true])
    }

    // MARK: Miglioramento automatico e soggetto

    /** Le correzioni che Core Image calcola guardando la foto (luce, colore, ombre; niente occhi rossi né ritaglio). */
    static func autoFilters(for img: CIImage) -> [CIFilter] {
        img.autoAdjustmentFilters(options: [.redEye: false, .crop: false, .level: false])
    }

    /** Maschera del soggetto (1 = soggetto, 0 = sfondo), grande quanto l'immagine data. Usa il Neural Engine sui Mac veri. */
    func subjectMask(for img: CIImage) -> CIImage? {
        guard let cg = context.createCGImage(img, from: img.extent) else { return nil }
        let req = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([req])
            guard let obs = req.results?.first, !obs.allInstances.isEmpty else { return nil }
            let buf = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
            var mask = CIImage(cvPixelBuffer: buf)
            let sx = img.extent.width / mask.extent.width, sy = img.extent.height / mask.extent.height
            if abs(sx - 1) > 0.001 || abs(sy - 1) > 0.001 { mask = mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy)) }
            return mask.transformed(by: CGAffineTransform(translationX: img.extent.minX - mask.extent.minX, y: img.extent.minY - mask.extent.minY))
        } catch {
            return nil
        }
    }

    // MARK: Catena

    /** Applica le modifiche. mask è nelle coordinate dell'immagine d'ingresso (prima della geometria). */
    func apply(_ e: PhotoEdit, to input: CIImage, auto: [CIFilter]? = nil, mask: CIImage? = nil, crop: Bool = true) -> CIImage {
        var img = input
        if e.auto, let auto {
            for f in auto { f.setValue(img, forKey: kCIInputImageKey); img = f.outputImage ?? img }
        }
        img = geometry(e, img, crop: crop)
        let scale = max(0.2, min(img.extent.width, img.extent.height) / 1500)
        img = colors(e.total, img, scale: scale)
        if e.subject != .none, let mask {
            let m = geometry(e, mask, crop: crop)
            img = subjectEffect(e, img, mask: m, scale: scale)
        }
        return img
    }

    /** Ruota, specchia, raddrizza e ritaglia. Il risultato parte sempre dall'origine (0, 0). */
    func geometry(_ e: PhotoEdit, _ input: CIImage, crop: Bool = true) -> CIImage {
        var img = input
        var t = CGAffineTransform.identity
        if e.flipH { t = t.scaledBy(x: -1, y: 1) }
        if e.rotation % 360 != 0 { t = CGAffineTransform(rotationAngle: -CGFloat(e.rotation) * .pi / 180).concatenating(t) }
        if e.flipH || e.rotation % 360 != 0 { img = img.transformed(by: t) }
        img = toOrigin(img)
        if abs(e.straighten) > 0.01 {
            let ext = img.extent
            img = img.applyingFilter("CIStraightenFilter", parameters: [kCIInputAngleKey: -e.straighten * .pi / 180]).cropped(to: ext)
        }
        if crop && !e.crop.isFull {
            let x = img.extent
            let r = CGRect(x: x.minX + e.crop.left * x.width, y: x.minY + (1 - e.crop.bottom) * x.height,
                           width: e.crop.width * x.width, height: e.crop.height * x.height).integral.intersection(x)
            img = toOrigin(img.cropped(to: r))
        }
        return img
    }

    private func toOrigin(_ img: CIImage) -> CIImage {
        let x = img.extent
        if x.minX == 0 && x.minY == 0 { return img }
        return img.transformed(by: CGAffineTransform(translationX: -x.minX, y: -x.minY))
    }

    /** Correzioni, luce, colore e filtri. scale adegua i raggi alla risoluzione (anteprima e salvataggio uguali). */
    func colors(_ a: Adjustments, _ input: CIImage, scale: CGFloat) -> CIImage {
        if a.isIdentity { return input }
        let ext = input.extent
        var img = input

        // 1) sfocatura: maschera di contrasto su due raggi
        if a.deblur > 0 {
            img = img.clampedToExtent()
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 3.5 * scale, kCIInputIntensityKey: 1.4 * a.deblur])
                .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 1.2 * scale, kCIInputIntensityKey: 0.8 * a.deblur])
                .cropped(to: ext)
        }
        // 2) mosso: si toglie una parte della sfocatura lungo la direzione del movimento (maschera di contrasto direzionale)
        if a.motion > 0 {
            let k = 1.6 * a.motion
            let blurred = img.clampedToExtent()
                .applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: (4 + 10 * a.motion) * scale,
                                                              kCIInputAngleKey: a.motionAngle * .pi / 180])
                .cropped(to: ext)
            let boosted = img.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 1 + k, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 + k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
            let minus = blurred.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: -k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: -k, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: -k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0)])
            img = minus.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: boosted])
                .applyingFilter("CIColorClamp").cropped(to: ext)
        }
        // 3) esposizione
        if a.exposure != 0 { img = img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: a.exposure * 1.6]) }
        // 4) luci e ombre (operatore locale di Apple) + curva per sbiadito
        if a.highlights != 0 || a.shadows != 0 {
            img = img.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": 1 + min(0, a.highlights) * 0.8, "inputShadowAmount": a.shadows * 0.9,
                kCIInputRadiusKey: 8 * scale])
            if a.highlights > 0 {
                img = img.applyingFilter("CIToneCurve", parameters: [
                    "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 0.25, y: 0.25),
                    "inputPoint2": CIVector(x: 0.5, y: 0.5 + a.highlights * 0.03), "inputPoint3": CIVector(x: 0.75, y: 0.75 + a.highlights * 0.1),
                    "inputPoint4": CIVector(x: 1, y: 1)])
            }
        }
        if a.fade != 0 {
            let f = max(0, a.fade)
            img = img.applyingFilter("CIToneCurve", parameters: [
                "inputPoint0": CIVector(x: 0, y: f * 0.2), "inputPoint1": CIVector(x: 0.25, y: 0.25 + f * 0.08),
                "inputPoint2": CIVector(x: 0.5, y: 0.5 + f * 0.02), "inputPoint3": CIVector(x: 0.75, y: 0.75 - f * 0.03),
                "inputPoint4": CIVector(x: 1, y: 1 - f * 0.08)])
        }
        // 5) luminosità, contrasto, saturazione (e bianco e nero)
        let sat = max(0, (1 + a.saturation) * (1 - a.mono))
        if a.brightness != 0 || a.contrast != 0 || sat != 1 {
            img = img.applyingFilter("CIColorControls", parameters: [
                kCIInputBrightnessKey: a.brightness * 0.22, kCIInputContrastKey: 1 + a.contrast * 0.45, kCIInputSaturationKey: sat])
        }
        if a.vibrance != 0 && a.mono < 1 { img = img.applyingFilter("CIVibrance", parameters: ["inputAmount": a.vibrance]) }
        // 6) calore e tinta
        if a.warmth != 0 || a.tint != 0 {
            img = img.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500, y: 0),
                "inputTargetNeutral": CIVector(x: 6500 - a.warmth * 3000, y: a.tint * 60)])
        }
        if a.sepia > 0 { img = img.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: a.sepia]) }
        // 7) nitidezza (negativa = più morbida)
        if a.sharpness > 0 {
            img = img.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: a.sharpness * 1.2, kCIInputRadiusKey: 1.6 * scale])
        } else if a.sharpness < 0 {
            img = img.clampedToExtent().applyingGaussianBlur(sigma: -a.sharpness * 4 * scale).cropped(to: ext)
        }
        // 8) vignettatura (negativa = bordi più chiari)
        if a.vignette != 0 {
            img = img.applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: CIVector(x: ext.midX, y: ext.midY), kCIInputRadiusKey: max(ext.width, ext.height) * 0.62,
                kCIInputIntensityKey: a.vignette, "inputFalloff": 0.6])
        }
        return img.cropped(to: ext)
    }

    /** Sfondo sfocato, colore solo sul soggetto, sfondo bianco o trasparente. */
    func subjectEffect(_ e: PhotoEdit, _ img: CIImage, mask: CIImage, scale: CGFloat) -> CIImage {
        let ext = img.extent
        let k = e.subjectStrength
        let soft = mask.clampedToExtent().applyingGaussianBlur(sigma: 1.5 * scale).cropped(to: ext)
        let background: CIImage
        switch e.subject {
        case .none: return img
        case .blurBackground:
            background = img.clampedToExtent().applyingGaussianBlur(sigma: (4 + 26 * k) * scale).cropped(to: ext)
        case .colorPop:
            let gray = img.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
            background = img.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: gray, kCIInputTimeKey: 0.3 + 0.7 * k])
        case .whiteBackground:
            background = CIImage(color: .white).cropped(to: ext)
        case .transparentBackground:
            background = CIImage(color: .clear).cropped(to: ext)
        }
        return img.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: background, kCIInputMaskImageKey: soft]).cropped(to: ext)
    }

    // MARK: Uscita

    func cgImage(_ img: CIImage) -> CGImage? {
        context.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3))
    }

    /**
     * Salva l'immagine modificata a piena risoluzione in dest, copiando i metadati dell'originale
     * (data, posizione, fotocamera) e azzerando l'orientamento, perché i pixel sono già dritti.
     */
    func write(_ img: CIImage, to dest: URL, type: UTType, metadataFrom original: URL?) throws {
        let alpha = type == .png
        guard let cg = context.createCGImage(img, from: img.extent, format: alpha ? .RGBA8 : .RGBA8,
                                             colorSpace: CGColorSpace(name: CGColorSpace.displayP3)) else { throw EditError.render }
        var props: [CFString: Any] = [:]
        if let original, let src = CGImageSourceCreateWithURL(original as CFURL, nil),
           let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            props = p
        }
        props[kCGImagePropertyOrientation] = 1
        props[kCGImagePropertyPixelWidth] = cg.width
        props[kCGImagePropertyPixelHeight] = cg.height
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            tiff[kCGImagePropertyTIFFSoftware] = "Stafir"
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = cg.width
            exif[kCGImagePropertyExifPixelYDimension] = cg.height
            props[kCGImagePropertyExifDictionary] = exif
        }
        props.removeValue(forKey: kCGImagePropertyMakerAppleDictionary)
        if !alpha { props[kCGImageDestinationLossyCompressionQuality] = 0.92 }
        guard let d = CGImageDestinationCreateWithURL(dest as CFURL, type.identifier as CFString, 1, nil) else { throw EditError.write }
        CGImageDestinationAddImage(d, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw EditError.write }
    }
}

enum EditError: Error, LocalizedError {
    case render, write, source, export(String)
    var errorDescription: String? {
        switch self {
        case .render: return L("Non sono riuscito a elaborare la foto")
        case .write: return L("Non sono riuscito a salvare il file")
        case .source: return L("Non trovo il file originale")
        case .export(let s): return L("Esportazione del video non riuscita: %@", s)
        }
    }
}
