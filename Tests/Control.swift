#if IGRIS_CONTROL
import Foundation

extension Checks {
    @MainActor
    mutating func controlActions() async throws {
        for phrase in ["New tab", "open a new window", "Next tab", "Previous tab", "Click back",
                       "click forward", "zoom in", "zoom out"] {
            let action = ControlRequest.parse(phrase)
            expect(action?.menu(for: .chrome) != nil && action?.menu(for: .safari) != nil, "Fixed browser menu \(phrase)")
            expect(action?.label(for: .mail) == nil && action?.label(for: .textEdit) == nil, "Only browsers \(phrase)")
        }
        expect(ControlRequest.parse("Open a new tab in Chrome")?.label(for: .safari) == nil, "Do not substitute browsers")
        expect(ControlRequest.parse("New document")?.menu(for: .textEdit)?.item == "New", "File > New in TextEdit")
        expect(ControlRequest.parse("Type Open Notes")?.label(for: .chrome) != nil, "Preview in ordinary browser fields")
        expect(ControlRequest.parse("Type Open Notes")?.action == .insert("Open Notes"), "Preserve dictated words")
        for bad in ["Click Submit", "Click Allow", "Click Buy", "Click Send", "Delete", "Type ", "Type a\nb",
                    "Type password:abcdef", "Type " + String(repeating: "x", count: 1201), "Zoom in and send",
                    "Open a new tab and search for something", "Press Return", "Click 123", "Open Notes"] {
            expect(ControlRequest.parse(bad) == nil, "Reject arbitrary UI actions \(bad.prefix(18))")
        }
        let fixture = LiveFixture()
        let live = fixture.conversation()
        var executed: [ControlRequest.Action] = []
        var changed = false
        live.permissionRequest = { false }
        live.toggleControls()
        expect(!live.controlsEnabled, "Permission denial leaves control off")
        live.permissionRequest = { true }
        live.toggleControls()
        expect(live.controlsEnabled && !fixture.active, "Explicit setup does not start recording")
        live.prepareControl = { request in
            let label = request.label(for: .chrome) ?? request.label(for: .textEdit) ?? ""
            return ControlReview(label: label, confirmation: request.confirmation) { allowed in
                guard !changed, allowed() else { throw ControlIssue.changed }
                executed.append(request.action)
            }
        }
        live.toggleMute()
        live.start()
        func say(_ text: String) async throws {
            fixture.say(text)
            try await fixture.wait(live, .listening)
        }
        try await say("Open a new tab")
        expect(live.review?.confirmation == "confirm action" && executed.isEmpty, "Menu review first")
        try await say("Yes")
        try await say("Confirm action")
        expect(executed.isEmpty && live.review == nil, "Generic affirmation revokes pending control")
        try await say("Click back")
        fixture.time += .seconds(15)
        try await say("Confirm action")
        expect(executed.isEmpty, "Exact deadline for controls")
        try await say("Click back")
        changed = true
        try await say("Confirm action")
        expect(executed.isEmpty && live.response == ControlIssue.changed.rawValue, "Changed window rejected")
        changed = false
        try await say("New tab in Chrome")
        let old = live.review
        try await say("Confirm action")
        try await say("Confirm action")
        expect(executed == [.newTab], "One explicit menu command")
        do {
            try await old?.consume { true }
            expect(false, "Review cannot be reused after confirmation")
        } catch { expect(executed == [.newTab], "Review consumed once") }
        try await say("Type Open Notes")
        expect(live.review?.confirmation == "confirm typing" && live.response.contains("Open Notes"), "Preview actual insertion")
        try await say("Confirm action")
        expect(executed == [.newTab], "Typing requires a separate phrase")
        try await say("Type Open Notes")
        try await say("Confirm typing")
        expect(executed == [.newTab, .insert("Open Notes")] && fixture.launched.isEmpty, "Insertion remains inert")
        try await say("Click forward")
        fixture.say("Confirm action", complete: false)
        try await fixture.wait(live, .listening)
        expect(executed.count == 2 && live.review == nil, "No control after interrupted confirmation")
        try await say("New tab")
        live.stop()
        expect(live.review == nil && !fixture.active, "Stop revokes review")
    }
}
#endif
