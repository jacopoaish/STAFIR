import Foundation
import AVFoundation
import CoreImage
import StafirKit

/**
 * Montaggio dei video con AVFoundation: i tratti tenuti vengono messi in fila in una composizione
 * (nessuna ricodifica finché non serve), poi velocità, rotazione e video uniti in coda.
 * Se ci sono solo tagli il salvataggio copia i dati così come sono (istantaneo, senza perdita).
 */
enum VideoComposer {
    struct Built {
        let composition: AVMutableComposition
        let videoComposition: AVMutableVideoComposition?
        /** Solo tagli (eventualmente senza audio): si può esportare senza ricodificare. */
        let passthrough: Bool
    }

    static func build(main: AVAsset, appended: [AVAsset], edit: VideoEdit) async throws -> Built {
        let comp = AVMutableComposition()
        guard let vTrack = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw EditError.export("video")
        }
        let aTrack = edit.mute ? nil : comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)

        struct Clip { let start: CMTime; let duration: CMTime; let transform: CGAffineTransform; let size: CGSize }
        var clips: [Clip] = []
        var cursor = CMTime.zero
        var anyAudio = false

        func insert(_ asset: AVAsset, ranges: [(Double, Double)]) async throws {
            guard let sv = try await asset.loadTracks(withMediaType: .video).first else { throw EditError.export(L("il file non contiene video")) }
            let sa = try await asset.loadTracks(withMediaType: .audio).first
            let (t, size) = try await sv.load(.preferredTransform, .naturalSize)
            let trackRange = try await sv.load(.timeRange)
            for (a, b) in ranges {
                let start = CMTime(seconds: a, preferredTimescale: 600)
                var end = CMTime(seconds: b, preferredTimescale: 600)
                if end > trackRange.end { end = trackRange.end }
                guard end > start else { continue }
                let r = CMTimeRange(start: start, end: end)
                try vTrack.insertTimeRange(r, of: sv, at: cursor)
                if let aTrack {
                    if let sa { try? aTrack.insertTimeRange(r, of: sa, at: cursor); anyAudio = true }
                    else { aTrack.insertEmptyTimeRange(CMTimeRange(start: cursor, duration: r.duration)) }
                }
                clips.append(Clip(start: cursor, duration: r.duration, transform: t, size: size))
                cursor = cursor + r.duration
            }
        }

        try await insert(main, ranges: edit.segments)
        for a in appended {
            let d = try await a.load(.duration).seconds
            try await insert(a, ranges: [(0, d)])
        }
        if let aTrack, !anyAudio { comp.removeTrack(aTrack) }

        let total = cursor
        if edit.speed != 1, total > .zero {
            comp.scaleTimeRange(CMTimeRange(start: .zero, duration: total), toDuration: CMTimeMultiplyByFloat64(total, multiplier: 1 / edit.speed))
        }

        let passthrough = edit.rotation == 0 && edit.speed == 1 && appended.isEmpty
        if passthrough {
            vTrack.preferredTransform = clips.first?.transform ?? .identity
            return Built(composition: comp, videoComposition: nil, passthrough: true)
        }

        // Dimensione del primo video (già dritto), poi la rotazione scelta
        func oriented(_ c: Clip) -> (CGAffineTransform, CGSize) {
            let r = CGRect(origin: .zero, size: c.size).applying(c.transform)
            return (c.transform.concatenating(CGAffineTransform(translationX: -r.minX, y: -r.minY)), CGSize(width: abs(r.width), height: abs(r.height)))
        }
        let base = clips.first.map { oriented($0).1 } ?? CGSize(width: 1920, height: 1080)
        let rot = edit.rotation % 360
        let render = rot % 180 == 0 ? base : CGSize(width: base.height, height: base.width)
        let userRotation: CGAffineTransform
        switch rot {
        case 90: userRotation = CGAffineTransform(rotationAngle: .pi / 2).concatenating(CGAffineTransform(translationX: base.height, y: 0))
        case 180: userRotation = CGAffineTransform(rotationAngle: .pi).concatenating(CGAffineTransform(translationX: base.width, y: base.height))
        case 270: userRotation = CGAffineTransform(rotationAngle: -.pi / 2).concatenating(CGAffineTransform(translationX: 0, y: base.width))
        default: userRotation = .identity
        }

        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: vTrack)
        for c in clips {
            let (t0, o) = oriented(c)
            let k = min(base.width / max(o.width, 1), base.height / max(o.height, 1))
            let fit = t0.concatenating(CGAffineTransform(scaleX: k, y: k))
                .concatenating(CGAffineTransform(translationX: (base.width - o.width * k) / 2, y: (base.height - o.height * k) / 2))
            layer.setTransform(fit.concatenating(userRotation), at: CMTimeMultiplyByFloat64(c.start, multiplier: 1 / edit.speed))
        }
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: comp.duration)
        instruction.layerInstructions = [layer]
        let vc = AVMutableVideoComposition()
        vc.instructions = [instruction]
        vc.renderSize = CGSize(width: (render.width / 2).rounded() * 2, height: (render.height / 2).rounded() * 2)
        let fps = (try? await main.loadTracks(withMediaType: .video).first?.load(.nominalFrameRate)) ?? 30
        vc.frameDuration = CMTime(value: 1, timescale: CMTimeScale(min(max(fps.rounded(), 24), 60)))
        return Built(composition: comp, videoComposition: vc, passthrough: false)
    }

    /** Elemento da riprodurre per l'anteprima del risultato. */
    static func playerItem(_ b: Built) -> AVPlayerItem {
        let item = AVPlayerItem(asset: b.composition)
        item.videoComposition = b.videoComposition
        item.audioTimePitchAlgorithm = .spectral
        return item
    }

    /** Esporta il risultato (HEVC con il codificatore hardware, oppure copia diretta se ci sono solo tagli). */
    static func export(_ b: Built, metadataFrom main: AVAsset, to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let preset = b.passthrough ? AVAssetExportPresetPassthrough : AVAssetExportPresetHEVCHighestQuality
        guard let s = AVAssetExportSession(asset: b.composition, presetName: preset) ?? AVAssetExportSession(asset: b.composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw EditError.export(L("formato non supportato"))
        }
        let types = s.supportedFileTypes
        s.outputFileType = url.pathExtension.lowercased() == "mov" || !types.contains(.mp4) ? .mov : .mp4
        s.outputURL = url
        s.videoComposition = b.videoComposition
        s.audioTimePitchAlgorithm = .spectral
        s.shouldOptimizeForNetworkUse = true
        if let md = try? await main.load(.metadata) { s.metadata = md }
        let box = SessionBox(s)
        let poll = Task.detached {
            while !Task.isCancelled {
                progress(Double(box.session.progress))
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            box.session.exportAsynchronously { c.resume() }
        }
        poll.cancel()
        if s.status != .completed {
            throw EditError.export(s.error?.localizedDescription ?? "\(s.status.rawValue)")
        }
        progress(1)
    }

    private final class SessionBox: @unchecked Sendable {
        let session: AVAssetExportSession
        init(_ s: AVAssetExportSession) { session = s }
    }

    /** Fotogrammi per la striscia del montaggio. */
    static func frames(_ asset: AVAsset, count: Int, height: Int) async -> [CGImage] {
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: height * 3, height: height)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let d = (try? await asset.load(.duration).seconds) ?? 0
        guard d > 0 else { return [] }
        var out: [CGImage] = []
        for i in 0..<count {
            let t = CMTime(seconds: d * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
            if let img = try? gen.copyCGImage(at: t, actualTime: nil) { out.append(img) }
        }
        return out
    }
}
