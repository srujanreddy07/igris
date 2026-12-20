import AppKit
import Security

enum LaunchError: Error { case unverified(SupportedApp), invalidSite }

enum SystemActions {
    /// Check a fixed identity including the publisher for downloaded apps.
    /// Neither a launch request nor a model completion can change these strings.
    static func requirement(for app: SupportedApp) throws -> SecRequirement {
        var text = "identifier \"\(app.identifier)\" and "
        if let team = app.team {
            text += """
            anchor apple generic and (certificate leaf[field.1.2.840.113635.100.6.1.9] or \
            (certificate 1[field.1.2.840.113635.100.6.2.6] and \
            certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = "\(team)"))
            """
        } else {
            text += "anchor apple"
        }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
              let requirement else { throw LaunchError.unverified(app) }
        return requirement
    }

    static func verify(_ url: URL, as app: SupportedApp) throws {
        var code: SecStaticCode?
        let requirement = try requirement(for: app)
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
        else { throw LaunchError.unverified(app) }
        if let team = app.team {
            var details: CFDictionary?
            let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
            guard SecCodeCopySigningInformation(code, flags, &details) == errSecSuccess,
                  let info = details as? [String: Any],
                  info[kSecCodeInfoTeamIdentifier as String] as? String == team
            else { throw LaunchError.unverified(app) }
        }
    }

    static func verifiedURL(_ app: SupportedApp) throws -> URL {
        let url = URL(fileURLWithPath: app.path, isDirectory: true)
        let resolved = url.resolvingSymlinksInPath().path
        var approvedFolder = resolved.hasPrefix("/Applications/")
        #if IGRIS_CONTROL
        if app == .pyCharm && resolved == InstalledApp.personal.appendingPathComponent("PyCharm.app").path { approvedFolder = true }
        #endif
        guard app.team == nil ? resolved.hasPrefix("/System/") : (resolved == app.path && approvedFolder)
        else { throw LaunchError.unverified(app) }
        try verify(url, as: app)
        return url
    }

    /// Verify the whole group before starting any app. A cancellation during
    /// verification or between launches prevents any remaining dispatches.
    @MainActor
    static func launch(_ plan: OpenPlan, allowed: @MainActor (_ first: Bool) -> Bool) async throws {
        #if IGRIS_CONTROL
        if let app = plan.singleApp, AppAccess.activate(app, allowed: { allowed(true) }) { return }
        #endif
        let urls = try await withThrowingTaskGroup(of: (Int, URL).self) { group in
            for (index, app) in plan.apps.enumerated() {
                group.addTask(priority: .userInitiated) {
                    try Task.checkCancellation()
                    return (index, try verifiedURL(app))
                }
            }
            var verified: [(Int, URL)] = []
            for try await item in group { verified.append(item) }
            return verified.sorted { $0.0 < $1.0 }.map(\.1)
        }
        for (index, url) in urls.enumerated() {
            try Task.checkCancellation()
            guard allowed(index == 0) else { throw CancellationError() }
            if let web = plan.web {
                guard let destination = web.url, destination.scheme == "https", plan.apps == [web.browser]
                else { throw LaunchError.invalidSite }
                try await dispatch(url, destination: destination)
            } else {
                try await dispatch(url)
            }
        }
    }

    @MainActor
    static func dispatch(_ url: URL, destination: URL? = nil) async throws {
        try Task.checkCancellation()
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.addsToRecentItems = false
        config.createsNewApplicationInstance = false
        config.allowsRunningApplicationSubstitution = false
        if let destination {
            guard destination.scheme == "https", destination.host != nil else { throw LaunchError.invalidSite }
            _ = try await NSWorkspace.shared.open([destination], withApplicationAt: url, configuration: config)
        } else {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    static func failure(_ error: Error, plan: OpenPlan) -> String {
        if error is CancellationError { return "Opening cancelled." }
        if case LaunchError.unverified(let app) = error {
            return "I couldn’t verify \(app.rawValue). Check that it’s installed and signed."
        }
        return "I couldn’t finish opening \(plan.title)."
    }

    @MainActor
    static func copy(_ text: String) -> Bool {
        // Explicit user action. Exclude the copy from Universal Clipboard.
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        return board.setString(text, forType: .string)
    }
}
