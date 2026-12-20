#if IGRIS_CONTROL
import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct DictatedPhrase {
    enum Issue: String, Error {
        case unavailable = "Click an editable field in a supported app, then say Start typing."
        case permission = "Allow Igris Control in Accessibility, then enable controls."
        case secure = "Typing is off in password fields, terminals and protected controls."
        case changed = "Typing stopped. The field or cursor changed. Select the field and start again."
        case rejected = "That phrase was not inserted. Use ordinary text without secrets or hidden characters."
        case unknown = "Check the field before repeating. I couldn’t verify insertion."
    }

    static func safe(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.utf8.count <= Command.maximumBytes
            && text.unicodeScalars.allSatisfy {
                !CharacterSet.controlCharacters.contains($0) && !CharacterSet.illegalCharacters.contains($0)
                    && $0.properties.generalCategory != .format && !CharacterSet.newlines.contains($0)
            } && PromptText.scrub(text) == text
    }

    static func oneShot(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        for group in [["hey igris, ", "hey igris ", "igris, ", "igris "],
                      ["can you ", "could you ", "would you "], ["please "]] {
            if let prefix = group.first(where: { text.lowercased().hasPrefix($0) }) { text.removeFirst(prefix.count) }
        }
        guard let prefix = ["type ", "insert text "].first(where: { text.lowercased().hasPrefix($0) }) else { return nil }
        return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }

    static func formatted(_ raw: String, continuing: Bool) throws -> String {
        guard safe(raw) else { throw Issue.rejected }
        let plain = raw.trimmingCharacters(in: .whitespaces)
        let punctuation = ["comma": ",", "period": ".", "full stop": ".", "question mark": "?",
                           "exclamation mark": "!", "colon": ":", "semicolon": ";"]
        let value = punctuation[SpokenText.control(plain)] ?? plain
        let omitSpace = value.first.map { ",.?!:;)]}".contains($0) } ?? false
        return (continuing && !omitSpace ? " " : "") + value
    }

    static func allowedRole(_ role: String, subrole: String?, protected: Bool, editor: Bool,
                            description: String, app: SupportedApp) -> Bool {
        guard [kAXTextAreaRole, kAXTextFieldRole, kAXComboBoxRole].contains(role),
              subrole != kAXSecureTextFieldSubrole, !protected else { return false }
        let context = description.lowercased()
        guard !["password", "passcode", "secure text", "one-time code", "security code", "credit card",
                "terminal", "shell prompt", "console", "command line", "debugger"].contains(where: context.contains)
        else { return false }
        if app == .pyCharm || app == .vsCode { return role == kAXTextAreaRole && editor }
        return true
    }
}

/// A typing session holds the actual target, never the field's existing text.
/// No clipboard reads or synthesized shortcuts are needed.
@MainActor
final class TypingDestination {
    let label: String
    let insert: @MainActor (String, () -> Bool) throws -> Void
    let unchanged: @MainActor () -> Bool

    init(label: String, unchanged: @escaping @MainActor () -> Bool,
         insert: @escaping @MainActor (String, () -> Bool) throws -> Void) {
        self.label = label
        self.unchanged = unchanged
        self.insert = insert
    }
}

@MainActor
enum FocusedWriter {
    typealias Issue = DictatedPhrase.Issue
    static let supported: [SupportedApp] = [
        .textEdit, .notes, .stickies, .pages, .word, .powerPoint, .excel, .keynote, .numbers,
        .chrome, .safari, .messages, .mail, .whatsApp, .telegram, .teams, .claude,
        .reminders, .calendar, .pyCharm, .vsCode, .freeform
    ]

    private struct Field {
        let window: AXUIElement
        let element: AXUIElement
        let cursor: CFIndex
        let writable: Bool

        func same(as other: Field) -> Bool {
            CFEqual(window, other.window) && CFEqual(element, other.element)
        }
    }

