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
                    Text(L("Ancora nessuna persona")).font(.title2.bold())
                    Text(model.analyzer.faceModelAvailable
                         ? L("Le persone compaiono man mano che Stafir analizza le foto (con il Mac in carica).")
                         : L("Il modello dei volti non è incluso in questa installazione."))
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
                        Button(L("Dai un nome…")) { newName = p.name ?? ""; renaming = p }
                        Button(L("Nascondi questa persona")) { model.hidePerson(p.id) }
                    }
                }
            }
            .padding(20)
        }
        .sheet(item: $renaming) { p in
            NameSheet(title: L("Chi è?"), hint: L("Se dai lo stesso nome a due gruppi, Stafir li unisce."), name: $newName) {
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
                Text(L("Nessun luogo: le foto non hanno la posizione GPS, oppure non sono ancora state analizzate."))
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
                Text(L("Gli album non spostano né copiano i file: raccolgono foto e video da qualsiasi sorgente."))
                    .foregroundStyle(.secondary)
                Spacer()
                Button { name = ""; creating = true } label: { Label(L("Nuovo album"), systemImage: "plus") }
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
                        Button(L("Rinomina…")) { name = a.name; renaming = a }
                        Button(L("Elimina l'album…"), role: .destructive) { deleting = a }
                    }
                }
            }
            .padding(20)
        }
        .sheet(isPresented: $creating) {
            NameSheet(title: L("Nuovo album"), hint: L("Puoi anche scrivere nella ricerca: «crea l'album Mare con le foto della spiaggia»."), name: $name) {
                if let id = model.createAlbum(name) { model.sidebar = .album(id) }
                creating = false
            } cancel: { creating = false }
        }
        .sheet(item: $renaming) { a in
            NameSheet(title: L("Rinomina l'album"), hint: "", name: $name) { model.renameAlbum(a.id, name); renaming = nil } cancel: { renaming = nil }
        }
        .confirmationDialog(L("Eliminare l'album «%@»?", deleting?.name ?? ""), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(L("Elimina l'album"), role: .destructive) { if let a = deleting { model.deleteAlbum(a.id) }; deleting = nil }
        } message: { Text(L("Le foto e i video restano dove sono: si elimina solo la raccolta.")) }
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
            TextField(L("Nome"), text: $name).onSubmit { if !name.trimmingCharacters(in: .whitespaces).isEmpty { done() } }
            if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button(L("Annulla"), action: cancel).keyboardShortcut(.cancelAction)
                Button("OK", action: done).keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20).frame(width: 360)
    }
}

/** Sorgenti, analisi e informazioni. */
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("language") private var language = "auto"
    var body: some View {
        Form {
            Section(L("Lingua")) {
                Picker(L("Lingua"), selection: $language) {
                    Text(L("Automatica")).tag("auto")
                    Text("Italiano").tag("it")
                    Text("English").tag("en")
                }
                if Lang.detect() != Lang.current {
                    Text(L("La nuova lingua si applica al prossimo avvio di Stafir.")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(L("Sorgenti")) {
                Toggle(L("Libreria Foto del Mac"), isOn: $model.usePhotos)
                Text(L("Stafir legge la libreria di Foto (anche iCloud, se le foto sono sul Mac). Le modifiche (preferiti, cestino, album di Foto) avvengono solo con un comando che confermi tu."))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(model.folders, id: \.self) { f in
                    HStack {
                        Image(systemName: "folder")
                        Text(f).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(L("Togli")) { model.removeFolder(f) }
                    }
                }
                HStack {
                    Button(L("Aggiungi una cartella…")) { model.addFolder() }
                    Button(L("Aggiorna la libreria")) { model.scanAll() }.disabled(model.scanning != nil)
                }
                if let s = model.scanning { HStack { ProgressView().controlSize(.small); Text(s) } }
            }
            Section(L("Analisi (sul Mac, senza internet)")) {
                Text(L("%@ nel catalogo · da analizzare: %@", Fmt.count(model.total, "elemento", "elementi"), model.pendingAnalysis.formatted()))
                if !model.analysisStatus.isEmpty { Text(model.analysisStatus).foregroundStyle(.secondary) }
                Toggle(L("Analizza anche a batteria"), isOn: $model.analyzeOnBattery)
                Toggle(L("Metti in pausa l'analisi"), isOn: $model.analysisPaused)
                Button(L("Avvia l'analisi adesso")) { model.startAnalysis() }
                LabeledContent(L("Riconoscimento volti"), value: model.analyzer.faceModelAvailable ? L("attivo (Core ML, Neural Engine)") : L("non disponibile"))
                LabeledContent(L("Luoghi offline"), value: model.analyzer.geocoder.map { L("%@ città (GeoNames)", $0.count.formatted()) } ?? L("non disponibili"))
            }
            Section(L("Velocità")) {
                HStack {
                    Button(L("Misura la velocità")) { model.runSpeedTest() }.disabled(model.speedRunning != nil || model.total == 0)
                    if let s = model.speedRunning { ProgressView().controlSize(.small); Text(s).foregroundStyle(.secondary) }
                }
                ForEach(model.speedLines, id: \.self) { Text($0).font(.callout).textSelection(.enabled) }
            }
            Section("Privacy") {
                Text(L("Tutto resta sul Mac: Stafir non usa internet e non invia foto, volti o testi da nessuna parte. Il catalogo è in ~/Library/Application Support/Stafir."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: model.usePhotos) { _, on in if on { model.scanAll() } }
    }
}
