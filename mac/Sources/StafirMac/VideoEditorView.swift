import SwiftUI
import AVKit
import AVFoundation
import StafirKit
import StafirStore

/** Stato del montaggio: video principale, tagli, velocità, rotazione, video uniti, anteprima del risultato. */
@MainActor
final class VideoEditorModel: ObservableObject {
    let item: MediaItem
    @Published var edit = VideoEdit(duration: 0) { didSet { if edit != oldValue && showResult { rebuildPreview() } } }
    @Published private(set) var frames: [CGImage] = []
    @Published private(set) var loading = true
    @Published var position: Double = 0
    @Published var markIn: Double? = nil
    @Published var showResult = false { didSet { if showResult != oldValue { showResult ? rebuildPreview() : showOriginal() } } }
    @Published var saving = false
    @Published var progress: Double = 0
    @Published private(set) var appendedNames: [String] = []
    let player = AVPlayer()
    private(set) var main: AVAsset?
    private var originalItem: AVPlayerItem?
    private(set) var appended: [AVAsset] = []
    private var undoStack: [VideoEdit] = []
    private var timeObserver: Any?
    private var rebuildTask: Task<Void, Never>?

    init(item: MediaItem) { self.item = item }

    func load() async {
        guard let pi = await ImageLoader.shared.playerItem(item) else { loading = false; return }
        let asset = pi.asset
        main = asset
        originalItem = pi
        let d = (try? await asset.load(.duration).seconds) ?? Double(item.durationMs) / 1000
        edit = VideoEdit(duration: d)
        player.replaceCurrentItem(with: pi)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { if let self, !self.showResult { self.position = t.seconds } }
        }
        loading = false
        frames = await VideoComposer.frames(asset, count: 14, height: 70)
    }

    func teardown() {
        player.pause()
        if let o = timeObserver { player.removeTimeObserver(o); timeObserver = nil }
    }

    func seek(_ t: Double) {
        position = min(max(0, t), edit.duration)
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func change(_ f: (inout VideoEdit) -> Void) {
        undoStack.append(edit)
        f(&edit)
    }
    var canUndo: Bool { !undoStack.isEmpty }
    func undo() { if let e = undoStack.popLast() { edit = e } }

    func setStart() { change { $0.start = min(position, $0.end - 0.1) } }
    func setEnd() { change { $0.end = max(position, $0.start + 0.1) } }
    /** Primo clic: inizio del pezzo da togliere; secondo clic: fine (il pezzo sparisce). */
    func cutMark() {
        if let a = markIn { change { $0.cut(a, position) }; markIn = nil } else { markIn = position }
    }
    func removeCut(_ c: VideoCut) { change { $0.cuts.removeAll { $0 == c } } }

    func appendVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .video, .mpeg4Movie, .quickTimeMovie]
        panel.allowsMultipleSelection = true
        panel.prompt = L("Unisci")
        guard panel.runModal() == .OK else { return }
        Task {
            for u in panel.urls {
                let a = AVURLAsset(url: u)
                let d = (try? await a.load(.duration).seconds) ?? 0
                guard d > 0 else { continue }
                appended.append(a); appendedNames.append(u.lastPathComponent)
                change { $0.appended.append(d) }
            }
        }
    }

    func removeAppended(_ i: Int) {
        guard appended.indices.contains(i) else { return }
        appended.remove(at: i); appendedNames.remove(at: i)
        change { $0.appended.remove(at: i) }
    }

    private func showOriginal() {
        rebuildTask?.cancel()
        if let o = originalItem { player.replaceCurrentItem(with: o); seek(position) }
    }

    /** Ricostruisce l'anteprima del risultato (dopo una breve pausa, così i cambi rapidi non la rifanno ogni volta). */
    func rebuildPreview() {
        rebuildTask?.cancel()
        guard let main else { return }
        let e = edit, extra = appended
        rebuildTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, let b = try? await VideoComposer.build(main: main, appended: extra, edit: e), !Task.isCancelled else { return }
            player.replaceCurrentItem(with: VideoComposer.playerItem(b))
            player.play()
        }
    }
}

