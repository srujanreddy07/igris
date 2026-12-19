import Foundation

/// Local tutorials and an inert step reader. No instruction is routed to an action.
enum Coach {
    enum Topic: String, CaseIterable {
        case screenshot = "Take a screenshot"
        case recording = "Record my screen"
        case pdf = "Save as PDF"
        case quickLook = "Preview a file"
        case find = "Find text on a page"
        case voiceControl = "Use Voice Control"

        var lines: [String] {
            switch self {
            case .screenshot:
                ["Press ⇧⌘4. A crosshair appears. Press Escape at any time to cancel.",
                 "Drag across the area you need. For a single window, press Space instead, then choose that window.",
                 "Release to capture. Click the thumbnail to edit, or look in your chosen screenshots folder."]
            case .recording:
                ["Hide private information, then press ⇧⌘5 to open Screenshot.",
                 "Choose Record Selected Portion. Drag the frame around the area you want.",
                 "Check Options for microphone and save location. Click Record when ready.",
                 "Click the Stop button in the menu bar or press ⌃⌘Esc to finish."]
            case .pdf:
                ["Bring the document forward and press ⌘P to open Print.",
                 "Find the PDF menu near the bottom of the print dialog. Choose Save as PDF.",
                 "Check the file name and destination. Click Save when ready."]
            case .quickLook:
                ["In Finder, select one file with a single click.",
                 "Press Space to preview it in Quick Look. Use the arrow keys to move to another file.",
                 "Press Space again or Escape to close the preview."]
            case .find:
                ["Bring the page or document forward and press ⌘F.",
                 "Type a distinctive word or phrase from the text you need.",
                 "Press ⌘G for the next match or ⇧⌘G for the previous one. Escape usually closes Find."]
            case .voiceControl:
                ["Open System Settings, choose Accessibility, then Voice Control. This is a separate macOS feature.",
                 "If you want continuous system voice controls, turn Voice Control on. macOS may need to download a language.",
                 "Say “Show numbers” to label controls. Check the target, then say “Click” and its number.",
                 "Say “Stop listening” to pause listening. Turn Voice Control off in Settings when finished."]
            }
        }

        var aliases: [String] {
            switch self {
            case .screenshot: ["screenshot", "take a screen shot", "take a screenshot on mac", "capture a window"]
            case .recording: ["record the screen", "record a screen", "make a screen recording", "screen recording"]
            case .pdf: ["save a pdf", "save this as a pdf", "save a document as a pdf", "export as pdf", "print to pdf", "make a pdf"]
            case .quickLook: ["use quick look", "quick look", "preview files"]
            case .find: ["find text", "search a page", "search this page", "find a word"]
            case .voiceControl: ["voice control", "control my mac by voice", "click by voice", "click with my voice"]
            }
        }
    }

    static func topic(_ request: String) -> String? {
        let text = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for prefix in ["how do i ", "how to ", "show me how to ", "teach me to ", "teach me how to ",
                       "guide me to ", "walk me through ", "help me "] where text.hasPrefix(prefix) {
            let value = String(text.dropFirst(prefix.count))
            return value.isEmpty ? nil : value
        }
        return nil
    }

    static func lesson(_ request: String) -> Answer? {
        guard let topic = topic(request),
              let match = Topic.allCases.first(where: { $0.rawValue.lowercased() == topic || $0.aliases.contains(topic) })
        else { return nil }
        let text = match.lines.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return Answer(title: match.rawValue, body: text, note: "Mac guide · Say “next step” or “previous step”.",
                      steps: match.lines)
    }

    /// Only turn a completely numbered, short answer into cards. If formatting
    /// differs, preserve the entire answer instead of omitting any context.
    static func steps(_ text: String) -> [String] {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard (2...5).contains(lines.count) else { return [] }
        var result: [String] = []
        for (index, line) in lines.enumerated() {
            let prefix = "\(index + 1). "
            guard line.hasPrefix(prefix), line.count > prefix.count, line.count <= 400 else { return [] }
            result.append(String(line.dropFirst(prefix.count)))
        }
        return result
    }

    static func stepChange(_ input: String) -> Int? {
        switch input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) {
        case "next", "next step", "continue", "go on": 1
        case "back", "go back", "previous", "previous step": -1
        default: nil
        }
    }
}
