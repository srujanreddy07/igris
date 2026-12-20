#if IGRIS_CONTROL
import AppKit
import Darwin

@MainActor
final class PhoneFixture {
    var time = ContinuousClock.now
    var unlocked = true
    var launched: [OpenPlan] = []
    var typed: [String] = []
    var pauseLaunch = false
    var credential = ""
    var turn = 0
    static let host = "example.test.ts.net:8443"
    static let user = "test@example.org"
    static let ip = "100.100.45.1"
    static let json = """
    {"BackendState":"Running","Self":{"UserID":42,"DNSName":"example.test.ts.net.","Online":true},
     "Peer":{"a":{"OS":"iOS","UserID":42,"TailscaleIPs":["100.100.45.1","fd7a:115c:a1e0::5"]},
     "b":{"OS":"iOS","UserID":43,"TailscaleIPs":["100.100.45.2"]}},
     "User":{"42":{"LoginName":"test@example.org"}}}
    """
    let address: PhoneIdentity
    let files: PhoneGateway.Resources
    init() throws {
        address = try PhoneIdentity(status: Data(Self.json.utf8))
        files = .init(page: "<script nonce=\"__NONCE__\"></script>", capture: Data("ok".utf8))
    }

    func server(actions: Bool = true) -> PhoneGateway {
        let gateway = PhoneGateway(address: address, files: files, allowActions: actions, allowTyping: true, allowAI: false,
            unlocked: { self.unlocked }, now: { self.time }, launch: { plan, gate in
                if self.pauseLaunch { try await Task.sleep(for: .milliseconds(180)) }
                guard gate() else { throw CancellationError() }
                self.launched.append(plan)
            })
        gateway.prepareTest = { live in
            live.beginWriting = {
                TypingDestination(label: "Test editor", unchanged: { true }) { text, allowed in
                    guard allowed() else { throw DictatedPhrase.Issue.changed }
                    self.typed.append(text)
                }
            }
            live.openInstalled = { _, _ in throw InstalledApp.Issue.missing }
        }
        return gateway
    }

    func raw(_ path: String, _ payload: Data = Data(), extra: String = "") -> Data {
        let get = path == "/" || path == "/capture.js"
        var header = "\(get ? "GET" : "POST") \(path) HTTP/1.1\r\nHost: \(Self.host)\r\n"
        header += "Tailscale-User-Login: \(Self.user)\r\nX-Forwarded-For: \(Self.ip)\r\nX-Forwarded-Proto: https\r\n"
        if !get {
            header += "Origin: https://\(Self.host)\r\nX-Igris: 1\r\nContent-Type: application/octet-stream\r\n"
            if path == "/voice" { header += "X-Igris-Voice: pcm\r\n" }
            header += "Authorization: Bearer \(credential)\r\nX-Igris-Turn: \(turn)\r\n"
        }
        header += "Content-Length: \(payload.count)\r\n" + extra + "\r\n"
        return Data(header.utf8) + payload
    }

    func request(_ path: String, _ value: String = "") throws -> PhoneRequest {
        time += .seconds(1)
        turn += 1
        guard let request = try PhoneRequest.parse(raw(path, Data(value.utf8))) else { throw PhoneRequest.Bad.request }
        return request
    }

    func pair(_ gateway: PhoneGateway) async throws {
        let response = try await gateway.handle(request("/pair", gateway.pairing))
        guard let token = response.payload["token"] as? String, token.count == 64 else { throw PhoneRequest.Bad.request }
        credential = token
    }

