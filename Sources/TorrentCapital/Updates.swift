import SwiftUI
import Sparkle

@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()
    let controller: SPUStandardUpdaterController
    @Published var canCheck = false
    @Published var automaticChecks = true {
        didSet { controller.updater.automaticallyChecksForUpdates = automaticChecks }
    }
    @Published var automaticDownloads = true {
        didSet { controller.updater.automaticallyDownloadsUpdates = automaticDownloads }
    }
    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        automaticChecks = controller.updater.automaticallyChecksForUpdates
        automaticDownloads = controller.updater.automaticallyDownloadsUpdates
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }
    func check() { controller.checkForUpdates(nil) }
}
struct CheckForUpdates: View {
    @ObservedObject private var updates = Updates.shared
    var body: some View {
        Button("Buscar atualizações…") { updates.check() }.disabled(!updates.canCheck)
    }
}