struct VideoEditorView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var ed: VideoEditorModel
    @State private var askExit = false
    @State private var error: String?

    init(item: MediaItem) { _ed = StateObject(wrappedValue: VideoEditorModel(item: item)) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                Color.black
                if ed.loading { ProgressView().controlSize(.large) }
                else { PlayerView(player: ed.player) }
                if ed.saving {
                    VStack(spacing: 10) {
                        ProgressView(value: ed.progress).frame(width: 260)
                        Text(L("Salvataggio del video… %@%", String(Int(ed.progress * 100)))).foregroundStyle(.white)
                    }
                    .padding(20).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            controls.padding(14)
        }
        .background(.background)
        .task { await ed.load() }
        .onDisappear { ed.teardown() }
        .confirmationDialog(L("Uscire senza salvare?"), isPresented: $askExit) {
            Button(L("Esci senza salvare"), role: .destructive) { model.editing = nil }
            Button(L("Continua a modificare"), role: .cancel) {}
        } message: { Text(L("Le modifiche andranno perse. Il video originale resta comunque com'era.")) }
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(L("Annulla")) { close() }.keyboardShortcut(.cancelAction)
            Button { ed.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z", modifiers: .command).disabled(!ed.canUndo).help(L("Annulla l'ultima modifica"))
            Spacer()
            VStack(spacing: 1) {
                Text(L("Modifica il video")).font(.headline)
                Text(ed.item.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Toggle(L("Anteprima del risultato"), isOn: $ed.showResult).toggleStyle(.switch).disabled(ed.loading)
            Button(L("Ripristina")) { ed.change { $0 = VideoEdit(duration: $0.duration) }; ed.markIn = nil }.disabled(!ed.edit.isEdited)
            Button(L("Salva come nuovo video")) { save() }
                .keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent)
                .disabled(!ed.edit.isEdited || ed.saving || ed.edit.segments.isEmpty)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Timeline(ed: ed).frame(height: 70).disabled(ed.showResult)
            HStack {
                Text("\(formatDuration(ed.position)) · " + L("tratto %@ – %@", formatDuration(ed.edit.start), formatDuration(ed.edit.end)))
                    .font(.callout.monospacedDigit())
                Spacer()
                Text(L("Durata finale %@", formatDuration(ed.edit.finalDuration))).font(.callout.monospacedDigit().bold()).foregroundStyle(Color.accentColor)
            }
            HStack(spacing: 8) {
                Button { ed.setStart() } label: { Label(L("Inizio qui"), systemImage: "arrow.right.to.line") }.keyboardShortcut("i", modifiers: [])
                Button { ed.setEnd() } label: { Label(L("Fine qui"), systemImage: "arrow.left.to.line") }.keyboardShortcut("o", modifiers: [])
                Button { ed.cutMark() } label: {
                    Label(ed.markIn == nil ? L("Togli da qui…") : L("…fino a qui"), systemImage: "scissors")
                }
                .keyboardShortcut("x", modifiers: [])
                .tint(ed.markIn == nil ? nil : Color.red)
                Divider().frame(height: 20)
                Button { ed.change { $0.rotateRight() } } label: { Label(L("Ruota"), systemImage: "rotate.right") }
                Toggle(L("Senza audio"), isOn: Binding(get: { ed.edit.mute }, set: { v in ed.change { $0.mute = v } })).toggleStyle(.checkbox)
                Divider().frame(height: 20)
                Text(L("Velocità"))
                Picker("", selection: Binding(get: { ed.edit.speed }, set: { v in ed.change { $0.speed = v } })) {
                    ForEach(VideoEdit.speeds, id: \.self) { s in Text(s == 1 ? "1×" : String(format: "%g×", s)).tag(s) }
                }
                .labelsHidden().frame(width: 80)
                Spacer()
                Button { ed.appendVideo() } label: { Label(L("Unisci un altro video…"), systemImage: "film.stack") }
            }
            .buttonStyle(.bordered).disabled(ed.showResult || ed.loading)
            if !ed.edit.cuts.isEmpty || !ed.appendedNames.isEmpty || ed.edit.rotation != 0 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if ed.edit.rotation != 0 { chip(L("Ruotato di %@°", String(ed.edit.rotation)), nil) }
                        ForEach(ed.edit.cuts, id: \.self) { c in
                            chip(L("Tolto %@–%@", formatDuration(c.start), formatDuration(c.end))) { ed.removeCut(c) }
                        }
                        ForEach(ed.appendedNames.indices, id: \.self) { i in
                            chip("+ " + ed.appendedNames[i]) { ed.removeAppended(i) }
                        }
                    }
                }
            }
            Text(L("Tasti: spazio riproduce, I inizio, O fine, X toglie un pezzo (due volte), ⌘Z annulla."))
                .font(.caption).foregroundStyle(.tertiary)
        }
    }

    private func chip(_ text: String, _ remove: (() -> Void)?) -> some View {
        HStack(spacing: 4) {
            Text(text).font(.caption)
            if let remove { Button(action: remove) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain) }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.secondary.opacity(0.15), in: Capsule())
    }

    private func close() {
        if ed.edit.isEdited && !ed.saving { askExit = true } else { ed.teardown(); model.editing = nil }
    }

    private func save() {
        guard let main = ed.main else { return }
        ed.saving = true; ed.player.pause()
        let item = ed.item, edit = ed.edit, extra = ed.appended
        Task {
            do {
                let r = try await EditSaver.saveVideo(item, main: main, appended: extra, edit: edit, store: model.store) { p in
                    Task { @MainActor in ed.progress = p }
                }
                ed.teardown()
                model.editSaved(r.item)
            } catch {
                self.error = error.localizedDescription
            }
            ed.saving = false
        }
    }
}