    private static func capture(_ owner: NSRunningApplication, as app: SupportedApp) throws -> Field {
        guard AXIsProcessTrusted() else { throw Issue.permission }
        guard !IsSecureEventInputEnabled() else { throw Issue.secure }
        guard owner.isActive, !owner.isTerminated, NSWorkspace.shared.frontmostApplication == owner else { throw Issue.changed }
        let query = ForegroundControl.Lookup(pid: owner.processIdentifier)
        let root = AXUIElementCreateApplication(owner.processIdentifier)
        guard query.flag(root, kAXFrontmostAttribute) == true, let window = query.element(root, kAXFocusedWindowAttribute),
              query.string(window, kAXRoleAttribute) == kAXWindowRole, query.flag(window, kAXModalAttribute) != true,
              let area = query.element(root, kAXFocusedUIElementAttribute),
              let role = query.string(area, kAXRoleAttribute), query.flag(area, kAXFocusedAttribute) == true,
              let parent = query.element(area, kAXWindowAttribute), CFEqual(parent, window) else { throw Issue.unavailable }
        let subrole = query.string(area, kAXSubroleAttribute)
        let isEditorApp = app == .pyCharm || app == .vsCode
        var labels: [String] = []
        var node: AXUIElement? = area
        for _ in 0..<(isEditorApp ? 10 : 1) {
            guard let current = node, !CFEqual(current, window) else { break }
            for key in [kAXIdentifierAttribute, kAXDescriptionAttribute, kAXRoleDescriptionAttribute, kAXTitleAttribute] {
                if let text = query.string(current, key) { labels.append(String(text.prefix(180))) }
            }
            node = query.element(current, kAXParentAttribute)
        }
        let metadata = labels.joined(separator: " ").lowercased()
        let editor = ["editor", "source code", "sourcecode", "text area for", "monaco"].contains(where: metadata.contains)
        guard DictatedPhrase.allowedRole(role, subrole: subrole, protected: query.flag(area, "AXProtectedContent") == true,
                                        editor: editor, description: metadata, app: app) else { throw Issue.secure }
        guard let cursor = query.insertionPoint(area) else { throw Issue.unavailable }
        var settable = DarwinBoolean(false)
        let writable = AXUIElementIsAttributeSettable(area, kAXSelectedTextAttribute as CFString, &settable) == .success
            && settable.boolValue
        guard writable || CGPreflightPostEventAccess() else { throw Issue.permission }
        return Field(window: window, element: area, cursor: cursor, writable: writable)
    }

    static func begin() throws -> TypingDestination {
        guard AXIsProcessTrusted() else { throw Issue.permission }
        guard let owner = NSWorkspace.shared.frontmostApplication,
              let app = supported.first(where: { $0.identifier == owner.bundleIdentifier }),
              AppAccess.matches(owner, app) else { throw Issue.unavailable }
        let field = try capture(owner, as: app)
        var cursor = field.cursor
        return TypingDestination(label: app.rawValue, unchanged: {
            owner.isActive && !owner.isTerminated && AXIsProcessTrusted() && !IsSecureEventInputEnabled()
        }) { text, allowed in
            guard DictatedPhrase.safe(text), allowed(), !Task.isCancelled else { throw Issue.rejected }
            guard AppAccess.matches(owner, app) else { throw Issue.changed }
            let current = try capture(owner, as: app)
            guard current.same(as: field), current.cursor == cursor, allowed(), owner.isActive else { throw Issue.changed }
            if current.writable {
                guard AXUIElementSetAttributeValue(current.element, kAXSelectedTextAttribute as CFString, text as CFString) == .success
                else { throw Issue.unknown }
            } else {
                try unicode(text, owner: owner, field: current, allowed: allowed)
            }
            cursor += text.utf16.count
        }
    }

    /// Some editors expose a read-only AXSelectedText. Emit Unicode text only
    /// to the selected process. Never post a global event, Return or a shortcut.
    private static func unicode(_ text: String, owner: NSRunningApplication, field: Field, allowed: () -> Bool) throws {
        guard CGPreflightPostEventAccess(), !IsSecureEventInputEnabled() else { throw Issue.permission }
        let root = AXUIElementCreateApplication(owner.processIdentifier)
        let lookup = ForegroundControl.Lookup(pid: owner.processIdentifier)
        let forbidden: NSEvent.ModifierFlags = [.command, .option, .control, .function]
        guard NSEvent.modifierFlags.intersection(forbidden).isEmpty else { throw Issue.changed }
        var parts: [String] = []
        var part = ""
        for character in text {
            let unit = String(character)
            guard unit.utf16.count <= 18 else { throw Issue.rejected }
            if part.utf16.count + unit.utf16.count > 18 { parts.append(part); part = "" }
            part += unit
        }
        if !part.isEmpty { parts.append(part) }
        for piece in parts {
            guard allowed(), !Task.isCancelled, owner.isActive, !owner.isTerminated, !IsSecureEventInputEnabled(),
                  let focused = lookup.element(root, kAXFocusedUIElementAttribute), CFEqual(focused, field.element),
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { throw Issue.changed }
            let units = Array(piece.utf16)
            down.flags = []
            up.flags = []
            units.withUnsafeBufferPointer { data in
                down.keyboardSetUnicodeString(stringLength: data.count, unicodeString: data.baseAddress!)
                up.keyboardSetUnicodeString(stringLength: data.count, unicodeString: data.baseAddress!)
            }
            down.postToPid(owner.processIdentifier)
            up.postToPid(owner.processIdentifier)
        }
    }
}
#endif
