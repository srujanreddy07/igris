#if IGRIS_CONTROL
import AppKit
import Security

/// Read application names only from the standard installation folders.
/// A spoken string is a lookup key, never a filesystem path or URL scheme.
struct InstalledApp: Sendable, Equatable {
    let name: String
    let url: URL

    static var personal: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    static let systemFolders = ["/System/Applications", "/System/Applications/Utilities",
                                "/Applications", "/Applications/Utilities"]

    static var folders: [URL] {
        systemFolders.map { URL(fileURLWithPath: $0, isDirectory: true) } + [personal]
    }

    static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    static func matches(_ name: String, in apps: [InstalledApp]) -> [InstalledApp] {
        let target = key(name)
        guard !target.isEmpty else { return [] }
        let matches = apps.filter { key($0.name) == target }
        let exact = matches.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        return exact.count == 1 ? exact : matches
    }

    static func entries() -> [InstalledApp] {
        var result: [InstalledApp] = []
        for folder in folders {
            let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                      options: [.skipsHiddenFiles])) ?? []
            for item in urls where item.pathExtension.lowercased() == "app" {
                let name = item.deletingPathExtension().lastPathComponent
                if ["igris", "igriscontrol"].contains(key(name)) { continue }
                result.append(.init(name: name, url: item))
            }
        }
        return result
    }

    enum Issue: String, Error {
        case missing = "I couldn’t match an installed app or website. Use its full name."
        case duplicate = "I found more than one matching app. Please use the exact app name."
        case untrusted = "The app failed its location or signature check."
    }

    static let requirement = """
    anchor apple or (anchor apple generic and (certificate leaf[field.1.2.840.113635.100.6.1.9] or \
    (certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13])))
    """

    func verified() throws -> URL {
        guard Self.folders.contains(where: { $0.path == url.deletingLastPathComponent().path }),
              url.resolvingSymlinksInPath().path == url.path, url.pathExtension == "app",
              let bundle = Bundle(url: url), bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              let identifier = bundle.bundleIdentifier, !identifier.isEmpty else { throw Issue.untrusted }
        if let known = SupportedApp.allCases.first(where: { $0.identifier == identifier }) {
            guard url.path == known.path else { throw Issue.untrusted }
            return try SystemActions.verifiedURL(known)
        }
        var req: SecRequirement?
        var code: SecStaticCode?
        var details: CFDictionary?
        guard SecRequirementCreateWithString(Self.requirement as CFString, [], &req) == errSecSuccess, let req,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), req) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess,
              let info = details as? [String: Any], info[kSecCodeInfoIdentifier as String] as? String == identifier
        else { throw Issue.untrusted }
        return url
    }

    static func requested(_ phrase: String) -> String? {
        guard Command.parse(phrase) == .unsupportedApp else { return nil }
        var text = phrase.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for group in [["hey igris, ", "hey igris ", "igris, ", "igris "],
                      ["can you ", "could you ", "would you "], ["please "]] {
            if let p = group.first(where: { text.hasPrefix($0) }) { text.removeFirst(p.count) }
        }
        guard let prefix = ["open up ", "open ", "start ", "launch ", "switch to ", "bring up ", "go to ",
                            "take me to ", "pull up "].first(where: { text.hasPrefix($0) }) else { return nil }
        text.removeFirst(prefix.count)
        if let last = text.last, ".!?".contains(last) { text.removeLast() }
        for suffix in [" please", " for me"] where text.hasSuffix(suffix) { text.removeLast(suffix.count) }
        if text.hasPrefix("the ") { text.removeFirst(4) }
        if text.hasSuffix(" app") { text.removeLast(4) }
        guard !text.isEmpty, text.count <= 100, text.first?.isLetter == true || text.first?.isNumber == true,
              text.allSatisfy({ $0.isLetter || $0.isNumber || " .-+&".contains($0) }),
              !text.contains(".."), !text.contains(" then "), !text.contains(" and ") else { return nil }
        return text
    }

    static func resolve(_ name: String) throws -> InstalledApp {
        let matches = matches(name, in: entries())
        guard !matches.isEmpty else { throw Issue.missing }
        guard matches.count == 1 else { throw Issue.duplicate }
        return matches[0]
    }
}

struct SpokenDomain: Equatable, Sendable {
    let url: URL
    let browser: SupportedApp

    init?(_ name: String) {
        var host = name.lowercased()
        var selected = SupportedApp.safari
        for suffix in [" in google chrome", " in chrome", " in safari"] where host.hasSuffix(suffix) {
            selected = suffix == " in safari" ? .safari : .chrome
            host.removeLast(suffix.count)
            break
        }
        host = host.replacingOccurrences(of: " dot ", with: ".")
        let labels = host.components(separatedBy: ".")
        guard (2...6).contains(labels.count), host.count <= 100, let last = labels.last,
              ["com", "net", "org", "edu", "gov", "io", "ai", "co", "dev", "app", "me", "us", "in", "uk",
               "de", "ca", "au", "xyz", "tech", "news", "tv", "so"].contains(last),
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-" && !label.hasPrefix("xn--")
                      && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }), let url = URL(string: "https://" + host + "/"), url.host == host else { return nil }
        self.browser = selected
        self.url = url
    }
}

@MainActor
enum AppAccess {
    /// Bind a running process to a publisher and to the installation path.
    /// Activation never supplies an argument, URL or keystroke to that app.
    static func matches(_ running: NSRunningApplication, _ expected: SupportedApp) -> Bool {
        guard !running.isTerminated, running.bundleIdentifier == expected.identifier,
              let url = running.bundleURL else { return false }
        let locations = [expected.path] + (expected == .pyCharm ? ["/Applications/PyCharm.app"] : [])
        guard locations.contains(where: { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path ==
            url.resolvingSymlinksInPath().path }) else { return false }
        var code: SecCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: running.processIdentifier)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              let req = try? SystemActions.requirement(for: expected),
              SecCodeCheckValidity(code, [], req) == errSecSuccess, !running.isTerminated else { return false }
        return true
    }

    static func activate(_ app: SupportedApp, allowed: @MainActor () -> Bool) -> Bool {
        let candidates = NSRunningApplication.runningApplications(withBundleIdentifier: app.identifier)
        for candidate in candidates where matches(candidate, app) {
            guard !Task.isCancelled, allowed() else { return false }
            if candidate.isActive || candidate.activate(options: []) { return true }
        }
        return false
    }

    static func open(_ text: String, allowed: @escaping @MainActor () -> Bool) async throws -> String {
        guard let name = InstalledApp.requested(text) else { throw InstalledApp.Issue.missing }
        if let domain = SpokenDomain(name) {
            let browser = try await Task.detached(priority: .userInitiated) {
                try SystemActions.verifiedURL(domain.browser)
            }.value
            try Task.checkCancellation()
            guard allowed() else { throw CancellationError() }
            try await SystemActions.dispatch(browser, destination: domain.url)
            return domain.url.host ?? name
        }
        let app = try await Task.detached(priority: .userInitiated) {
            let item = try InstalledApp.resolve(name)
            _ = try item.verified()
            return item
        }.value
        try Task.checkCancellation()
        guard allowed() else { throw CancellationError() }
        try await SystemActions.dispatch(app.url)
        return app.name
    }
}
#endif
