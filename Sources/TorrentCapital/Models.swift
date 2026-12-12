import Foundation

struct TorrentFile: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let length: UInt64
    var included: Bool
    var progress: UInt64?
}
struct Preview: Decodable {
    let hash: String
    let name: String
    let files: [TorrentFile]
}
struct EngineSettings: Codable, Equatable {
    var destination: String
    var max_active: Int = 3
    var download_kib: UInt32 = 0
    var upload_kib: UInt32 = 0
}
struct Torrent: Decodable, Identifiable {
    let hash: String
    let name: String
    let destination: String
    let paused: Bool
    let position: Int
    let status: String
    let files: [TorrentFile]
    let error: String?
    let progress: UInt64
    let total: UInt64
    let uploaded: UInt64
    let download_speed: UInt64
    let upload_speed: UInt64
    let peers: Int
    let finished: Bool
    let eta: String?
    var id: String { hash }
    var fraction: Double { total > 0 ? min(1, Double(progress) / Double(total)) : 0 }
    var label: String {
        switch status {
        case "checking": return "Verificando"
        case "queued": return "Na fila"
        case "downloading": return "Baixando"
        case "seeding": return "Compartilhando"
        case "paused": return "Pausado"
        default: return "Precisa de atenção"
        }
    }
    var ratio: String { String(format: "%.2f", Double(uploaded) / Double(max(progress, 1))) }
}
struct Snapshot: Decodable { let torrents: [Torrent]; let settings: EngineSettings }
struct Empty: Decodable {}
struct Envelope<T: Decodable>: Decodable { let ok: Bool; let data: T?; let error: String? }
struct EngineError: LocalizedError { let message: String; var errorDescription: String? { message } }

func bytes(_ value: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .binary)
}
func speed(_ value: UInt64) -> String { "\(bytes(value))/s" }

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "Todos os torrents", downloading = "Baixando", queued = "Na fila", completed = "Concluídos", paused = "Pausados"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .all: return "square.stack.3d.up"
        case .downloading: return "arrow.down.circle"
        case .queued: return "clock"
        case .completed: return "checkmark.circle"
        case .paused: return "pause.circle"
        }
    }
    func includes(_ torrent: Torrent) -> Bool {
        switch self {
        case .all: return true
        case .downloading: return torrent.status == "downloading" || torrent.status == "checking"
        case .queued: return torrent.status == "queued"
        case .completed: return torrent.finished
        case .paused: return torrent.paused
        }
    }
}
