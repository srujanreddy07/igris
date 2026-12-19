import AppKit

/// macOS passes a dedicated pasteboard when the user invokes a Service.
/// No file types, no automatic edits to another app, no shared clipboard read.
@MainActor
final class SelectionService: NSObject {
    private weak var session: Session?

    init(session: Session) {
        self.session = session
        super.init()
    }

    @objc(inspectWithIgris:userData:error:)
    func inspect(_ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        guard board.name != .general, let data = board.data(forType: .string),
              data.count <= Document.maximumTextBytes, let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error?.pointee = "Igris needs a selection of up to 64 KB of plain text."
            return
        }
        guard session?.offerText(text) == true else {
            error?.pointee = "Finish your current request in Igris, then try again."
            return
        }
    }
}
