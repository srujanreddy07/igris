import Foundation

struct Line: Equatable, Sendable {
    let text: String
    let box: CGRect
}

struct Document: Sendable {
    let lines: [Line]
    let limited: Bool
    var text: String { lines.map(\.text).joined(separator: "\n") }

    init(lines: [Line]) {
        // Bound work on unusually dense or adversarial images.
        limited = lines.count > 400 || lines.prefix(400).contains { $0.text.count > 500 }
        self.lines = lines.prefix(400).compactMap { line in
            let clean = line.text.prefix(500).unicodeScalars.map { scalar -> String in
                switch scalar.properties.generalCategory {
                case .control, .format, .lineSeparator, .paragraphSeparator: " "
                default: String(scalar)
                }
            }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            return Line(text: clean, box: line.box)
        }
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                  locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func words(_ s: String) -> [String] {
        fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    func find(_ query: String) -> [Line] {
        let needle = Self.fold(query).trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return [] }
        let exact = lines.filter { Self.fold($0.text).contains(needle) }
        if !exact.isEmpty { return exact }
        var words = Self.words(needle)
        if words.first == "the" { words.removeFirst() }
        if words.last == "button" { words.removeLast() }
        guard !words.isEmpty else { return [] }
        let phrase = words.joined(separator: " ")
        return lines.filter { Self.words($0.text).joined(separator: " ").contains(phrase) }
    }

    private static let filler: Set<String> = [
        "a", "an", "all", "are", "can", "could", "did", "do", "does", "for", "from", "how", "i", "in",
        "is", "it", "me", "my", "of", "on", "or", "our", "please", "should", "show", "tell", "that",
        "the", "there", "this", "to", "was", "what", "when", "where", "which", "who", "why", "will",
        "window", "with", "you", "your"
    ]

    /// Source excerpts are the fallback on Macs without the local language model.
    /// These are never labelled as generated answers.
    func relevant(to question: String, limit: Int = 5) -> [Line] {
        let terms = Set(Self.words(question)).subtracting(Self.filler)
        guard !terms.isEmpty else { return [] }
        let scores = lines.enumerated().compactMap { n, line -> (Int, Int)? in
            let count = terms.intersection(Self.words(line.text)).count
            return count > 0 ? (n, count) : nil
        }
        return scores.sorted { lhs, rhs in
            lhs.1 == rhs.1 ? lhs.0 < rhs.0 : lhs.1 > rhs.1
        }.prefix(max(0, limit)).map { lines[$0.0] }
    }

    var keyLines: [Line] {
        // Prefer a heading and substantial, distinct lines, in original order.
        var seen: Set<String> = []
        let distinct = lines.enumerated().filter { seen.insert(Self.fold($0.element.text)).inserted }
        let ranked = distinct.sorted { l, r in
            func score(_ line: Line, _ i: Int) -> Double {
                let length = min(100, line.text.count)
                return (i == 0 ? 200 : 0) + Double(length) + min(30, 600 * line.box.height)
            }
            return score(l.element, l.offset) > score(r.element, r.offset)
        }
        return ranked.prefix(5).sorted { $0.offset < $1.offset }.map(\.element)
    }

    func context(for question: String?) -> (text: String, truncated: Bool) {
        let budget = question == nil ? 2_400 : 1_500
        let full = text
        guard full.utf8.count > budget else { return (full, limited) }
        var result = ""
        var used: Set<String> = []
        let priority = question.map { relevant(to: $0, limit: 8) } ?? keyLines
        for line in priority + lines where used.insert(line.text).inserted {
            guard result.utf8.count + line.text.utf8.count + 1 <= budget else { continue }
            result += line.text + "\n"
        }
        if result.isEmpty {
            result = String(decoding: full.utf8.prefix(budget - 4), as: UTF8.self)
        }
        return (result, true)
    }
}

struct Answer: Equatable, Sendable {
    let title: String
    let body: String
    var note: String = ""
    var highlights: [Line] = []
    var steps: [String] = []
    var modelAttempts = 0
    var contextBytes = 0
    var reused = false
    var generated = false
    var tokens: Int?
    var elapsedMS: Int?

    var usage: String {
        if reused { return "Reused · 0 new tokens" }
        if modelAttempts == 0 { return "Built in · 0 AI tokens" }
        if let tokens { return "Local AI · \(tokens) tokens" }
        return "Local AI · 1 request"
    }
}

enum WindowReadout {
    static func local(_ command: Command, document: Document) -> Answer {
        let caveat = document.limited ? "Only part of this source was read." :
            (document.lines.first?.box == .zero ? "Text is kept in this session." : "Check the image for recognition errors.")
        switch command {
        case .textTool(let tool): return tool.run(document)
        case .find(let query):
            let matches = document.find(query)
            guard !matches.isEmpty else {
                return Answer(title: "No match in the source", body: "Try a shorter label or choose another source.", note: caveat)
            }
            let title = matches.count == 1 ? "1 matching line" : "\(matches.count) matching lines"
            return Answer(title: title, body: matches.map(\.text).joined(separator: "\n"),
                          note: "Matched the text you provided.", highlights: matches)
        case .read:
            return Answer(title: "Source text", body: document.text, note: caveat)
        case .summarize:
            let lines = document.keyLines
            return Answer(title: "Key lines", body: lines.map(\.text).joined(separator: "\n"),
                          note: "Selected excerpts. An AI summary is unavailable.", highlights: lines)
        case .question(let question):
            let lines = document.relevant(to: question)
            guard !lines.isEmpty else {
                return Answer(title: "No matching lines", body: "Try “Find” with a visible label, or choose Show text.",
                              note: "No generated answer. Try the exact wording.")
            }
            return Answer(title: "Related lines", body: lines.map(\.text).joined(separator: "\n"),
                          note: "Text matches. A generated answer is unavailable.", highlights: lines)
        default:
            return Answer(title: "Ask about this window", body: "Try “Find Export” or “Summarize this”.")
        }
    }
}
