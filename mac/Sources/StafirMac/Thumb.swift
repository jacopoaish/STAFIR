import SwiftUI
import StafirStore

/** Anteprima quadrata di una foto o video, caricata in sottofondo. */
struct Thumb: View {
    let item: MediaItem
    var size: CGFloat
    var selected = false
    @State private var image: CGImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Rectangle().fill(Color.gray.opacity(0.18))
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
            }
            HStack(spacing: 4) {
                if item.isFavorite { Image(systemName: "heart.fill").foregroundStyle(.white) }
                if item.isVideo {
                    Image(systemName: "play.fill").foregroundStyle(.white)
                    Text(Fmt.duration(item.durationMs)).foregroundStyle(.white)
                }
            }
            .font(.caption2.bold())
            .shadow(radius: 2)
            .padding(5)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(Color.accentColor, lineWidth: selected ? 3 : 0)
        )
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.accentColor)
                    .font(.title3)
                    .padding(4)
            }
        }
        .task(id: "\(item.id)-\(item.dateModified)-\(Int(size > 200 ? 800 : 400))") {
            let px = size > 200 ? 800 : ImageLoader.thumbPixel
            if let c = ImageLoader.shared.cached(item, maxPixel: px) { image = c; return }
            image = await ImageLoader.shared.load(item, maxPixel: px)
        }
    }
}

/** Ritaglio circolare di un volto (per l'elenco delle persone). */
struct FaceThumb: View {
    let mediaId: Int64?
    let box: [Double]
    let store: Store
    var size: CGFloat = 110
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Circle().fill(Color.gray.opacity(0.2))
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.4)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: mediaId) {
            guard let id = mediaId, box.count == 4, let m = try? store.media(id) else { return }
            guard let full = await ImageLoader.shared.load(m, maxPixel: 1024) else { return }
            let W = Double(full.width), H = Double(full.height)
            let cx = (box[0] + box[2]) / 2 * W, cy = (box[1] + box[3]) / 2 * H
            let side = max((box[2] - box[0]) * W, (box[3] - box[1]) * H) * 1.6
            let r = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
                .intersection(CGRect(x: 0, y: 0, width: W, height: H))
            image = full.cropping(to: r.integral) ?? full
        }
    }
}
