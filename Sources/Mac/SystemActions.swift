import AppKit
import Security

enum LaunchError: Error { case unverified }

enum SystemActions {
    /// NSWorkspace's name-based lookup can be influenced by an unrelated bundle.
    /// Only open the fixed Apple-signed bundle at a system path, with no arguments.
    static func verifiedURL(_ app: SystemApp) throws -> URL {
        let url = URL(fileURLWithPath: app.path, isDirectory: true)
        guard url.resolvingSymlinksInPath().path.hasPrefix("/System/") else { throw LaunchError.unverified }
        let requirementText = "anchor apple and identifier \"\(app.identifier)\""
        var requirement: SecRequirement?
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: 0)
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess,
              let code,
              SecRequirementCreateWithString(requirementText as CFString, flags, &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        else { throw LaunchError.unverified }
        return url
    }

    @MainActor
    static func launch(_ app: SystemApp) async throws {
        let url = try await Task.detached(priority: .userInitiated) { try verifiedURL(app) }.value
        try Task.checkCancellation()
        guard NSApp.isActive else { throw CancellationError() }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.addsToRecentItems = false
        config.createsNewApplicationInstance = false
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    @MainActor
    static func copy(_ text: String) -> Bool {
        // Explicit user action. Exclude the copy from Universal Clipboard.
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        return board.setString(text, forType: .string)
    }
}