    /// Raw TCP client confined to the test executable and IPv4 loopback.
    nonisolated static func send(_ data: Data, to port: UInt16) throws -> Data {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw PhoneRequest.Bad.request }
        defer { close(fd) }
        var timeout = timeval(tv_sec: 6, tv_usec: 0)
        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else { throw PhoneRequest.Bad.request }
        try data.withUnsafeBytes { buffer in
            var position = 0
            while position < data.count {
                let count = Darwin.send(fd, buffer.baseAddress!.advanced(by: position), min(data.count - position, 4096), 0)
                guard count > 0 else { throw PhoneRequest.Bad.request }
                position += count
            }
        }
        var response = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while response.count < 2_000_000 {
            let n = recv(fd, &buffer, buffer.count, 0)
            if n == 0 { return response }
            guard n > 0 else { throw PhoneRequest.Bad.request }
            response.append(contentsOf: buffer.prefix(n))
        }
        throw PhoneRequest.Bad.request
    }

    func network(_ listener: PhoneListener, path: String, payload: Data) async throws -> [String: Any] {
        turn += 1
        time += .seconds(1)
        let packet = raw(path, payload)
        guard let port = listener.port else { throw PhoneRequest.Bad.request }
        let response = try await Task.detached { try Self.send(packet, to: port) }.value
        guard response.starts(with: Data("HTTP/1.1 200".utf8)),
              let split = response.range(of: Data("\r\n\r\n".utf8)),
              let content = try JSONSerialization.jsonObject(with: response[split.upperBound...]) as? [String: Any] else {
            throw PhoneRequest.Bad.request
        }
        return content
    }

    static func audioTest() async throws {
        let test = try PhoneFixture()
        let start = ContinuousClock.now
        let gateway = test.server()
        let listener = PhoneListener()
        listener.handle = { await gateway.handle($0) }
        _ = try await listener.start()
        defer { gateway.disconnect(); listener.stop() }
        let pair = try await test.network(listener, path: "/pair", payload: Data(gateway.code.utf8))
        guard let token = pair["token"] as? String else { throw PhoneRequest.Bad.request }
        test.credential = token
        let bytes = try Data(contentsOf: URL(fileURLWithPath: ".build/control-sample.pcm"))
        let result = try await test.network(listener, path: "/voice", payload: bytes)
        guard test.launched == [OpenPlan(.chrome)], (result["speak"] as? String)?.contains("Chrome") == true else {
            throw PhoneRequest.Bad.request
        }
        guard let encoded = result["samples"] as? String, let audio = Data(base64Encoded: encoded),
              audio.count > 3000, audio.contains(where: { $0 != 0 }), let rate = result["rate"] as? Int else {
            throw NSError(domain: "Missing reply audio", code: 11)
        }
        print("Received", audio.count / 2, "spoken samples at", rate, "Hz")
        print("Paired over loopback, recognized synthetic speech, generated audio and one simulated launch in",
              start.duration(to: .now))
        print("Signed Tailscale app verified", PrivateRelay.checkInstallation(), "desktop available", DesktopGate.unlocked)
    }
}

private extension PhoneResponse {
    var payload: [String: Any] { (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:] }
}

