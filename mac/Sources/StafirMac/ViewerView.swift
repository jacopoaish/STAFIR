import SwiftUI
import AVKit
import AppKit
import StafirKit
import StafirStore

/** Visualizzatore a tutto schermo, con frecce per scorrere e pannello informazioni. */
struct ViewerView: View {
    @EnvironmentObject var model: AppModel
    let index: Int
    @State private var image: CGImage?
    @State private var player: AVPlayer?
    @State private var showInfo = true
    @State private var zoom: CGFloat = 1

    var item: MediaItem? { model.items.indices.contains(index) ? model.items[index] : nil }

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Color.black
                if let item {
                    if item.isVideo, let player {
                        VideoPlayer(player: player)
                    } else if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit().scaleEffect(zoom)
                            .gesture(MagnificationGesture().onChanged { zoom = max(1, min($0, 6)) })
                            .onTapGesture(count: 2) { zoom = zoom > 1 ? 1 : 2.5 }
                    } else {
                        ProgressView().controlSize(.large)
                    }
                }
                HStack {
                    navButton("chevron.left", enabled: index > 0) { go(-1) }
                    Spacer()
                    navButton("chevron.right", enabled: index + 1 < model.items.count) { go(1) }
                }
                .padding(.horizontal, 12)
                VStack {
                    HStack {
                        Button { close() } label: { Label(L("Chiudi"), systemImage: "xmark") }
                            .keyboardShortcut(.cancelAction)
                        Spacer()
                        if let item {
                            Button { model.selection = [item.id]; model.performOnSelection(item.isFavorite ? .unfavorite : .favorite) } label: {
                                Image(systemName: item.isFavorite ? "heart.fill" : "heart")
                            }.help(item.isFavorite ? L("Togli dai preferiti") : L("Aggiungi ai preferiti"))
                            Button { model.selection = [item.id]; model.performOnSelection(.share) } label: { Image(systemName: "square.and.arrow.up") }
                                .help(L("Condividi"))
                            Button { model.edit(item) } label: { Label(L("Modifica"), systemImage: item.isVideo ? "film" : "slider.horizontal.3") }
                                .keyboardShortcut("e", modifiers: .command).help(item.isVideo ? L("Monta il video…") : L("Modifica…"))
                        }
                        Button { showInfo.toggle() } label: { Image(systemName: "info.circle") }.help(L("Informazioni"))
                            .keyboardShortcut("i", modifiers: .command)
                    }
                    .padding(10)
                    .background(.ultraThinMaterial.opacity(0.8))
                    Spacer()
                }
            }
            if showInfo, let item { InfoPanel(item: item).frame(width: 300) }
        }
        .focusable()
        .onKeyPress(.leftArrow) { go(-1); return .handled }
        .onKeyPress(.rightArrow) { go(1); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
        .task(id: item?.id) { await load() }
        .onDisappear { player?.pause() }
    }

    func navButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                .padding(12).background(Circle().fill(.black.opacity(0.35)))
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0).disabled(!enabled)
    }

    func go(_ d: Int) {
        let n = index + d
        guard model.items.indices.contains(n) else { return }
        player?.pause()
        model.viewerIndex = n
    }

    func close() { player?.pause(); model.viewerIndex = nil }

    /** Pixel che servono per riempire lo schermo (Retina compreso). */
    static var screenPixel: Int {
        let f = NSScreen.main?.frame.size ?? CGSize(width: 1728, height: 1117)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        return min(Int(max(f.width, f.height) * scale), 4096)
    }

    func load() async {
        guard let item else { return }
        // Subito l'immagine migliore già in memoria (l'anteprima della griglia), poi quella a piena risoluzione.
        image = ImageLoader.shared.bestCached(item)
        zoom = 1
        player?.pause(); player = nil
        if item.isVideo {
            if image == nil { image = await ImageLoader.shared.load(item, maxPixel: ImageLoader.thumbPixel) }
            if let pi = await ImageLoader.shared.playerItem(item) { player = AVPlayer(playerItem: pi); player?.play() }
        } else {
            if image == nil { image = await ImageLoader.shared.load(item, maxPixel: ImageLoader.thumbPixel) }
            if let big = await ImageLoader.shared.load(item, maxPixel: Self.screenPixel), model.viewerIndex == index { image = big }
        }
        // Prepara la foto precedente e la successiva: le frecce sono istantanee.
        for d in [1, -1, 2] {
            let n = index + d
            if model.items.indices.contains(n), !model.items[n].isVideo {
                ImageLoader.shared.request(model.items[n], maxPixel: Self.screenPixel, big: true) { _ in }
            }
        }
    }
}

/** Data, luogo, persone, cosa c'è nella foto e il testo letto. */
struct InfoPanel: View {
    @EnvironmentObject var model: AppModel
    let item: MediaItem
    @State private var labels: [LabelScore] = []
    @State private var text: String? = nil
    @State private var names: [String] = []
    @State private var place: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(item.name).font(.headline).textSelection(.enabled)
                info("calendar", Fmt.date(item.dateTaken))
                if let place { info("mappin.and.ellipse", place) }
                if item.width > 0 { info("aspectratio", "\(item.width) × \(item.height)" + (item.isVideo ? " · \(Fmt.duration(item.durationMs))" : "")) }
                info("tray", L("Da %@", item.source.localized))
                if !names.isEmpty { info("person.2", names.joined(separator: ", ")) }
                if !labels.isEmpty {
                    Text(L("Nella foto")).font(.subheadline.bold())
                    FlowLayout(spacing: 6) {
                        ForEach(labels.prefix(14), id: \.label) { l in
                            Text(Vocabulary.localizedLabel(l.label)).font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        }
                    }
                }
                if let t = text, !t.isEmpty {
                    Text(L("Testo letto")).font(.subheadline.bold())
                    Text(t).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                }
                if item.analysisVersion < Analyzer.version {
                    Label(L("Non ancora analizzata"), systemImage: "hourglass").foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background)
        .task(id: item.id) {
            let fresh = (try? model.store.media(item.id)) ?? item
            labels = ((try? model.store.labels(item.id)) ?? []).filter { !$0.label.hasSuffix("_ocr") && $0.confidence >= 0.3 }
            text = try? model.store.ocrText(item.id)
            let faces = (try? model.store.faces(media: item.id)) ?? []
            let pids = Set(faces.compactMap(\.personId))
            names = model.people.filter { pids.contains($0.id) && $0.name != nil }.map(\.displayName)
            place = [fresh.city, fresh.region, fresh.country].compactMap { $0 }.joined(separator: ", ").nilIfEmpty
        }
    }

    func info(_ icon: String, _ s: String) -> some View {
        Label { Text(s).textSelection(.enabled) } icon: { Image(systemName: icon).foregroundStyle(.secondary) }
    }
}

extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

/** Disposizione a capo automatico (etichette). */
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
        return CGSize(width: maxW, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}
