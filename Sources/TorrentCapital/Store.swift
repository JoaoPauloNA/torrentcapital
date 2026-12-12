import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
final class Store: ObservableObject {
    @Published var torrents: [Torrent] = []
    @Published var settings = EngineSettings(destination: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!.path)
    @Published var ready = false
    @Published var starting = false
    @Published var error: String?
    @Published var selected: String?
    @Published var filter: LibraryFilter = .all
    @Published var search = ""
    @Published var showAdd = false
    @Published var source = ""
    @Published var busy: Set<String> = []
    private var polling: Task<Void, Never>?
    private let engine = Engine.shared

    var filtered: [Torrent] { torrents.filter { filter.includes($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) } }
    var current: Torrent? { torrents.first { $0.id == selected } }
    var totalDown: UInt64 { torrents.reduce(0) { $0 + $1.download_speed } }
    var totalUp: UInt64 { torrents.reduce(0) { $0 + $1.upload_speed } }

    func start() async {
        guard !ready, !starting else { return }
        starting = true
        defer { starting = false }
        do {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent("TorrentCapital", isDirectory: true)
            apply(try await engine.request(["op": "init", "root": support.path, "destination": settings.destination], as: Snapshot.self))
            ready = true
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { break }
                    await self?.refresh()
                }
            }
        } catch { self.error = error.localizedDescription }
    }
    private func apply(_ snapshot: Snapshot) {
        torrents = snapshot.torrents; settings = snapshot.settings
        if let selected, !torrents.contains(where: { $0.id == selected }) { self.selected = nil }
    }
    func refresh() async {
        do { apply(try await engine.request(["op": "snapshot"], as: Snapshot.self)) }
        catch { self.error = error.localizedDescription; polling?.cancel() }
    }
    func action(_ op: String, torrent: Torrent, extra: [String: Any] = [:]) {
        guard !busy.contains(torrent.id) else { return }
        busy.insert(torrent.id)
        Task {
            defer { busy.remove(torrent.id) }
            do {
                var request: [String: Any] = ["op": op, "hash": torrent.hash]
                request.merge(extra) { _, new in new }
                let _: Empty = try await engine.request(request)
                await refresh()
            } catch { self.error = error.localizedDescription }
        }
    }
    func inspect(_ source: String) async throws -> Preview { try await engine.request(["op": "inspect", "source": source.trimmingCharacters(in: .whitespacesAndNewlines)]) }
    func add(_ preview: Preview, files: Set<Int>, destination: String, paused: Bool) async throws {
        let _: Empty = try await engine.request(["op": "add", "hash": preview.hash, "files": files.sorted(), "destination": destination, "paused": paused])
        await refresh(); selected = preview.hash; filter = .all
    }
    func saveSettings(_ settings: EngineSettings) async throws {
        let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings))
        let _: Empty = try await engine.request(["op": "settings", "settings": payload])
        await refresh()
    }
    func openSource(_ url: URL) {
        source = url.isFileURL ? url.path : url.absoluteString
        showAdd = true
    }
    func chooseTorrent() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent") ?? .data]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { openSource(url) }
    }
    func reveal(_ torrent: Torrent) { NSWorkspace.shared.open(URL(fileURLWithPath: torrent.destination)) }
    func pauseAll() { for torrent in torrents where !torrent.paused { action("pause", torrent: torrent) } }
    func resumeAll() { for torrent in torrents where torrent.paused { action("resume", torrent: torrent) } }
    func stopPolling() { polling?.cancel() }
}

@MainActor
func chooseFolder(current: String) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
    panel.directoryURL = URL(fileURLWithPath: current)
    panel.prompt = "Escolher pasta"
    return panel.runModal() == .OK ? panel.url?.path : nil
}