/** Striscia di fotogrammi: parti tolte in grigio, maniglie di inizio/fine, testina; clic o trascinamento per spostarsi. */
private struct Timeline: View {
    @ObservedObject var ed: VideoEditorModel

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let d = max(ed.edit.duration, 0.001)
            func x(_ t: Double) -> CGFloat { CGFloat(t / d) * w }
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(ed.frames.indices, id: \.self) { i in
                        Image(decorative: ed.frames[i], scale: 1).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: w / CGFloat(max(ed.frames.count, 1)), height: h).clipped()
                    }
                }
                .frame(width: w, height: h).background(Color.black.opacity(0.6))
                // fuori dal tratto
                Rectangle().fill(Color.black.opacity(0.65)).frame(width: x(ed.edit.start), height: h)
                Rectangle().fill(Color.black.opacity(0.65)).frame(width: max(0, w - x(ed.edit.end)), height: h).offset(x: x(ed.edit.end))
                // pezzi tolti
                ForEach(ed.edit.cuts, id: \.self) { c in
                    Rectangle().fill(Color.red.opacity(0.45)).frame(width: max(2, x(c.end) - x(c.start)), height: h).offset(x: x(c.start))
                }
                if let m = ed.markIn {
                    Rectangle().fill(Color.red).frame(width: 2, height: h).offset(x: x(m) - 1)
                }
                // tratto tenuto
                Rectangle().stroke(Color.yellow, lineWidth: 3).frame(width: max(2, x(ed.edit.end) - x(ed.edit.start)), height: h).offset(x: x(ed.edit.start))
                // testina
                Rectangle().fill(Color.white).frame(width: 2, height: h + 8).offset(x: x(ed.position) - 1, y: -4).shadow(radius: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in ed.seek(Double(g.location.x / w) * d) })
        }
    }
}

/** Il lettore di AVKit (con i comandi di sistema e la barra spaziatrice). */
private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .floating
        v.showsFullScreenToggleButton = false
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) { if v.player !== player { v.player = player } }
}
