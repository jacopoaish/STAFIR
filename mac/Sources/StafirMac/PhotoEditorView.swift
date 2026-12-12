import SwiftUI
import CoreImage
import StafirKit
import StafirStore

/** Stato del fotoritocco: modifiche, anteprima resa sulla GPU fuori dal thread principale, annulla. */
@MainActor
final class PhotoEditorModel: ObservableObject {
    let item: MediaItem
    @Published var edit = PhotoEdit() { didSet { if edit != oldValue { scheduleRender() } } }
    @Published private(set) var preview: CGImage?
    @Published private(set) var original: CGImage?
    @Published private(set) var filterThumbs: [PhotoFilter: CGImage] = [:]
    @Published private(set) var loading = true
    @Published private(set) var maskState: MaskState = .none
    @Published var cropping = false { didSet { if cropping != oldValue { scheduleRender() } } }
    @Published var cropAspect: Double? = nil
    @Published var comparing = false
    @Published private(set) var renderMs: Double = 0
    @Published var saving = false
    /** Dimensioni (in pixel dell'anteprima) dell'immagine raddrizzata, prima del ritaglio. */
    @Published private(set) var geometrySize = CGSize(width: 1, height: 1)

    enum MaskState { case none, working, ready, unavailable }

    private var source: CIImage?
    private var auto: [CIFilter]?
    private(set) var mask: CIImage?
    private var undoStack: [PhotoEdit] = []
    private var lastPushed = PhotoEdit()
    private var generation = 0
    private var rendering = false
    private var dirty = false
    private static let queue = DispatchQueue(label: "stafir.editor.render", qos: .userInteractive)

    init(item: MediaItem) { self.item = item }

    func load(maxPixel: Int) async {
        guard let url = await ImageLoader.shared.fileURL(item) else { loading = false; return }
        let r = PhotoRenderer.shared
        let loaded: (CIImage, CGImage?, [CIFilter])? = await Task.detached(priority: .userInitiated) {
            guard let img = PhotoRenderer.loadPreview(url, maxPixel: maxPixel) else { return nil }
            return (img, r.cgImage(img), PhotoRenderer.autoFilters(for: img))
        }.value
        guard let l = loaded else { loading = false; return }
        let img = l.0
        source = img; auto = l.2; original = l.1; preview = l.1
        geometrySize = img.extent.size
        loading = false
        scheduleRender()
        Task.detached(priority: .utility) { [weak self] in
            let small = img.transformed(by: CGAffineTransform(scaleX: 160 / max(img.extent.width, img.extent.height), y: 160 / max(img.extent.width, img.extent.height)))
            var thumbs: [PhotoFilter: CGImage] = [:]
            for f in PhotoFilter.allCases {
                var e = PhotoEdit(); e.filter = f
                if let cg = r.cgImage(r.apply(e, to: small)) { thumbs[f] = cg }
            }
            await MainActor.run { self?.filterThumbs = thumbs }
        }
    }

    /** Calcola la maschera del soggetto la prima volta che serve. */
    func ensureMask() {
        guard maskState == .none, let src = source else { return }
        maskState = .working
        Task.detached(priority: .userInitiated) { [weak self] in
            let m = PhotoRenderer.shared.subjectMask(for: src)
            await MainActor.run {
                guard let self else { return }
                self.mask = m
                self.maskState = m == nil ? .unavailable : .ready
                self.scheduleRender()
            }
        }
    }

    /** Una sola resa alla volta; se nel frattempo cambia qualcosa si rifà subito con l'ultimo stato. */
    func scheduleRender() {
        guard let src = source else { return }
        if rendering { dirty = true; return }
        rendering = true; dirty = false
        var e = edit
        let crop = !cropping
        if cropping { e.crop = NRect() }
        let auto = self.auto, mask = self.mask
        Self.queue.async { [weak self] in
            let t = CFAbsoluteTimeGetCurrent()
            let r = PhotoRenderer.shared
            let out = r.apply(e, to: src, auto: auto, mask: mask, crop: crop)
            let geo = r.geometry(e, src, crop: false).extent.size
            let cg = r.cgImage(out)
            let ms = (CFAbsoluteTimeGetCurrent() - t) * 1000
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let cg { self.preview = cg }
                    self.geometrySize = geo
                    self.renderMs = ms
                    self.rendering = false
                    if self.dirty { self.scheduleRender() }
                }
            }
        }
    }

    // MARK: Annulla

    /** Da chiamare all'inizio di un gesto (cursore, pulsante): salva lo stato per ⌘Z. */
    func checkpoint() {
        if edit != lastPushed || undoStack.isEmpty { undoStack.append(edit); lastPushed = edit }
        if undoStack.count > 100 { undoStack.removeFirst() }
    }
    var canUndo: Bool { !undoStack.isEmpty && undoStack.last != edit || undoStack.count > 1 }
    func undo() {
        while let last = undoStack.popLast() {
            if last != edit { edit = last; lastPushed = undoStack.last ?? PhotoEdit(); return }
        }
    }
    func change(_ f: (inout PhotoEdit) -> Void) { checkpoint(); f(&edit) }

    func setAspect(_ a: Double?) {
        cropAspect = a
        change { e in
            guard let a else { return }
            e.crop = CropMath.centered(aspect: a, imageWidth: geometrySize.width, imageHeight: geometrySize.height)
        }
    }

    /** Proporzioni del ritaglio in frazioni (per trascinare gli angoli). */
    var fractionAspect: Double? { cropAspect.map { $0 / (geometrySize.width / geometrySize.height) } }
}

