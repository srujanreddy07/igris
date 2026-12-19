import Foundation

/// Both path and identity are constants. No user-controlled URL or arguments.
enum SystemApp: String, CaseIterable, Equatable, Sendable {
    case calculator = "Calculator", calendar = "Calendar", clock = "Clock"
    case dictionary = "Dictionary", finder = "Finder", freeform = "Freeform"
    case maps = "Maps", music = "Music", notes = "Notes", preview = "Preview"
    case reminders = "Reminders", safari = "Safari", settings = "System Settings"
    case textEdit = "TextEdit", weather = "Weather"

    var identifier: String {
        switch self {
        case .calculator: "com.apple.calculator"
        case .calendar: "com.apple.iCal"
        case .clock: "com.apple.clock"
        case .dictionary: "com.apple.Dictionary"
        case .finder: "com.apple.finder"
        case .freeform: "com.apple.freeform"
        case .maps: "com.apple.Maps"
        case .music: "com.apple.Music"
        case .notes: "com.apple.Notes"
        case .preview: "com.apple.Preview"
        case .reminders: "com.apple.reminders"
        case .safari: "com.apple.Safari"
        case .settings: "com.apple.systempreferences"
        case .textEdit: "com.apple.TextEdit"
        case .weather: "com.apple.weather"
        }
    }

    var path: String {
        switch self {
        case .finder: "/System/Library/CoreServices/Finder.app"
        case .safari: "/System/Cryptexes/App/System/Applications/Safari.app"
        default: "/System/Applications/\(rawValue).app"
        }
    }

    static func matching(_ name: String) -> Self? {
        switch name {
        case "settings", "system preferences": return .settings
        case "text edit": return .textEdit
        case "free form": return .freeform
        default: return allCases.first { $0.rawValue.lowercased() == name }
        }
    }
}

/// A match is a source line. Moving between matches only changes the view.
enum MatchMove: Equatable, Sendable {
    case previous, next, all, number(Int)

    static func parse(_ text: String) -> Self? {
        switch text {
        case "previous match", "prior match": return .previous
        case "next match": return .next
        case "show all matches", "all matches": return .all
        case "first match": return .number(1)
        default:
            for prefix in ["match ", "go to match "] where text.hasPrefix(prefix) {
                let digits = text.dropFirst(prefix.count)
                let spoken = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
                if let position = spoken.firstIndex(of: String(digits)) { return .number(position + 1) }
                if !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }),
                   let number = Int(digits) { return .number(number) }
            }
            return nil
        }
    }
}

enum Command: Equatable, Sendable {
    case preview(SystemApp)
    case unsupportedApp
    case find(String)
    case matches(MatchMove)
    case textTool(TextTool)
    case writing(WritingTool)
    case read
    case summarize
    case question(String)
    case needsHelp
    case invalid
    case clear

    var referencesWindow: Bool {
        guard case .question(let text) = self, Coach.lesson(text) == nil else { return false }
        let lower = text.lowercased()
        return ["this window", "my window", "this screen", "my screen", "the screen", "this screenshot",
                "this page", "this document", "this snapshot", "the window", "what does this say"].contains {
            lower.contains($0)
        }
    }

    static let maximumBytes = 1_200

    /// Only user submissions enter this parser. Matching an app only proposes it.
    static func parse(_ input: String) -> Self {
        guard input.utf8.count <= maximumBytes, !input.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0) || CharacterSet.illegalCharacters.contains($0)
                || $0.properties.generalCategory == .format || CharacterSet.newlines.contains($0)
        }) else { return .invalid }
        let text = input.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return .needsHelp }
        var words = text.split(separator: " ").map(String.init)
        func spokenWord(_ word: String) -> String {
            word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))
        }
        if words.count > 2, ["hey", "hello"].contains(spokenWord(words[0])), spokenWord(words[1]) == "igris" {
            words.removeFirst(2)
        } else if words.count > 1, spokenWord(words[0]) == "igris" {
            words.removeFirst()
        }
        let request = words.joined(separator: " ")
        if ["can you", "could you", "would you"].contains(words.prefix(2).joined(separator: " ").lowercased()) {
            words.removeFirst(2)
        }
        if words.first?.lowercased() == "please" { words.removeFirst() }
        var clean = words.joined(separator: " ")
        if let last = clean.last, ".?!".contains(last) { clean.removeLast() }
        if clean.lowercased().hasSuffix(" please") { clean.removeLast(7) }
        let lower = clean.lowercased()
        if let move = MatchMove.parse(lower) { return .matches(move) }
        if let tool = WritingTool.match(lower) { return .writing(tool) }
        if Coach.topic(clean) != nil { return .question(clean) }
        if let tool = TextTool.match(lower) { return .textTool(tool) }
        switch lower {
        case "", "help", "commands", "what can you do": return .needsHelp
        case "clear", "clear all", "forget", "forget window", "start over": return .clear
        case "read", "read window", "read this", "read this window", "read the window",
             "read text", "show text", "extract text", "copy text", "show all text",
             "show the text", "extract all text", "what's on my screen": return .read
        case "summarize this page", "summarize this document", "summarize", "summarise", "summarize window", "summarize this window",
             "summarize the window", "summarize this", "summarise this", "summary",
             "give me a summary", "summarize the text", "summarize text": return .summarize
        case "open", "launch", "start": return .unsupportedApp
        case "find", "highlight", "locate", "click", "show me": return .needsHelp
        default: break
        }
        for prefix in ["open ", "launch ", "start ", "switch to "] where lower.hasPrefix(prefix) {
            guard let app = SystemApp.matching(String(lower.dropFirst(prefix.count))) else { return .unsupportedApp }
            return .preview(app)
        }
        for prefix in ["find ", "highlight ", "locate ", "show me ", "point to ", "where is ",
                       "where's ", "click on ", "click "] where lower.hasPrefix(prefix) {
            let needle = String(clean.dropFirst(prefix.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”' "))
            guard !needle.isEmpty else { return .needsHelp }
            return .find(needle)
        }
        return .question(request)
    }
}

/// The preview expires on a monotonic clock. Consuming it twice is impossible.
struct LaunchApproval {
    struct Preview: Equatable {
        let id = UUID()
        let app: SystemApp
        let deadline: Duration
    }
    private(set) var current: Preview?

    mutating func propose(_ app: SystemApp, now: Duration) -> Preview {
        let preview = Preview(app: app, deadline: now + .seconds(30))
        current = preview
        return preview
    }

    mutating func take(_ candidate: Preview, now: Duration) -> SystemApp? {
        guard current == candidate else { return nil }
        current = nil
        return now < candidate.deadline ? candidate.app : nil
    }

    mutating func cancel() { current = nil }
}
