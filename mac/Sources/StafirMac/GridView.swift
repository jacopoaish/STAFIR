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
        MediaGrid(model: model) { action in
            switch action {
            case .addToAlbum: albumPicker = true
            case .trash: confirmTrash = true
            }
        }
        .overlay {
            if model.items.isEmpty && model.itemsVersion > 0 { EmptyState() }
        }
        .sheet(isPresented: $albumPicker) { AddToAlbumSheet(isPresented: $albumPicker) }
        .confirmationDialog(L("Spostare %@ nel Cestino?", Fmt.count(model.selection.count, "elemento", "elementi")), isPresented: $confirmTrash) {
            Button(L("Sposta nel Cestino"), role: .destructive) { model.performOnSelection(.trash) }
            Button(L("Annulla"), role: .cancel) { }
        } message: {
            Text(L("I file si possono recuperare dal Cestino; le foto della libreria Foto da «Eliminati di recente»."))
        }
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: model.total == 0 ? "photo.on.rectangle.angled" : "magnifyingglass").font(.system(size: 44)).foregroundStyle(.secondary)
            if model.total == 0 {
                Text(L("La libreria è vuota")).font(.title2.bold())
                Text(L("Stafir legge la libreria Foto e le cartelle che scegli. Non modifica nulla senza chiedertelo."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
                HStack {
                    Button(L("Usa la libreria Foto")) { model.usePhotos = true; model.scanAll() }.buttonStyle(.borderedProminent)
                    Button(L("Aggiungi una cartella…")) { model.addFolder() }
                }
            } else {
                Text(L("Nessun risultato")).font(.title2.bold())
                Text(L("Prova con parole diverse: «cani al mare», «scontrini di marzo», «video dell'estate scorsa».")).foregroundStyle(.secondary)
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
                    Text(L("%@ in %@ ms", Fmt.count(model.items.count, "risultato", "risultati"), String(format: "%.0f", model.searchMs)))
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
                Text(pending.count == 0 ? L("Nessun elemento corrisponde") : L("Su %@", Fmt.count(pending.count, "elemento", "elementi")))
                    .foregroundStyle(.secondary)
                if pending.command.action == .trash {
                    Text(L("I file finiscono nel Cestino; le foto della libreria Foto in «Eliminati di recente».")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(L("Annulla")) { model.cancelPending() }
            Button(L("Esegui")) { model.runPending() }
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
            Text(L("Aggiungi %@ a un album", Fmt.count(model.selection.count, "elemento", "elementi"))).font(.headline)
            if !model.albums.isEmpty {
                List(model.albums) { a in
                    Button { model.addSelection(toAlbum: a.id); isPresented = false } label: {
                        HStack { Text(a.name); Spacer(); Text("\(a.count)").foregroundStyle(.secondary) }
                    }.buttonStyle(.plain)
                }.frame(minHeight: 160)
            }
            HStack {
                TextField(L("Nuovo album"), text: $newName)
                Button(L("Crea")) {
                    if let id = model.createAlbum(newName) { model.addSelection(toAlbum: id) }
                    isPresented = false
                }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack { Spacer(); Button(L("Annulla")) { isPresented = false }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 380)
    }
}
