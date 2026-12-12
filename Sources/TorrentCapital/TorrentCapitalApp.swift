import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store?
    private var terminating = false
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard store?.ready == true else { return .terminateNow }
        guard !terminating else { return .terminateLater }
        terminating = true
        store?.stopPolling()
        Engine.shared.shutdown { result in
            if case .failure(let error) = result {
                let alert = NSAlert()
                alert.messageText = "Não foi possível salvar a sessão"
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: "Encerrar")
                alert.runModal()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct TorrentCapitalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup("TorrentCapital", id: "library") {
            ContentView().environmentObject(store)
                .frame(minWidth: 920, minHeight: 600)
                .task { delegate.store = store; await store.start() }
                .onOpenURL { store.openSource($0) }
        }
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandGroup(after: .appInfo) { CheckForUpdates() }
            CommandGroup(replacing: .newItem) {
                Button("Adicionar magnet link…") { store.source = ""; store.showAdd = true }.keyboardShortcut("n").disabled(!store.ready)
                Button("Abrir arquivo .torrent…") { store.chooseTorrent() }.keyboardShortcut("o").disabled(!store.ready)
            }
            CommandMenu("Transferências") {
                Button("Pausar todas") { store.pauseAll() }.disabled(!store.ready)
                Button("Retomar todas") { store.resumeAll() }.disabled(!store.ready)
            }
        }
        Settings { SettingsView().environmentObject(store) }
    }
}