struct PhotoEditorView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var ed: PhotoEditorModel
    @State private var tab: Tab = .adjust
    @State private var askExit = false
    @State private var error: String?

    enum Tab: String, CaseIterable { case adjust, filters, crop, subject }

    init(item: MediaItem) { _ed = StateObject(wrappedValue: PhotoEditorModel(item: item)) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            HStack(spacing: 0) {
                canvas.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
                Divider()
                panel.frame(width: 300)
            }
        }
        .background(.background)
        .task { await ed.load(maxPixel: min(2400, ViewerView.screenPixel)) }
        .onChange(of: tab) { _, t in
            ed.cropping = t == .crop
            if t == .subject { ed.ensureMask() }
        }
        .confirmationDialog(L("Uscire senza salvare?"), isPresented: $askExit) {
            Button(L("Esci senza salvare"), role: .destructive) { model.editing = nil }
            Button(L("Continua a modificare"), role: .cancel) {}
        } message: { Text(L("Le modifiche andranno perse. La foto originale resta comunque com'era.")) }
        .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(L("Annulla")) { close() }.keyboardShortcut(.cancelAction)
            Button { ed.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z", modifiers: .command).disabled(!ed.canUndo).help(L("Annulla l'ultima modifica"))
            Spacer()
            VStack(spacing: 1) {
                Text(L("Fotoritocco")).font(.headline)
                Text(ed.item.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button { } label: { Label(L("Confronta"), systemImage: "square.split.2x1") }
                .buttonStyle(.bordered)
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in ed.comparing = true }.onEnded { _ in ed.comparing = false })
                .help(L("Tieni premuto per vedere l'originale"))
            Button(L("Ripristina")) { ed.change { $0 = PhotoEdit() }; ed.cropAspect = nil }.disabled(!ed.edit.isEdited)
            if ed.saving { ProgressView().controlSize(.small) }
            Button(L("Salva una copia")) { save() }
                .keyboardShortcut("s", modifiers: .command).buttonStyle(.borderedProminent)
                .disabled(!ed.edit.isEdited || ed.saving)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    // MARK: Immagine

    private var canvas: some View {
        GeometryReader { geo in
            ZStack {
                if let img = ed.comparing ? ed.original : ed.preview {
                    let size = CGSize(width: img.width, height: img.height)
                    let fit = fitRect(size, in: geo.size, padding: 24)
                    Image(decorative: img, scale: 1).resizable().interpolation(.high)
                        .frame(width: fit.width, height: fit.height)
                        .position(x: fit.midX, y: fit.midY)
                        .background(CheckerIfNeeded(on: ed.edit.needsTransparency, rect: fit))
                    if ed.cropping && !ed.comparing {
                        CropOverlay(ed: ed, frame: fit)
                    }
                } else if ed.loading {
                    ProgressView().controlSize(.large)
                } else {
                    Text(L("Non trovo il file originale")).foregroundStyle(.white)
                }
            }
        }
    }

    private func fitRect(_ s: CGSize, in box: CGSize, padding: CGFloat) -> CGRect {
        let w = max(1, box.width - padding * 2), h = max(1, box.height - padding * 2)
        let k = min(w / s.width, h / s.height)
        let fw = s.width * k, fh = s.height * k
        return CGRect(x: (box.width - fw) / 2, y: (box.height - fh) / 2, width: fw, height: fh)
    }

    // MARK: Pannello

    private var panel: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(L("Regola")).tag(Tab.adjust)
                Text(L("Filtri")).tag(Tab.filters)
                Text(L("Ritaglia")).tag(Tab.crop)
                Text(L("Soggetto")).tag(Tab.subject)
            }
            .pickerStyle(.segmented).labelsHidden().padding(10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .adjust: adjustTab
                    case .filters: filtersTab
                    case .crop: cropTab
                    case .subject: subjectTab
                    }
                }
                .padding(14)
            }
            Divider()
            Text(L("Anteprima resa in %@ ms sulla GPU", String(format: "%.0f", ed.renderMs)))
                .font(.caption2).foregroundStyle(.tertiary).padding(6)
        }
    }

    private func slider(_ title: String, _ kp: WritableKeyPath<PhotoEdit, Double>, _ range: ClosedRange<Double> = -1...1) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text(String(format: "%+.0f", ed.edit[keyPath: kp] * 100)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { ed.edit[keyPath: kp] }, set: { ed.edit[keyPath: kp] = $0 }), in: range) { editing in
                if editing { ed.checkpoint() }
            }
            .controlSize(.small)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { ed.change { $0[keyPath: kp] = 0 } }
    }

    @ViewBuilder private var adjustTab: some View {
        Toggle(isOn: Binding(get: { ed.edit.auto }, set: { v in ed.change { $0.auto = v } })) {
            Label(L("Migliora automaticamente"), systemImage: "wand.and.stars")
        }
        .toggleStyle(.button).buttonStyle(.bordered)
        Group {
            Text(L("Luce")).font(.subheadline.bold()).foregroundStyle(.secondary)
            ForEach([Adjustments.Slider.exposure, .brightness, .contrast, .highlights, .shadows], id: \.self) { s in
                slider(L(s.italian), (\PhotoEdit.adjust).appending(path: s.keyPath))
            }
            Text(L("Colore")).font(.subheadline.bold()).foregroundStyle(.secondary)
            ForEach([Adjustments.Slider.saturation, .vibrance, .warmth, .tint], id: \.self) { s in
                slider(L(s.italian), (\PhotoEdit.adjust).appending(path: s.keyPath))
            }
            Text(L("Effetti")).font(.subheadline.bold()).foregroundStyle(.secondary)
            ForEach([Adjustments.Slider.fade, .vignette, .sharpness], id: \.self) { s in
                slider(L(s.italian), (\PhotoEdit.adjust).appending(path: s.keyPath))
            }
        }
        Text(L("Correzioni")).font(.subheadline.bold()).foregroundStyle(.secondary)
        slider(L("Correggi sfocatura"), \PhotoEdit.adjust.deblur, 0...1)
        slider(L("Correggi mosso"), \PhotoEdit.adjust.motion, 0...1)
        if ed.edit.adjust.motion > 0 {
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(L("Direzione del mosso")).font(.callout); Spacer(); Text("\(Int(ed.edit.adjust.motionAngle))°").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                Slider(value: Binding(get: { ed.edit.adjust.motionAngle }, set: { ed.edit.adjust.motionAngle = $0 }), in: 0...180, step: 5) { if $0 { ed.checkpoint() } }
                    .controlSize(.small)
            }
        }
        Text(L("Doppio clic su un cursore per azzerarlo.")).font(.caption).foregroundStyle(.tertiary)
    }

    @ViewBuilder private var filtersTab: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 10)], spacing: 10) {
            ForEach(PhotoFilter.allCases, id: \.self) { f in
                Button { ed.change { $0.filter = f } } label: {
                    VStack(spacing: 4) {
                        Group {
                            if let t = ed.filterThumbs[f] { Image(decorative: t, scale: 1).resizable().aspectRatio(contentMode: .fill) }
                            else { Color.gray.opacity(0.2) }
                        }
                        .frame(width: 80, height: 80).clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(ed.edit.filter == f ? Color.accentColor : .clear, lineWidth: 3))
                        Text(L(f.italian)).font(.caption).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        if ed.edit.filter != .original { slider(L("Intensità"), \PhotoEdit.filterStrength, 0...1) }
    }

    @ViewBuilder private var cropTab: some View {
        HStack {
            Button { ed.change { $0.rotateLeft() } } label: { Image(systemName: "rotate.left") }.help(L("Ruota a sinistra"))
            Button { ed.change { $0.rotateRight() } } label: { Image(systemName: "rotate.right") }.help(L("Ruota a destra"))
            Button { ed.change { $0.flipH.toggle() } } label: { Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right") }.help(L("Specchia"))
        }
        .buttonStyle(.bordered)
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(L("Raddrizza")).font(.callout); Spacer(); Text(String(format: "%+.1f°", ed.edit.straighten)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            Slider(value: Binding(get: { ed.edit.straighten }, set: { ed.edit.straighten = $0 }), in: -45...45) { if $0 { ed.checkpoint() } }.controlSize(.small)
        }
        Text(L("Proporzioni")).font(.subheadline.bold()).foregroundStyle(.secondary)
        let presets: [(String, Double?)] = [(L("Libero"), nil), ("1:1", 1), ("4:3", 4.0 / 3), ("3:4", 3.0 / 4), ("16:9", 16.0 / 9), ("9:16", 9.0 / 16),
                                            (L("Originale"), Double(ed.geometrySize.width / ed.geometrySize.height))]
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], spacing: 8) {
            ForEach(presets.indices, id: \.self) { i in
                let p = presets[i]
                Button(p.0) { ed.setAspect(p.1) }
                    .buttonStyle(.bordered).tint(ed.cropAspect == p.1 ? Color.accentColor : nil)
            }
        }
        Button(L("Togli il ritaglio")) { ed.change { $0.crop = NRect() }; ed.cropAspect = nil }.disabled(ed.edit.crop.isFull)
        Text(L("Trascina gli angoli o l'interno del riquadro.")).font(.caption).foregroundStyle(.tertiary)
    }

    @ViewBuilder private var subjectTab: some View {
        switch ed.maskState {
        case .working: HStack { ProgressView().controlSize(.small); Text(L("Riconosco il soggetto…")) }
        case .unavailable: Text(L("Nessun soggetto riconosciuto in questa foto.")).foregroundStyle(.secondary)
        default: EmptyView()
        }
        ForEach(SubjectEffect.allCases, id: \.self) { s in
            Button { ed.change { $0.subject = s } } label: {
                HStack {
                    Image(systemName: ed.edit.subject == s ? "largecircle.fill.circle" : "circle")
                    Text(L(s.italian))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(s != .none && ed.maskState != .ready)
        }
        if ed.edit.subject == .blurBackground || ed.edit.subject == .colorPop { slider(L("Intensità"), \PhotoEdit.subjectStrength, 0...1) }
        Text(L("Il soggetto viene riconosciuto sul Mac, senza internet.")).font(.caption).foregroundStyle(.tertiary)
    }

    // MARK: Azioni

    private func close() {
        if ed.edit.isEdited && !ed.saving { askExit = true } else { model.editing = nil }
    }

    private func save() {
        ed.saving = true
        let item = ed.item, edit = ed.edit, mask = ed.mask
        Task {
            do {
                let r = try await EditSaver.savePhoto(item, edit: edit, previewMask: mask, store: model.store)
                model.editSaved(r.item)
            } catch {
                self.error = error.localizedDescription
            }
            ed.saving = false
        }
    }
}

/** Scacchiera dietro le foto con lo sfondo trasparente. */
private struct CheckerIfNeeded: View {
    let on: Bool
    let rect: CGRect
    var body: some View {
        if on {
            Canvas { ctx, size in
                let s: CGFloat = 12
                for y in stride(from: 0, to: size.height, by: s) {
                    for x in stride(from: 0, to: size.width, by: s) where (Int(x / s) + Int(y / s)) % 2 == 0 {
                        ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(.gray.opacity(0.35)))
                    }
                }
            }
            .frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
        }
    }
}

/** Riquadro di ritaglio con angoli trascinabili, sopra l'immagine raddrizzata. */
private struct CropOverlay: View {
    @ObservedObject var ed: PhotoEditorModel
    let frame: CGRect
    @State private var start: NRect?

    var body: some View {
        let c = ed.edit.crop
        let r = CGRect(x: frame.minX + c.left * frame.width, y: frame.minY + c.top * frame.height,
                       width: c.width * frame.width, height: c.height * frame.height)
        ZStack {
            Path { p in p.addRect(frame); p.addRect(r) }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
            Rectangle().stroke(Color.white, lineWidth: 1.5)
                .frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
            // terzi
            Path { p in
                for i in 1...2 {
                    let x = r.minX + r.width * CGFloat(i) / 3, y = r.minY + r.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY))
                    p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y))
                }
            }
            .stroke(Color.white.opacity(0.4), lineWidth: 0.5).allowsHitTesting(false)
            Color.white.opacity(0.001)
                .frame(width: max(1, r.width - 40), height: max(1, r.height - 40)).position(x: r.midX, y: r.midY)
                .gesture(DragGesture().onChanged { g in
                    if start == nil { start = ed.edit.crop; ed.checkpoint() }
                    ed.edit.crop = CropMath.move(start!, g.translation.width / frame.width, g.translation.height / frame.height)
                }.onEnded { _ in start = nil })
            ForEach(0..<4, id: \.self) { corner in
                let pt = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)][corner]
                Circle().fill(Color.white).frame(width: 16, height: 16).shadow(radius: 2)
                    .position(pt)
                    .gesture(DragGesture().onChanged { g in
                        if start == nil { start = ed.edit.crop; ed.checkpoint() }
                        ed.edit.crop = CropMath.resize(start!, corner: corner, g.translation.width / frame.width,
                                                       g.translation.height / frame.height, aspect: ed.fractionAspect)
                    }.onEnded { _ in start = nil })
            }
        }
    }
}
