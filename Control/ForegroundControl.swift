#if IGRIS_CONTROL
import AppKit
@preconcurrency import ApplicationServices
import Security

/// This file is excluded from the normal app. All access is scoped to the
/// verified, frontmost process. Never use screen coordinates or keystrokes.
@MainActor
enum ForegroundControl {
    static func requestPermission() -> Bool {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    struct Target {
        let application: NSRunningApplication
        let app: SupportedApp
        let window: AXUIElement
        let element: AXUIElement
        let cursor: CFIndex?

        func same(as prior: Target) -> Bool {
            application == prior.application && app == prior.app && cursor == prior.cursor &&
                CFEqual(window, prior.window) && CFEqual(element, prior.element)
        }
    }

    static func prepare(_ request: ControlRequest) async throws -> ControlReview {
        let target = try await locate(request)
        guard let label = request.label(for: target.app) else { throw ControlIssue.unavailable }
        return ControlReview(label: label, confirmation: request.confirmation) { allowed in
            let current = try await locate(request)
            try Task.checkCancellation()
            guard current.same(as: target), allowed(), AXIsProcessTrusted(), current.application.isActive,
                  !current.application.isTerminated else { throw ControlIssue.changed }
            let status: AXError
            if case .insert(let text) = request.action {
                guard current.app == .textEdit, current.cursor != nil else { throw ControlIssue.selection }
                status = AXUIElementSetAttributeValue(current.element, kAXSelectedTextAttribute as CFString, text as CFString)
            } else {
                guard request.menu(for: current.app) != nil else { throw ControlIssue.unavailable }
                status = AXUIElementPerformAction(current.element, kAXPressAction as CFString)
            }
            guard status == .success else { throw ControlIssue.uncertain }
        }
    }

    private static func locate(_ request: ControlRequest) async throws -> Target {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw ControlIssue.permission }
        guard let application = NSWorkspace.shared.frontmostApplication,
              let app = [SupportedApp.chrome, .safari, .textEdit].first(where: { $0.identifier == application.bundleIdentifier }),
              request.label(for: app) != nil, let location = application.bundleURL,
              location.resolvingSymlinksInPath().path == URL(fileURLWithPath: app.path).resolvingSymlinksInPath().path
        else { throw ControlIssue.front }
        let pid = application.processIdentifier
        let verified = try await Task.detached(priority: .userInitiated) {
            _ = try SystemActions.verifiedURL(app)
            let requirement = try SystemActions.requirement(for: app)
            var guest: SecCode?
            let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
            guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest,
                  SecCodeCheckValidity(guest, [], requirement) == errSecSuccess else { return false }
            return true
        }.value
        try Task.checkCancellation()
        guard verified, !application.isTerminated, application.isActive,
              application == NSWorkspace.shared.frontmostApplication else { throw ControlIssue.changed }
        let query = Lookup(pid: pid)
        let root = AXUIElementCreateApplication(pid)
        guard query.flag(root, kAXFrontmostAttribute) == true,
              let window = query.element(root, kAXFocusedWindowAttribute),
              query.string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
              query.flag(window, kAXModalAttribute) != true else { throw ControlIssue.front }
        if case .insert = request.action {
            guard app == .textEdit, let area = query.element(root, kAXFocusedUIElementAttribute),
                  query.string(area, kAXRoleAttribute) == kAXTextAreaRole,
                  query.string(area, kAXSubroleAttribute) != kAXSecureTextFieldSubrole,
                  query.flag(area, kAXFocusedAttribute) == true,
                  let parent = query.element(area, kAXWindowAttribute), CFEqual(parent, window),
                  let cursor = query.insertionPoint(area) else { throw ControlIssue.selection }
            return Target(application: application, app: app, window: window, element: area, cursor: cursor)
        }
        guard let command = request.menu(for: app), let menuBar = query.element(root, kAXMenuBarAttribute),
              let parent = query.onlyChild(of: menuBar, role: kAXMenuBarItemRole, title: command.title),
              let menu = query.onlyChild(of: parent, role: kAXMenuRole),
              let item = query.onlyChild(of: menu, role: kAXMenuItemRole, title: command.item),
              query.flag(item, kAXEnabledAttribute) == true else { throw ControlIssue.unavailable }
        return Target(application: application, app: app, window: window, element: item, cursor: nil)
    }

    /// Each query has a strict time budget. Read only the selected menu and
    /// focused window metadata, never page content, a field value or clipboard.
    private struct Lookup {
        let pid: pid_t
        private let until = ContinuousClock.now + .milliseconds(450)
        init(pid: pid_t) { self.pid = pid }

        func belongs(_ item: AXUIElement) -> Bool {
            var owner: pid_t = 0
            return ContinuousClock.now < until && !Task.isCancelled &&
                AXUIElementGetPid(item, &owner) == .success && owner == pid &&
                AXUIElementSetMessagingTimeout(item, 0.12) == .success
        }

        func read(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard belongs(item), AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success
            else { return nil }
            return value
        }

        func string(_ item: AXUIElement, _ key: String) -> String? { read(item, key) as? String }
        func flag(_ item: AXUIElement, _ key: String) -> Bool? { read(item, key) as? Bool }

        func element(_ item: AXUIElement, _ key: String) -> AXUIElement? {
            guard let raw = read(item, key), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
            let result = raw as! AXUIElement
            return belongs(result) ? result : nil
        }

        func onlyChild(of parent: AXUIElement, role: String, title: String? = nil) -> AXUIElement? {
            var values: CFArray?
            let key = kAXChildrenAttribute as CFString
            var count: CFIndex = 0
            guard belongs(parent), AXUIElementGetAttributeValueCount(parent, key, &count) == .success,
                  (1...80).contains(count),
                  AXUIElementCopyAttributeValues(parent, key, 0, count, &values) == .success,
                  let children = values as? [AXUIElement], children.count == count else { return nil }
            var match: AXUIElement?
            for child in children {
                guard belongs(child), let childRole = string(child, kAXRoleAttribute) else { return nil }
                if childRole != role { continue }
                if let title, string(child, kAXTitleAttribute) != title { continue }
                guard match == nil else { return nil }
                match = child
            }
            return match
        }

        func insertionPoint(_ area: AXUIElement) -> CFIndex? {
            var settable = DarwinBoolean(false)
            guard belongs(area), AXUIElementIsAttributeSettable(area, kAXSelectedTextAttribute as CFString, &settable) == .success,
                  settable.boolValue, let value = read(area, kAXSelectedTextRangeAttribute),
                  CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            if let ranges = read(area, kAXSelectedTextRangesAttribute) as? [AXValue], ranges.count != 1 { return nil }
            var range = CFRange()
            guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length == 0
            else { return nil }
            return range.location
        }
    }
}
#endif
