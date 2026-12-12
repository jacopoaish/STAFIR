import SwiftUI
import AppKit
import QuartzCore
import StafirKit
import StafirStore

/**
 Griglia nativa (NSCollectionView): scorrimento fluido anche con centinaia di migliaia di elementi,
 celle riutilizzate, immagini disegnate direttamente nei layer, anteprime preparate in anticipo.
 Selezione come nel Finder: clic, ⌘-clic, ⇧-clic, frecce; doppio clic o Invio per aprire.
 */
struct MediaGrid: NSViewRepresentable {
    @ObservedObject var model: AppModel
    var onMenu: (GridAction) -> Void

    enum GridAction { case addToAlbum, trash }

    func makeCoordinator() -> Coordinator { Coordinator(model: model, onMenu: onMenu) }

    func makeNSView(context: Context) -> NSScrollView {
        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 3
        layout.minimumLineSpacing = 3
        layout.sectionInset = NSEdgeInsets(top: 2, left: 10, bottom: 14, right: 10)
        layout.headerReferenceSize = NSSize(width: 100, height: 38)
        layout.sectionHeadersPinToVisibleBounds = true

        let cv = GridCollectionView()
        cv.collectionViewLayout = layout
        cv.isSelectable = true
        cv.allowsMultipleSelection = true
        cv.allowsEmptySelection = true
        cv.backgroundColors = [.clear]
        cv.register(ThumbItem.self, forItemWithIdentifier: ThumbItem.id)
        cv.register(MonthHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: MonthHeader.id)
        let c = context.coordinator
        cv.dataSource = c
        cv.delegate = c
        cv.prefetchDataSource = c
        cv.coordinator = c
        c.collectionView = cv

        let scroll = NSScrollView()
        scroll.documentView = cv
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = true
        c.apply(model, to: cv, force: true)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onMenu = onMenu
        if let cv = context.coordinator.collectionView { context.coordinator.apply(model, to: cv, force: false) }
    }

    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout, NSCollectionViewPrefetching {
        let model: AppModel
        var onMenu: (GridAction) -> Void
        weak var collectionView: GridCollectionView?
        var sections: [MonthSection] = []
        var version = -1
        var size: CGFloat = 0
        var syncing = false

        init(model: AppModel, onMenu: @escaping (GridAction) -> Void) { self.model = model; self.onMenu = onMenu }

        var pixel: Int { size * (NSScreen.main?.backingScaleFactor ?? 2) > CGFloat(ImageLoader.thumbPixel) ? 800 : ImageLoader.thumbPixel }

        @MainActor func apply(_ model: AppModel, to cv: NSCollectionView, force: Bool) {
            let newSize = CGFloat(model.thumbSize)
            if force || model.itemsVersion != version {
                version = model.itemsVersion
                sections = model.sections
                size = newSize
                cv.reloadData()
                if model.scrollToTop { cv.scroll(.zero); model.scrollToTop = false }
            } else if newSize != size {
                size = newSize
                cv.collectionViewLayout?.invalidateLayout()
                cv.reloadData()
            }
            // selezione: dal modello alla griglia
            let wanted = model.selection
            let current = Set(cv.selectionIndexPaths.compactMap { item(at: $0)?.id })
            if wanted != current {
                syncing = true
                var paths = Set<IndexPath>()
                if !wanted.isEmpty {
                    for (s, sec) in sections.enumerated() {
                        for (i, m) in sec.items.enumerated() where wanted.contains(m.id) { paths.insert(IndexPath(item: i, section: s)) }
                    }
                }
                cv.selectionIndexPaths = paths
                syncing = false
            }
        }

        func item(at p: IndexPath) -> MediaItem? {
            guard sections.indices.contains(p.section), sections[p.section].items.indices.contains(p.item) else { return nil }
            return sections[p.section].items[p.item]
        }

        // MARK: dati
        func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }
        func collectionView(_ cv: NSCollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].items.count }

        func collectionView(_ cv: NSCollectionView, itemForRepresentedObjectAt p: IndexPath) -> NSCollectionViewItem {
            let cell = cv.makeItem(withIdentifier: ThumbItem.id, for: p) as! ThumbItem
            if let m = item(at: p) { cell.configure(m, pixel: pixel) }
            return cell
        }

        func collectionView(_ cv: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                            at p: IndexPath) -> NSView {
            let h = cv.makeSupplementaryView(ofKind: kind, withIdentifier: MonthHeader.id, for: p) as! MonthHeader
            if sections.indices.contains(p.section) {
                let s = sections[p.section]
                h.set(title: s.title, count: Fmt.count(s.items.count, "elemento", "elementi"))
            }
            return h
        }

        func collectionView(_ cv: NSCollectionView, layout: NSCollectionViewLayout, sizeForItemAt p: IndexPath) -> NSSize {
            NSSize(width: size, height: size)
        }

        func collectionView(_ cv: NSCollectionView, layout: NSCollectionViewLayout, referenceSizeForHeaderInSection section: Int) -> NSSize {
            NSSize(width: cv.bounds.width, height: 38)
        }

        func collectionView(_ cv: NSCollectionView, prefetchItemsAt paths: [IndexPath]) {
            ImageLoader.shared.prefetch(paths.compactMap { item(at: $0) }, maxPixel: pixel)
        }

        // MARK: selezione
        func collectionView(_ cv: NSCollectionView, didSelectItemsAt paths: Set<IndexPath>) { pushSelection(cv) }
        func collectionView(_ cv: NSCollectionView, didDeselectItemsAt paths: Set<IndexPath>) { pushSelection(cv) }

        private func pushSelection(_ cv: NSCollectionView) {
            guard !syncing else { return }
            let ids = Set(cv.selectionIndexPaths.compactMap { item(at: $0)?.id })
            MainActor.assumeIsolated { if model.selection != ids { model.selection = ids } }
        }

        @MainActor func open(_ p: IndexPath) { if let m = item(at: p) { model.open(m) } }

        @MainActor func menu(for p: IndexPath, in cv: NSCollectionView) -> NSMenu? {
            guard let m = item(at: p) else { return nil }
            if !cv.selectionIndexPaths.contains(p) { cv.selectionIndexPaths = [p]; pushSelection(cv) }
            let menu = NSMenu()
            let model = self.model
            menu.addItem(ClosureMenuItem(L("Apri")) { model.open(m) })
            menu.addItem(ClosureMenuItem(m.isPhotoKit ? L("Mostra in Foto") : L("Mostra nel Finder")) { model.revealInFinder(m) })
            if !m.isVideo { menu.addItem(ClosureMenuItem(L("Modifica…")) { model.edit(m) }) }
            else { menu.addItem(ClosureMenuItem(L("Monta il video…")) { model.edit(m) }) }
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(L("Aggiungi ai preferiti")) { model.performOnSelection(.favorite) })
            menu.addItem(ClosureMenuItem(L("Togli dai preferiti")) { model.performOnSelection(.unfavorite) })
            menu.addItem(ClosureMenuItem(L("Aggiungi a un album…")) { [weak self] in self?.onMenu(.addToAlbum) })
            if case .album = model.sidebar { menu.addItem(ClosureMenuItem(L("Togli da questo album")) { model.removeSelectionFromAlbum() }) }
            menu.addItem(ClosureMenuItem(L("Condividi…")) { model.performOnSelection(.share) })
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(L("Sposta nel Cestino…")) { [weak self] in self?.onMenu(.trash) })
            return menu
        }
    }
}

