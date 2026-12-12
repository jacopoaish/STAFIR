import SwiftUI
import AppKit
import StafirKit
import StafirStore

/** Griglia di foto e video divisa per mese, con selezione multipla. */
struct GridView: View {
    @EnvironmentObject var model: AppModel
    @State private var albumPicker = false
    @State private var confirmTrash = false

    var body: some View {
        let size = CGFloat(model.thumbSize)
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size, maximum: size), spacing: 3)], alignment: .leading, spacing: 3,
                      pinnedViews: [.sectionHeaders]) {
                ForEach(model.sections) { section in
                    Section {
                        ForEach(section.items) { item in
                            Thumb(item: item, size: size, selected: model.selection.contains(item.id))
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { model.open(item) }
                                .onTapGesture {
                                    let f = NSEvent.modifierFlags
                                    model.select(item, command: f.contains(.command), shift: f.contains(.shift))
                                }
                                .contextMenu { contextMenu(item) }
                        }
                    } header: {
                        HStack {
                            Text(section.title).font(.title3.bold())
                            Text(Fmt.count(section.items.count, "elemento", "elementi")).foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.vertical, 6).padding(.horizontal, 4)
                        .background(.bar)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 20)
        }
        .overlay {
            if model.items.isEmpty { EmptyState() }
        }
        .sheet(isPresented: $albumPicker) { AddToAlbumSheet(isPresented: $albumPicker) }
        .confirmationDialog("Spostare \(Fmt.count(model.selection.count, "elemento", "elementi")) nel Cestino?", isPresented: $confirmTrash) {
            Button("Sposta nel Cestino", role: .destructive) { model.performOnSelection(.trash) }
            Button("Annulla", role: .cancel) { }
        } message: {
            Text("I file si possono recuperare dal Cestino; le foto della libreria Foto da «Eliminati di recente».")
        }
    }

    @ViewBuilder func contextMenu(_ item: MediaItem) -> some View {
        Button("Apri") { model.open(item) }
        Button(item.isPhotoKit ? "Mostra in Foto" : "Mostra nel Finder") { model.revealInFinder(item) }
        Divider()
        Button("Aggiungi ai preferiti") { model.ensureSelected(item); model.performOnSelection(.favorite) }
        Button("Togli dai preferiti") { model.ensureSelected(item); model.performOnSelection(.unfavorite) }
        Button("Aggiungi a un album…") { model.ensureSelected(item); albumPicker = true }
        if case .album = model.sidebar {
            Button("Togli da questo album") { model.ensureSelected(item); model.removeSelectionFromAlbum() }
        }
        Button("Condividi…") { model.ensureSelected(item); model.performOnSelection(.share) }
        Divider()
        Button("Sposta nel Cestino…", role: .destructive) { model.ensureSelected(item); confirmTrash = true }
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: model.total == 0 ? "photo.on.rectangle.angled" : "magnifyingglass").font(.system(size: 44)).foregroundStyle(.secondary)
            if model.total == 0 {
                Text("La libreria è vuota").font(.title2.bold())
                Text("Stafir legge la libreria Foto e le cartelle che scegli. Non modifica nulla senza chiedertelo.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                HStack {
                    Button("Usa la libreria Foto") { model.usePhotos = true; model.scanAll() }.buttonStyle(.borderedProminent)
                    Button("Aggiungi una cartella…") { model.addFolder() }
                }
            } else {
                Text("Nessun risultato").font(.title2.bold())
                Text("Prova con parole diverse: «cani al mare», «scontrini di marzo», «video dell'estate scorsa».").foregroundStyle(.secondary)
            }
        }
        .padding(40)
    }
}

/** Le parti della frase capite da Stafir, come etichette. */
struct QueryChips: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let chips = model.query.explain()
        if !model.searchText.isEmpty || !chips.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chips, id: \.self) { c in
                        Text(c).font(.callout).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                    }
                    Text("\(Fmt.count(model.items.count, "risultato", "risultati")) in \(String(format: "%.0f", model.searchMs)) ms")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 6)
        }
    }
}

/** Scheda del comando riconosciuto, con Esegui/Annulla. */
struct CommandCard: View {
    @EnvironmentObject var model: AppModel
    let pending: PendingCommand
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(pending.command.title).font(.headline)
                Text(pending.count == 0 ? "Nessun elemento corrisponde" : "Su \(Fmt.count(pending.count, "elemento", "elementi"))")
                    .foregroundStyle(.secondary)
                if pending.command.action == .trash {
                    Text("I file finiscono nel Cestino; le foto della libreria Foto in «Eliminati di recente».").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Annulla") { model.cancelPending() }
            Button("Esegui") { model.runPending() }
                .buttonStyle(.borderedProminent)
                .tint(pending.command.action == .trash ? .red : .accentColor)
                .disabled(pending.count == 0)
                .keyboardShortcut(.defaultAction)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.08)))
        .padding(.horizontal, 12).padding(.top, 8)
    }

    var icon: String {
        switch pending.command.action {
        case .createAlbum, .addToAlbum: return "rectangle.stack.badge.plus"
        case .favorite: return "heart"
        case .unfavorite: return "heart.slash"
        case .trash: return "trash"
        case .share: return "square.and.arrow.up"
        case .moveToFolder: return "folder"
        }
    }
}

struct AddToAlbumSheet: View {
    @EnvironmentObject var model: AppModel
    @Binding var isPresented: Bool
    @State private var newName = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Aggiungi \(Fmt.count(model.selection.count, "elemento", "elementi")) a un album").font(.headline)
            if !model.albums.isEmpty {
                List(model.albums) { a in
                    Button { model.addSelection(toAlbum: a.id); isPresented = false } label: {
                        HStack { Text(a.name); Spacer(); Text("\(a.count)").foregroundStyle(.secondary) }
                    }.buttonStyle(.plain)
                }.frame(minHeight: 160)
            }
            HStack {
                TextField("Nuovo album", text: $newName)
                Button("Crea") {
                    if let id = model.createAlbum(newName) { model.addSelection(toAlbum: id) }
                    isPresented = false
                }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack { Spacer(); Button("Annulla") { isPresented = false }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 380)
    }
}
