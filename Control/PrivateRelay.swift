#if IGRIS_CONTROL
import Foundation
import Security

/// No shell, PATH lookup or user-supplied command line. Only the signed
/// standalone macOS application can publish the temporary loopback listener.
@MainActor
final class PrivateRelay {
    private nonisolated static let path = "/Applications/Tailscale.app"
    private var running: Process?
    private var checking: Process?
    private var cancelled = false
    var serving: Bool { !cancelled && running?.isRunning == true }

    private nonisolated static func verified() -> Bool {
        let bundle = URL(fileURLWithPath: path, isDirectory: true)
        let executable = bundle.appendingPathComponent("Contents/MacOS/Tailscale")
        guard executable.resolvingSymlinksInPath().path == executable.path,
              Bundle(url: bundle)?.executableURL?.path == executable.path else { return false }
        let policy = """
        anchor apple generic and identifier "io.tailscale.ipn.macsys" and \
        certificate leaf[subject.OU] = "W5364U7YZB" and \
        certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate 1[field.1.2.840.113635.100.6.2.6]
        """
        var requirement: SecRequirement?
        var code: SecStaticCode?
        guard SecRequirementCreateWithString(policy as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
    }

    private enum Query {
        case identity, status, publish(UInt16)
        var args: [String] {
            switch self {
            case .identity: ["status", "--json"]
            case .status: ["serve", "status", "--json"]
            case .publish(let port): ["serve", "--https=8443", PrivateRelay.target(port)]
            }
        }
    }

    private nonisolated static func target(_ port: UInt16) -> String { "http://127.0.0.1:\(port)" }

    private func spawn(_ operation: Query, output: Pipe? = nil) async throws -> Process {
        guard !cancelled, await Task.detached(priority: .utility, operation: { Self.verified() }).value
        else { throw PhoneIssue.installation }
        try Task.checkCancellation()
        guard !cancelled else { throw CancellationError() }
        let child = Process()
        child.executableURL = URL(fileURLWithPath: Self.path + "/Contents/MacOS/Tailscale")
        child.arguments = operation.args
        child.environment = ["TAILSCALE_BE_CLI": "1", "TERM": "xterm", "SHLVL": "1",
                             "PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        child.standardInput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        if let output { child.standardOutput = output }
        else { child.standardOutput = FileHandle.nullDevice }
        try child.run()
        return child
    }

    private func read(_ operation: Query) async throws -> Data {
        let pipe = Pipe()
        let child = try await spawn(operation, output: pipe)
        checking = child
        let input = pipe.fileHandleForReading
        let reader = Task.detached(priority: .utility) {
            var data = Data()
            while let next = try input.read(upToCount: 32768), !next.isEmpty {
                guard data.count + next.count <= 2_097_152 else { throw PhoneIssue.status }
                data.append(next)
            }
            return data
        }
        defer {
            if child.isRunning { child.terminate() }
            checking = nil
            reader.cancel()
            try? input.close()
        }
        for _ in 0..<120 {
            try Task.checkCancellation()
            guard !cancelled else { throw CancellationError() }
            if !child.isRunning {
                guard child.terminationStatus == 0 else { throw PhoneIssue.offline }
                return try await reader.value
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw PhoneIssue.offline
    }

    func identity() async throws -> PhoneIdentity {
        let user = try await PhoneIdentity(status: read(.identity))
        _ = try await user.serveState(read(.status))
        return user
    }

    func publish(_ port: UInt16, address: PhoneIdentity) async throws {
        guard !cancelled, running == nil, port > 0 else { throw PhoneIssue.status }
        running = try await spawn(.publish(port))
        for _ in 0..<6 {
            try await Task.sleep(for: .milliseconds(600))
            guard serving else { throw PhoneIssue.serve }
            let data = try await read(.status)
            if try address.serveState(data, target: Self.target(port)), serving { return }
        }
        throw PhoneIssue.serve
    }

    func stop() {
        cancelled = true
        if let checking, checking.isRunning { checking.terminate() }
        if let running, running.isRunning { running.interrupt() }
        running = nil
    }

    #if TESTING
    static func checkInstallation() -> Bool { verified() }
    #endif
}
#endif
