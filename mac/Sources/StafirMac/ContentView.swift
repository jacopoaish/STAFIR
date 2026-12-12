import SwiftUI
import StafirKit
import StafirStore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            ZStack {
                VStack(spacing: 0) {
                    if let p = model.pending { CommandCard(pending: p) }
                    if model.showsGrid { QueryChips() }
                    detail
                }
                if let i = model.viewerIndex { ViewerView(index: i).transition(.opacity) }
            }
            .overlay(alignment: .bottom) { Toast() }
        }
        .overlay {
            if let m = model.editing {
                Group { if m.isVideo { VideoEditorView(item: m) } else { PhotoEditorView(item: m) } }
                    .id(m.id).transition(.opacity)
            }
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: L("Cerca o chiedi: «cani al mare l'estate scorsa»"))
        .onChange(of: model.searchText) { _, _ in
            if !model.showsGrid && !model.searchText.isEmpty { model.sidebar = .library }
            model.searchChanged()
        }
        .onSubmit(of: .search) { model.refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if model.scanning != nil || (model.pendingAnalysis > 0 && !model.analysisStatus.isEmpty) {
                    ProgressView().controlSize(.small).help(model.scanning ?? model.analysisStatus)
                }
                if model.showsGrid {
                    Slider(value: $model.thumbSize, in: 80...320).frame(width: 110).help(L("Dimensione delle anteprime"))
                }
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
    }

    @ViewBuilder var detail: some View {
        switch model.sidebar {
        case .people: PeopleView()
        case .places: PlacesView()
        case .albums: AlbumsView()
        case .settings: SettingsView()
        default: GridView()
        }
    }

    var title: String {
        switch model.sidebar {
        case .library: return L("Libreria")
        case .favorites: return L("Preferiti")
        case .videos: return L("Video")
        case .screenshots: return L("Screenshot")
        case .people: return L("Persone")
        case .places: return L("Luoghi")
        case .albums: return L("Album")
        case .album(let id): return model.albums.first { $0.id == id }?.name ?? L("Album")
        case .person(let id): return model.people.first { $0.id == id }?.displayName ?? L("Persona")
        case .settings: return L("Impostazioni")
        }
    }

    var subtitle: String {
        if !model.selection.isEmpty { return Fmt.count(model.selection.count, "selezionato", "selezionati") }
        if model.showsGrid { return Fmt.count(model.items.count, "elemento", "elementi") }
        return ""
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        List(selection: Binding(get: { model.sidebar }, set: { if let v = $0 { model.sidebar = v } })) {
            Section("Stafir") {
                Label(L("Libreria"), systemImage: "photo.on.rectangle").tag(SidebarItem.library)
                Label(L("Preferiti"), systemImage: "heart").tag(SidebarItem.favorites)
                Label(L("Video"), systemImage: "video").tag(SidebarItem.videos)
                Label(L("Screenshot"), systemImage: "camera.viewfinder").tag(SidebarItem.screenshots)
                Label(L("Persone"), systemImage: "person.2").tag(SidebarItem.people)
                Label(L("Luoghi"), systemImage: "map").tag(SidebarItem.places)
            }
            Section(L("Album")) {
                Label(L("Tutti gli album"), systemImage: "rectangle.stack").tag(SidebarItem.albums)
                ForEach(model.albums) { a in
                    Label(a.name, systemImage: "rectangle.stack.fill").tag(SidebarItem.album(a.id))
                }
            }
            Section {
                Label(L("Impostazioni"), systemImage: "gearshape").tag(SidebarItem.settings)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                if let s = model.scanning { Text(s) }
                else if !model.analysisStatus.isEmpty { Text(model.analysisStatus) }
                Text("\(Fmt.count(model.total, "elemento", "elementi"))")
            }
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        }
    }
}

struct Toast: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let m = model.message {
            Text(m)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Capsule().fill(.regularMaterial))
                .shadow(radius: 6)
                .padding(.bottom, 20)
                .task(id: m) {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    if model.message == m { model.message = nil }
                }
        }
    }
}