/** Voce di menu che esegue una chiusura. */
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { handler() }
}

final class GridCollectionView: NSCollectionView {
    weak var coordinator: MediaGrid.Coordinator?

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, let p = indexPathForItem(at: convert(event.locationInWindow, from: nil)) {
            MainActor.assumeIsolated { coordinator?.open(p) }
        }
    }

    override func keyDown(with event: NSEvent) {
        // Invio o spazio aprono la foto selezionata
        if (event.keyCode == 36 || event.keyCode == 49 || event.keyCode == 76), let p = selectionIndexPaths.sorted().first {
            MainActor.assumeIsolated { coordinator?.open(p) }
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let p = indexPathForItem(at: convert(event.locationInWindow, from: nil)) else { return nil }
        return MainActor.assumeIsolated { coordinator?.menu(for: p, in: self) }
    }
}

/** Cella: l'immagine è il contenuto di un CALayer (niente viste SwiftUI per ogni anteprima). */
final class ThumbItem: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("thumb")
    private let imageLayer = CALayer()
    private let badge = CATextLayer()
    private let heart = CALayer()
    private let check = CALayer()
    private var op: Operation?
    private var current: Int64 = -1

    override func loadView() {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 4
        v.layer?.masksToBounds = true
        v.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.16).cgColor
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        imageLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        v.layer?.addSublayer(imageLayer)
        badge.fontSize = 11
        badge.font = NSFont.boldSystemFont(ofSize: 11)
        badge.foregroundColor = NSColor.white.cgColor
        badge.alignmentMode = .right
        badge.shadowOpacity = 0.8; badge.shadowRadius = 2; badge.shadowOffset = .zero
        badge.contentsScale = 2
        badge.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        v.layer?.addSublayer(badge)
        heart.contentsGravity = .resizeAspect
        heart.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        v.layer?.addSublayer(heart)
        check.contentsGravity = .resizeAspect
        check.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
        v.layer?.addSublayer(check)
        view = v
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        let b = view.bounds
        imageLayer.frame = b
        badge.frame = CGRect(x: 4, y: 3, width: b.width - 8, height: 15)
        heart.frame = CGRect(x: 5, y: 4, width: 13, height: 13)
        check.frame = CGRect(x: b.width - 24, y: b.height - 24, width: 20, height: 20)
    }

    func configure(_ m: MediaItem, pixel: Int) {
        if current != m.id { imageLayer.contents = nil }
        current = m.id
        op?.cancel()
        badge.string = m.isVideo ? "▶ " + Fmt.duration(m.durationMs) : ""
        heart.contents = m.isFavorite ? Self.symbol("heart.fill", .white) : nil
        let id = m.id
        op = ImageLoader.shared.request(m, maxPixel: pixel) { [weak self] img in
            guard let self, self.current == id else { return }
            self.imageLayer.contents = img
        }
        updateSelection()
    }

    override var isSelected: Bool { didSet { updateSelection() } }

    private func updateSelection() {
        view.layer?.borderWidth = isSelected ? 3 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        check.contents = isSelected ? Self.symbol("checkmark.circle.fill", .controlAccentColor) : nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        op?.cancel(); op = nil
    }

    private static var symbols: [String: CGImage] = [:]
    static func symbol(_ name: String, _ color: NSColor) -> CGImage? {
        let k = name + color.description
        if let c = symbols[k] { return c }
        let cfg = NSImage.SymbolConfiguration(pointSize: 18, weight: .bold).applying(.init(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return nil }
        var r = CGRect(x: 0, y: 0, width: img.size.width * 2, height: img.size.height * 2)
        let cg = img.cgImage(forProposedRect: &r, context: nil, hints: nil)
        symbols[k] = cg
        return cg
    }
}

final class MonthHeader: NSView, NSCollectionViewElement {
    static let id = NSUserInterfaceItemIdentifier("month")
    private let title = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")
    private let blur = NSVisualEffectView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        blur.material = .headerView
        blur.blendingMode = .withinWindow
        blur.autoresizingMask = [.width, .height]
        blur.frame = bounds
        addSubview(blur)
        title.font = .systemFont(ofSize: 17, weight: .bold)
        count.font = .systemFont(ofSize: 13)
        count.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [title, count])
        stack.orientation = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(title t: String, count c: String) { title.stringValue = t; count.stringValue = c }
}
