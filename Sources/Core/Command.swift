import Foundation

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
    case preview(OpenPlan)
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

    /// Only typed requests and complete command transcripts may enter this parser.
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
        if let launch = OpenPlan.parse(clean) { return launch }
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
        let plan: OpenPlan
        let deadline: Duration
    }
    private(set) var current: Preview?

    mutating func propose(_ plan: OpenPlan, now: Duration) -> Preview {
        let preview = Preview(plan: plan, deadline: now + .seconds(30))
        current = preview
        return preview
    }

    mutating func take(_ candidate: Preview, now: Duration) -> OpenPlan? {
        guard current == candidate else { return nil }
        current = nil
        return now < candidate.deadline ? candidate.plan : nil
    }

    mutating func cancel() { current = nil }
}