extension Checks {
    @MainActor mutating func phone() async throws {
        let test = try PhoneFixture()
        let gateway = test.server()
        let user = test.address
        expect(user.origin == "https://example.test.ts.net:8443" && user.peers.count == 1, "Only own iPhone peers")
        let target = "http://127.0.0.1:53191"
        let state = """
        {"Foreground":{"xyz":{"TCP":{"8443":{"HTTPS":true}},"Web":{"example.test.ts.net:8443":{
        "Handlers":{"/":{"Proxy":"http://127.0.0.1:53191"}}}}}}}
        """
        expect((try? user.serveState(Data(state.utf8))) == nil, "Never replace a serving port")
        expect((try? user.serveState(Data(state.utf8), target: target)) == true, "Verify exact private proxy")
        let publicState = #"{"AllowFunnel":{"example.test.ts.net:8443":true}}"#
        expect((try? user.serveState(Data(publicState.utf8))) == nil, "Reject public exposure")
        expect((try? user.serveState(Data("{}".utf8))) == false, "Empty Serve configuration")
        let example = test.raw("/text", Data("hello".utf8))
        expect((try? PhoneRequest.parse(Data(example.dropLast()))) == nil, "Fragment still pending")
        expect((try? PhoneRequest.parse(example))?.body == Data("hello".utf8), "Complete bounded request")
        for extra in ["Authorization: Bearer other\r\n", "Content-Length: 0\r\n", "Transfer-Encoding: chunked\r\n",
                      "Expect: 100-continue\r\n", "X: \rBroken\r\n", "Upgrade: h2c\r\n", " Bad: value\r\n"] {
            expect((try? PhoneRequest.parse(test.raw("/state", extra: extra))) == nil, "Reject ambiguous headers")
        }
        expect((try? PhoneRequest.parse(example + example)) == nil, "No HTTP pipelining")
        expect((try? PhoneRequest.parse(test.raw("/text", Data(repeating: 65, count: 1201)))) == nil, "Text byte cap")
        expect((try? PhoneRequest.parse(test.raw("/voice", Data(repeating: 0, count: 960_001)))) == nil, "Audio byte cap")
        let page = try await gateway.handle(test.request("/"))
        expect(page.status == 200 && !page.nonce.isEmpty && !String(decoding: page.data, as: UTF8.self).contains("__NONCE__"),
               "Per-response CSP nonce")
        let unpaired = try await gateway.handle(test.request("/text", "Open Chrome"))
        expect(unpaired.status == 401 && test.launched.isEmpty, "No actions before pairing")
        let attempt = try test.request("/pair", gateway.code)
        for (key, value) in [("host","localhost"), ("origin","http://host"), ("tailscale-user-login","other"),
                             ("x-forwarded-proto","http"), ("x-forwarded-for","100.100.45.2"), ("x-forwarded-for","192.168.1.2")] {
            var fields = attempt.headers
            fields[key] = value
            let denied = await gateway.handle(.init(path: attempt.path, headers: fields, body: attempt.body))
            expect(denied.status == 403 && !gateway.paired, "Reject mismatched \(key)")
        }
        try await test.pair(gateway)
        let reuse = await gateway.handle(attempt)
        expect(gateway.paired && gateway.code.isEmpty && gateway.pairing.isEmpty && reuse.status == 403, "Single pairing only")
        let text = try test.request("/text", "Open Chrome")
        let response = await gateway.handle(text)
        let replay = await gateway.handle(text)
        expect(response.status == 200 && replay.status == 409 && test.launched == [OpenPlan(.chrome)], "One action per request")
        test.unlocked = false
        let locked = try await gateway.handle(test.request("/text", "Open PyCharm"))
        let typed = try await gateway.handle(test.request("/text", "Type Hello"))
        expect((locked.payload["actions"] as? Bool) == false && typed.status == 200 && test.typed.isEmpty &&
               test.launched.count == 1, "Lock blocks typing and opening")
        let answer = try await gateway.handle(test.request("/text", "six times seven"))
        let follow = try await gateway.handle(test.request("/text", "plus eight"))
        expect(answer.payload["reply"] as? String == "42" && follow.payload["reply"] as? String == "50",
               "Voice conversation continues on a locked Mac")
        test.unlocked = true
        _ = try await gateway.handle(test.request("/text", "Start typing"))
        _ = try await gateway.handle(test.request("/text", "Open PyCharm"))
        _ = try await gateway.handle(test.request("/text", "Stop typing"))
        expect(test.typed == ["Open PyCharm"] && test.launched.count == 1, "Literal remote dictation")
        test.pauseLaunch = true
        let deferred = try test.request("/text", "Open Calculator")
        let pending = Task { await gateway.handle(deferred) }
        try await Task.sleep(for: .milliseconds(40))
        test.unlocked = false
        _ = await pending.value
        expect(test.launched.count == 1, "Lock during verification stops launch")
        test.unlocked = true
        let late = try test.request("/text", "Open PyCharm")
        let job = Task { await gateway.handle(late) }
        try await Task.sleep(for: .milliseconds(40))
        _ = try await gateway.handle(test.request("/pause"))
        _ = await job.value
        expect(test.launched.count == 1 && gateway.paired, "Pause cancels a pending launch")
        test.time += .seconds(28_800)
        expect(!gateway.paired && !gateway.active, "Session expires")
        let limited = test.server()
        for _ in 1...5 { _ = try await limited.handle(test.request("/pair", "bad")) }
        expect(!limited.active, "Pairing closes after five incorrect attempts")
        let stale = test.server()
        test.time += .seconds(300)
        expect(!stale.active, "Short QR lifetime")
        let chat = test.server(actions: false)
        try await test.pair(chat)
        _ = try await chat.handle(test.request("/text", "Open Chrome"))
        expect(test.launched.count == 1, "Chat-only session")
        _ = try await chat.handle(test.request("/disconnect"))
        expect(!chat.active && !chat.paired, "Revocation clears session")
    }
}
#endif
