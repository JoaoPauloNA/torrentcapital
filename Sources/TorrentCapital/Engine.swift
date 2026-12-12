import Foundation
import TorrentCapitalBridge

/// FFI always runs away from the main actor. Metadata resolution can coexist with polling.
final class Engine: @unchecked Sendable {
    static let shared = Engine()
    private let queue = DispatchQueue(label: "app.torrentcapital.engine", qos: .utility, attributes: .concurrent)
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var closing = false

    func request<T: Decodable>(_ payload: [String: Any], as type: T.Type = T.self) async throws -> T {
        let data = try JSONSerialization.data(withJSONObject: payload)
        let text = String(decoding: data, as: UTF8.self)
        let response: Data = try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            guard !closing else { lock.unlock(); continuation.resume(throwing: EngineError(message: "O app está encerrando.")); return }
            group.enter()
            lock.unlock()
            queue.async { [self] in
                defer { group.leave() }
                do { continuation.resume(returning: try Self.call(text)) }
                catch { continuation.resume(throwing: error) }
            }
        }
        let envelope = try JSONDecoder().decode(Envelope<T>.self, from: response)
        guard envelope.ok, let value = envelope.data else { throw EngineError(message: envelope.error ?? "Resposta vazia do motor.") }
        return value
    }
    private static func call(_ text: String) throws -> Data {
        try text.withCString { input in
            guard let output = torrentcapital_call(input) else { throw EngineError(message: "O motor não respondeu.") }
            defer { torrentcapital_free(output) }
            return Data(String(cString: output).utf8)
        }
    }
    func shutdown(completion: @escaping (Result<Void, Error>) -> Void) {
        lock.lock(); closing = true; lock.unlock()
        group.notify(queue: queue) {
            let result = Result { () throws -> Void in
                let data = try Self.call("{\"op\":\"stop\"}")
                let envelope = try JSONDecoder().decode(Envelope<Empty>.self, from: data)
                guard envelope.ok else { throw EngineError(message: envelope.error ?? "Não foi possível salvar a sessão.") }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
