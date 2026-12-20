#if IGRIS_CONTROL
import Foundation
import Network

struct PhoneIdentity: Sendable {
    let host: String
    let login: String
    let peers: [Set<String>]
    var authority: String { "\(host):8443" }
    var origin: String { "https://\(authority)" }

    init(status: Data) throws {
        guard let data = try? JSONSerialization.jsonObject(with: status) as? [String: Any],
              data["BackendState"] as? String == "Running",
              let me = data["Self"] as? [String: Any], me["Online"] as? Bool != false,
              let userID = me["UserID"] as? NSNumber, userID.int64Value > 0,
              let users = data["User"] as? [String: [String: Any]],
              let login = users[userID.stringValue]?["LoginName"] as? String,
              (1...320).contains(login.utf8.count), login.utf8.allSatisfy({ (33...126).contains($0) }),
              let name = me["DNSName"] as? String else { throw PhoneIssue.offline }
        let host = (name.hasSuffix(".") ? String(name.dropLast()) : name).lowercased()
        let parts = host.components(separatedBy: ".")
        guard host.hasSuffix(".ts.net"), parts.count >= 4, host.count <= 253, parts.allSatisfy({ label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { throw PhoneIssue.dns }
        self.host = host
        self.login = login
        var ios: [Set<String>] = []
        for peer in ((data["Peer"] as? [String: [String: Any]]) ?? [:]).values {
            guard peer["UserID"] as? NSNumber == userID, (peer["OS"] as? String)?.lowercased() == "ios",
                  let ips = peer["TailscaleIPs"] as? [String] else { continue }
            let group = Set(ips.compactMap(Self.vpnIP))
            if !group.isEmpty { ios.append(group) }
        }
        peers = ios
    }

    private static func vpnIP(_ value: String) -> String? {
        if let ipv4 = IPv4Address(value) {
            let bytes = Array(ipv4.rawValue)
            if bytes[0] == 100 && (64...127).contains(bytes[1]) { return ipv4.debugDescription }
        } else if let ipv6 = IPv6Address(value), !value.contains("%"),
                  ipv6.rawValue.starts(with: [0xfd, 0x7a, 0x11, 0x5c, 0xa1, 0xe0]) {
            return ipv6.debugDescription
        }
        return nil
    }

    func admit(_ request: PhoneRequest) -> String? {
        let h = request.headers
        guard h["host"]?.lowercased() == authority, h["x-forwarded-proto"] == "https",
              h["tailscale-user-login"] == login,
              let source = h["x-forwarded-for"], let ip = Self.vpnIP(source),
              peers.isEmpty || peers.contains(where: { $0.contains(ip) }) else { return nil }
        return ip
    }

    /// Never replace an existing service or attach to a public listener.
    func serveState(_ data: Data, target: String? = nil) throws -> Bool {
        let raw = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        if raw is NSNull { return false }
        guard let config = raw as? [String: Any] else { throw PhoneIssue.status }
        let foreground = config["Foreground"] as? [String: [String: Any]] ?? [:]
        var found = false
        for item in [config] + Array(foreground.values) {
            let tcp = item["TCP"] as? [String: [String: Any]] ?? [:]
            let web = item["Web"] as? [String: [String: Any]] ?? [:]
            let publicPorts = item["AllowFunnel"] as? [String: Bool] ?? [:]
            if publicPorts.contains(where: { $0.key.hasSuffix(":8443") && $0.value }) { throw PhoneIssue.occupied }
            guard tcp["8443"] != nil || web.keys.contains(where: { $0.hasSuffix(":8443") }) else { continue }
            guard let target, !found, tcp["8443"]?["HTTPS"] as? Bool == true,
                  let handlers = web[authority]?["Handlers"] as? [String: [String: Any]],
                  handlers.count == 1, handlers["/"]?["Proxy"] as? String == target else { throw PhoneIssue.occupied }
            found = true
        }
        return found
    }
}

enum PhoneIssue: String, Error {
    case installation = "Install and open the signed standalone Tailscale app in Applications."
    case offline = "Connect Tailscale on both devices using the same account. Check Network Extensions on the Mac."
    case dns = "Enable MagicDNS and HTTPS certificates in Tailscale, then try again."
    case status = "Couldn’t verify the private Tailscale service. Check your connection."
    case occupied = "Tailscale port 8443 is already in use. I left the existing service unchanged."
    case serve = "Enable HTTPS certificates for your Tailscale network, then try again. Keep public sharing off."
    case interrupted = "The private connection closed. Pair again to continue."
    case expired = "Pairing expired or was cancelled. Create a fresh code."
}
#endif
