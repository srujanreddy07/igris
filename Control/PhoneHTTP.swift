#if IGRIS_CONTROL
import Foundation
@preconcurrency import Network

/// Only a signed local Tailscale Serve proxy connects to this HTTP listener in
/// normal use. Account, origin, one-time pairing and session checks are separate.
struct PhoneRequest: Sendable {
    let path: String
    let headers: [String: String]
    let body: Data
    static let maxHeaders = 16_384
    static let maxAudio = 960_000
    enum Bad: Error { case request }

    static func parse(_ data: Data) throws -> Self? {
        guard data.count <= maxAudio + maxHeaders else { throw Bad.request }
        guard let split = data.prefix(maxHeaders).range(of: Data("\r\n\r\n".utf8)) else {
            if data.count >= maxHeaders { throw Bad.request }
            return nil
        }
        let metadata = data[..<split.lowerBound]
        guard metadata.allSatisfy({ (32...126).contains($0) || $0 == 10 || $0 == 13 }),
              let header = String(data: metadata, encoding: .ascii) else { throw Bad.request }
        var lines = header.components(separatedBy: "\r\n")
        let top = lines.removeFirst().components(separatedBy: " ")
        guard top.count == 3, top[2] == "HTTP/1.1", lines.count <= 80 else { throw Bad.request }
        let path = top[1]
        let get = ["/", "/capture.js"].contains(path)
        let post = ["/pair", "/state", "/voice", "/text", "/pause", "/disconnect"].contains(path)
        guard (get && top[0] == "GET") || (post && top[0] == "POST") else { throw Bad.request }
        var fields: [String: String] = [:]
        for line in lines {
            guard let i = line.firstIndex(of: ":"), !line.isEmpty, i > line.startIndex,
                  !line.contains("\n"), !line.contains("\r") else { throw Bad.request }
            let key = line[..<i].lowercased()
            guard key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
                  fields[key] == nil, !["transfer-encoding", "upgrade", "content-encoding", "expect"].contains(key)
            else { throw Bad.request }
            fields[key] = String(line[line.index(after: i)...]).trimmingCharacters(in: .whitespaces)
        }
        let raw = fields["content-length"] ?? "0"
        let max = path == "/voice" ? maxAudio : (path == "/text" ? Command.maximumBytes : 128)
        guard let count = Int(raw), count >= 0, String(count) == raw, count <= max,
              (!get || count == 0), !post || (fields["content-type"]?.lowercased() == "application/octet-stream" &&
              fields["x-igris"] == "1"), data.count <= split.upperBound + count else { throw Bad.request }
        if data.count < split.upperBound + count { return nil }
        return Self(path: path, headers: fields, body: Data(data[split.upperBound...]))
    }
}

struct PhoneResponse: Sendable {
    let status: Int
    let mime: String
    let data: Data
    var nonce = ""

    static func json(_ value: [String: Any], status: Int = 200) -> Self {
        .init(status: status, mime: "application/json",
              data: (try? JSONSerialization.data(withJSONObject: value)) ?? Data("{}".utf8))
    }

    static func error(_ status: Int, _ message: String = "Request declined.") -> Self {
        json(["error": message], status: status)
    }

    var bytes: Data {
        let fields = [
            "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")",
            "Content-Type: \(mime); charset=utf-8", "Content-Length: \(data.count)",
            "Cache-Control: no-store", "Referrer-Policy: no-referrer", "X-Content-Type-Options: nosniff",
            "Cross-Origin-Resource-Policy: same-origin", "X-Frame-Options: DENY",
            "Permissions-Policy: microphone=(self), camera=(), geolocation=()",
            "Content-Security-Policy: default-src 'none'; script-src 'nonce-\(nonce)' 'self'; style-src 'nonce-\(nonce)'; connect-src 'self'; worker-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
            "Connection: close", "", ""
        ]
        return Data(fields.joined(separator: "\r\n").utf8) + data
    }
}

/// One HTTP request per connection. Bind the ephemeral port explicitly to
/// IPv4 loopback. Never listen on the LAN, a VPN interface, or a wildcard.
@MainActor
final class PhoneListener {
    private final class Client {
        let connection: NWConnection
        var data = Data()
        var deadline: Task<Void, Never>?
        var work: Task<Void, Never>?
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private var clients: [UUID: Client] = [:]
    private var listener: NWListener?
    private(set) var port: UInt16?
    var handle: (@MainActor (PhoneRequest) async -> PhoneResponse)?
    var onFailure: (@MainActor () -> Void)?
    private let queue = DispatchQueue(label: "Igris.Phone.Loopback")

    func start() async throws -> UInt16 {
        guard listener == nil else { throw PhoneRequest.Bad.request }
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: options)
        listener = server
        server.stateUpdateHandler = { [weak self, weak server] state in
            Task { @MainActor in
                guard let self, let server, self.listener === server else { return }
                switch state {
                case .ready: self.port = server.port?.rawValue
                case .failed, .cancelled: self.stop(); self.onFailure?()
                default: break
                }
            }
        }
        server.newConnectionHandler = { [weak self, weak server] connection in
            Task { @MainActor in
                guard let self, let server, self.listener === server else { connection.cancel(); return }
                self.accept(connection)
            }
        }
        server.start(queue: queue)
        for _ in 0..<150 {
            try Task.checkCancellation()
            guard listener === server else { throw CancellationError() }
            if let port, port != 0 { return port }
            try await Task.sleep(for: .milliseconds(20))
        }
        stop()
        throw PhoneRequest.Bad.request
    }

    func stop() {
        handle = nil
        listener?.cancel()
        listener = nil
        port = nil
        for id in Array(clients.keys) { close(id) }
    }

    private func accept(_ connection: NWConnection) {
        guard clients.count < 8, case .hostPort(let host, _) = connection.endpoint,
              case .ipv4(let address) = host, address == IPv4Address.loopback else {
            connection.cancel()
            return
        }
        let id = UUID()
        let client = Client(connection)
        clients[id] = client
        bound(id, seconds: 12)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: Task { @MainActor in self?.close(id) }
            default: break
            }
        }
        connection.start(queue: queue)
        receive(id)
    }

    private func bound(_ id: UUID, seconds: Int) {
        clients[id]?.deadline?.cancel()
        clients[id]?.deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.close(id)
        }
    }

    private func close(_ id: UUID) {
        guard let client = clients.removeValue(forKey: id) else { return }
        client.deadline?.cancel()
        client.work?.cancel()
        client.connection.cancel()
    }

    private func receive(_ id: UUID) {
        clients[id]?.connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, end, error in
            Task { @MainActor in
                guard let self, let client = self.clients[id] else { return }
                guard error == nil, let data, !data.isEmpty else { self.close(id); return }
                client.data.append(data)
                do {
                    if let request = try PhoneRequest.parse(client.data) {
                        client.data.removeAll()
                        self.bound(id, seconds: 50)
                        client.work = Task { [weak self] in
                            guard let self, !Task.isCancelled, let handle = self.handle else { self?.close(id); return }
                            let response = await handle(request)
                            self.send(response, id: id)
                        }
                    } else if !end { self.receive(id) }
                    else { self.close(id) }
                } catch { self.send(.error(400), id: id) }
            }
        }
    }

    private func send(_ response: PhoneResponse, id: UUID) {
        guard !Task.isCancelled, let client = clients[id] else { close(id); return }
        client.connection.send(content: response.bytes, contentContext: .finalMessage, isComplete: true,
                               completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.close(id) }
        })
    }
}
#endif
