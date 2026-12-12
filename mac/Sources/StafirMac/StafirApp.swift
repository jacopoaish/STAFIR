import SwiftUI
import AppKit
import StafirKit
import StafirStore

@main
@MainActor
enum Entry {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--self-test"), args.count > i + 2 {
            exit(SelfTest.run(fixtures: URL(fileURLWithPath: args[i + 1]), out: URL(fileURLWithPath: args[i + 2])))
        }
        if let i = args.firstIndex(of: "--ui-shots"), args.count > i + 2 {
            UIShots.database = args[i + 1]
            UIShots.outDir = URL(fileURLWithPath: args[i + 2])
        }
        StafirApp.main()
    }
}

/** Oggetti condivisi dall'app: catalogo, analisi, modello. */
@MainActor
enum Shared {
    static let model: AppModel = {
        let store: Store
        do { store = try Store(path: UIShots.database ?? AppPaths.database.path) }
        catch { store = try! Store.inMemory() }
        let analyzer = Analyzer(geocoder: OfflineGeocoder(url: AppPaths.cities), faceModelURL: AppPaths.faceModel)
        return AppModel(store: store, analyzer: analyzer)
    }()
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            let m = Shared.model
            if UIShots.outDir != nil { await UIShots.run(m); return }
            if m.usePhotos || !m.folders.isEmpty { m.scanAll() }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct StafirApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Shared.model

    var body: some Scene {
        WindowGroup("Stafir") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1300, height: 850)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Aggiungi una cartella…") { model.addFolder() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Aggiorna la libreria") { model.scanAll() }.keyboardShortcut("r", modifiers: .command)
            }
            CommandGroup(after: .pasteboard) {
                Button("Seleziona tutte le foto") { model.selection = Set(model.items.map(\.id)) }.keyboardShortcut("a", modifiers: [.command, .option])
                Button("Deseleziona") { model.selection.removeAll() }.keyboardShortcut("d", modifiers: .command)
            }
            CommandMenu("Vista") {
                Button("Anteprime più grandi") { model.thumbSize = min(model.thumbSize + 30, 320) }.keyboardShortcut("+", modifiers: .command)
                Button("Anteprime più piccole") { model.thumbSize = max(model.thumbSize - 30, 80) }.keyboardShortcut("-", modifiers: .command)
                Divider()
                Button("Apri la selezione") { if let f = model.selectedItems.first { model.open(f) } }.keyboardShortcut(.downArrow, modifiers: .command)
            }
        }
        Settings {
            SettingsView().environmentObject(model).frame(width: 560, height: 520)
        }
    }
}
