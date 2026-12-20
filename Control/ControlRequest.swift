#if IGRIS_CONTROL
import Foundation

/// This target has a short, explicit vocabulary. Speech never supplies a
/// menu path or control identifier. Text insertion is limited to TextEdit.
struct ControlRequest: Equatable {
    enum Action: Equatable {
        case newTab, newWindow, nextTab, previousTab, back, forward, zoomIn, zoomOut, newDocument
        case insert(String)
    }

    struct Menu: Equatable {
        let title: String
        let item: String
        init(_ title: String, _ item: String) { self.title = title; self.item = item }
    }

    let action: Action
    let requestedApp: SupportedApp?

    static func parse(_ text: String) -> ControlRequest? {
        guard Command.parse(text) != .invalid else { return nil }
        let raw = text.trimmingCharacters(in: .whitespaces)
        if raw.lowercased().hasPrefix("type ") {
            let value = String(raw.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, value.count <= 100, value.utf8.count <= 240, PromptText.scrub(value) == value else { return nil }
            return ControlRequest(action: .insert(value), requestedApp: .textEdit)
        }
        var phrase = SpokenText.control(raw)
        var requestedApp: SupportedApp?
        for (suffix, app) in [(" in google chrome", SupportedApp.chrome), (" in chrome", .chrome), (" in safari", .safari),
                              (" in textedit", .textEdit), (" in text edit", .textEdit)] where phrase.hasSuffix(suffix) {
            requestedApp = app
            phrase.removeLast(suffix.count)
            break
        }
        let action: Action
        switch phrase {
        case "new tab", "open new tab", "open a new tab", "click new tab": action = .newTab
        case "new window", "open a new window", "click new window": action = .newWindow
        case "next tab", "switch to next tab", "switch to the next tab": action = .nextTab
        case "previous tab", "switch to previous tab", "switch to the previous tab": action = .previousTab
        case "browser back", "click back", "go back a page": action = .back
        case "browser forward", "click forward", "go forward a page": action = .forward
        case "zoom in", "click zoom in": action = .zoomIn
        case "zoom out", "click zoom out": action = .zoomOut
        case "new document", "open a new document", "click new document": action = .newDocument
        default: return nil
        }
        return ControlRequest(action: action, requestedApp: requestedApp)
    }

    func menu(for app: SupportedApp) -> Menu? {
        guard requestedApp == nil || requestedApp == app else { return nil }
        if app == .textEdit { return action == .newDocument ? Menu("File", "New") : nil }
        guard app == .chrome || app == .safari else { return nil }
        switch action {
        case .newTab: return Menu("File", "New Tab")
        case .newWindow: return Menu("File", "New Window")
        case .back: return Menu("History", "Back")
        case .forward: return Menu("History", "Forward")
        case .zoomIn: return Menu("View", "Zoom In")
        case .zoomOut: return Menu("View", "Zoom Out")
        case .nextTab: return app == .chrome ? Menu("Tab", "Select Next Tab") : Menu("Window", "Show Next Tab")
        case .previousTab: return app == .chrome ? Menu("Tab", "Select Previous Tab") : Menu("Window", "Show Previous Tab")
        case .newDocument, .insert: return nil
        }
    }

    func label(for app: SupportedApp) -> String? {
        if case .insert(let text) = action, app == .textEdit { return "Insert “\(text)” in TextEdit" }
        guard let menu = menu(for: app) else { return nil }
        return "\(app.rawValue)   ›   \(menu.title)   ›   \(menu.item)"
    }

    var confirmation: String {
        if case .insert = action { return "confirm typing" }
        return "confirm action"
    }
}

enum ControlIssue: String, Error {
    case permission = "Enable Accessibility for Igris Control, then turn on app controls again."
    case front = "Bring the supported app and a normal window to the front, then ask again."
    case unavailable = "That control isn’t available in this window."
    case selection = "Place one cursor in an editable TextEdit document with no selection."
    case changed = "The app, window, selection or control changed. Ask again."
    case uncertain = "I couldn’t verify completion. Check the app before trying again."
}

/// One exact phrase, one short review window and one attempt. No automatic
/// retries, including when the other app could have acted before timing out.
@MainActor
final class ControlReview {
    typealias Apply = @MainActor (@escaping @MainActor () -> Bool) async throws -> Void
    let label: String
    let confirmation: String
    private var apply: Apply?

    init(label: String, confirmation: String, apply: @escaping Apply) {
        self.label = label
        self.confirmation = confirmation
        self.apply = apply
    }

    func consume(allowed: @escaping @MainActor () -> Bool) async throws {
        guard let apply else { throw ControlIssue.changed }
        self.apply = nil
        try Task.checkCancellation()
        guard allowed() else { throw CancellationError() }
        try await apply(allowed)
    }
}
#endif
