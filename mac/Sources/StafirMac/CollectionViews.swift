import SwiftUI
import StafirKit
import StafirStore

/** Le persone riconosciute, con il loro volto. */
struct PeopleView: View {
    @EnvironmentObject var model: AppModel
    @State private var renaming: Person? = nil
    @State private var newName = ""

    var body: some View {
        ScrollView {
            if model.people.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.2.circle").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("Ancora nessuna persona").font(.title2.bold())
                    Text(model.analyzer.faceModelAvailable
                         ? "Le persone compaiono man mano che Stafir analizza le foto (con il Mac in carica)."
                         : "Il modello dei volti non è incluso in questa installazione.")
                        .foregroundStyle(.secondary)
                }.padding(60)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 16)], spacing: 18) {
                ForEach(model.people) { p in
                    VStack(spacing: 6) {
                        FaceThumb(mediaId: p.coverMediaId, box: p.coverBox, store: model.store)
                        Text(p.displayName).font(.headline).lineLimit(1).foregroundStyle(p.name == nil ? Color.secondary : Color.primary)
                        Text(Fmt.count(p.mediaCount, "foto", "foto")).font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.sidebar = .person(p.id) }
                    .contextMenu {
                        Button("Dai un nome…") { newName = p.name ?? ""; renaming = p }
                        Button("Nascondi questa persona") { model.hidePerson(p.id) }
                    }
                }
            }
            .padding(20)
        }
        .sheet(item: $renaming) { p in
            NameSheet(title: "Chi è?", hint: "Se dai lo stesso nome a due gruppi, Stafir li unisce.", name: $newName) {
                model.renamePerson(p.id, newName); renaming = nil
            } cancel: { renaming = nil }
        }
    }
}

/** Città in cui sono state scattate le foto. */
struct PlacesView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        ScrollView {
            if model.places.isEmpty {
                Text("Nessun luogo: le foto non hanno la posizione GPS, oppure non sono ancora state analizzate.")
                    .foregroundStyle(.secondary).padding(60)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
                ForEach(model.places) { p in
                    VStack(alignment: .leading, spacing: 4) {
                        CoverThumb(mediaId: p.coverId, size: 170)
                        Text(p.city).font(.headline)
                        Text([p.country, Fmt.count(p.count, "elemento", "elementi")].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.filterPlace(p.city) }
                }
            }
            .padding(20)
        }
    }
}

struct CoverThumb: View {
    @EnvironmentObject var model: AppModel
    let mediaId: Int64?
    var size: CGFloat
    var body: some View {
        if let id = mediaId, let m = try? model.store.media(id) {
            Thumb(item: m, size: size)
        } else {
            RoundedRectangle(cornerRadius: 4).fill(Color.gray.opacity(0.18)).frame(width: size, height: size)
                .overlay(Image(systemName: "photo.stack").font(.largeTitle).foregroundStyle(.secondary))
        }
    }
}

/** Gli album di Stafir. */
struct AlbumsView: View {
    @EnvironmentObject var model: AppModel
    @State private var creating = false
    @State private var renaming: Album? = nil
    @State private var deleting: Album? = nil
    @State private var name = ""

    var body: some View {
        ScrollView {
            HStack {
                Text("Gli album non spostano né copiano i file: raccolgono foto e video da qualsiasi sorgente.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button { name = ""; creating = true } label: { Label("Nuovo album", systemImage: "plus") }
            }
            .padding([.horizontal, .top], 20)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
                ForEach(model.albums) { a in
                    VStack(alignment: .leading, spacing: 4) {
                        CoverThumb(mediaId: a.coverMediaId, size: 170)
                        Text(a.name).font(.headline).lineLimit(1)
                        Text(Fmt.count(a.count, "elemento", "elementi")).font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.sidebar = .album(a.id) }
                    .contextMenu {
                        Button("Rinomina…") { name = a.name; renaming = a }
                        Button("Elimina l'album…", role: .destructive) { deleting = a }
                    }
                }
            }
            .padding(20)
        }
        .sheet(isPresented: $creating) {
            NameSheet(title: "Nuovo album", hint: "Puoi anche scrivere nella ricerca: «crea l'album Mare con le foto della spiaggia».", name: $name) {
                if let id = model.createAlbum(name) { model.sidebar = .album(id) }
                creating = false
            } cancel: { creating = false }
        }
        .sheet(item: $renaming) { a in
            NameSheet(title: "Rinomina l'album", hint: "", name: $name) { model.renameAlbum(a.id, name); renaming = nil } cancel: { renaming = nil }
        }
        .confirmationDialog("Eliminare l'album «\(deleting?.name ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Elimina l'album", role: .destructive) { if let a = deleting { model.deleteAlbum(a.id) }; deleting = nil }
        } message: { Text("Le foto e i video restano dove sono: si elimina solo la raccolta.") }
    }
}

struct NameSheet: View {
    let title: String
    let hint: String
    @Binding var name: String
    let done: () -> Void
    let cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField("Nome", text: $name).onSubmit { if !name.trimmingCharacters(in: .whitespaces).isEmpty { done() } }
            if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Annulla", action: cancel).keyboardShortcut(.cancelAction)
                Button("OK", action: done).keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20).frame(width: 360)
    }
}

/** Sorgenti, analisi e informazioni. */
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Form {
            Section("Sorgenti") {
                Toggle("Libreria Foto del Mac", isOn: $model.usePhotos)
                Text("Stafir legge la libreria di Foto (anche iCloud, se le foto sono sul Mac). Le modifiche (preferiti, cestino, album di Foto) avvengono solo con un comando che confermi tu.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(model.folders, id: \.self) { f in
                    HStack {
                        Image(systemName: "folder")
                        Text(f).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Togli") { model.removeFolder(f) }
                    }
                }
                HStack {
                    Button("Aggiungi una cartella…") { model.addFolder() }
                    Button("Aggiorna la libreria") { model.scanAll() }.disabled(model.scanning != nil)
                }
                if let s = model.scanning { HStack { ProgressView().controlSize(.small); Text(s) } }
            }
            Section("Analisi (sul Mac, senza internet)") {
                Text("\(Fmt.count(model.total, "elemento", "elementi")) nel catalogo · da analizzare: \(model.pendingAnalysis.formatted())")
                if !model.analysisStatus.isEmpty { Text(model.analysisStatus).foregroundStyle(.secondary) }
                Toggle("Analizza anche a batteria", isOn: $model.analyzeOnBattery)
                Toggle("Metti in pausa l'analisi", isOn: $model.analysisPaused)
                Button("Avvia l'analisi adesso") { model.startAnalysis() }
                LabeledContent("Riconoscimento volti", value: model.analyzer.faceModelAvailable ? "attivo (Core ML, Neural Engine)" : "non disponibile")
                LabeledContent("Luoghi offline", value: model.analyzer.geocoder.map { "\($0.count.formatted()) città (GeoNames)" } ?? "non disponibili")
            }
            Section("Privacy") {
                Text("Tutto resta sul Mac: Stafir non usa internet e non invia foto, volti o testi da nessuna parte. Il catalogo è in ~/Library/Application Support/Stafir.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: model.usePhotos) { _, on in if on { model.scanAll() } }
    }
}
