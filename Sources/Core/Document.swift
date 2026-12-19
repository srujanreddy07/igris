import Foundation

struct Line: Equatable, Sendable {
    let text: String
    let box: CGRect

    /// Bring a match in a long pasted paragraph into view. Keep the original
    /// document for Show text and all subsequent tools.
    func preview(for query: String) -> Line {
        guard box.isEmpty, text.utf8.count > 500,
              let match = Self.range(of: query, in: text, from: text.startIndex), !match.isEmpty else { return self }
        var start = text.index(match.lowerBound, offsetBy: -100, limitedBy: text.startIndex) ?? text.startIndex
        var end = text.index(match.upperBound, offsetBy: 150, limitedBy: text.endIndex) ?? text.endIndex
        if start > text.startIndex, let space = text[start..<match.lowerBound].firstIndex(where: \.isWhitespace) {
            start = text.index(after: space)
        }
        if end < text.endIndex, let space = text[match.upperBound..<end].lastIndex(where: \.isWhitespace) {
            end = space
        }
        guard start != text.startIndex || end != text.endIndex else { return self }
        let value = (start == text.startIndex ? "" : "…") + String(text[start..<end]) + (end == text.endIndex ? "" : "…")
        return Line(text: value, box: box)
    }

    static func range(of query: String, in text: String, from start: String.Index) -> Range<String.Index>? {
        guard !query.isEmpty, start < text.endIndex else { return nil }
        return text.range(of: query, options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                          range: start..<text.endIndex, locale: Locale(identifier: "en_US_POSIX"))
    }
}

struct Document: Sendable {
    let lines: [Line]
    let limited: Bool
    var text: String { lines.map(\.text).joined(separator: "\n") }

    static let maximumTextBytes = 64_000
    static let maximumLines = 400
    static let questionBytes = 1_500
    static let summaryBytes = 2_400
    private static let ocrCharacters = 500

    /// Vision supplies bounding boxes for entire observations. Keep their
    /// geometry intact and cap both the number and length of observations.
    init(lines observations: [Line]) {
        let kept = observations.prefix(Self.maximumLines)
        limited = observations.count > kept.count || kept.contains { $0.text.count > Self.ocrCharacters }
        lines = kept.compactMap { item in
            Self.cleaned(item.text.prefix(Self.ocrCharacters), box: item.box)
        }
    }

    /// Plain text has a byte limit at entry. A paragraph is a single logical
    /// line, even when it wraps across many rows in the editor.
    init?(plainText: String) {
        guard plainText.utf8.count <= Self.maximumTextBytes else { return nil }
        var result: [Line] = []
        for raw in plainText.split(whereSeparator: \.isNewline) {
            guard let line = Self.cleaned(raw, box: .zero) else { continue }
            result.append(line)
            if result.count > Self.maximumLines { break }
        }
        limited = result.count > Self.maximumLines
        lines = Array(result.prefix(Self.maximumLines))
    }

    private static func cleaned(_ source: Substring, box: CGRect) -> Line? {
        var clean = String.UnicodeScalarView()
        clean.reserveCapacity(source.utf8.count)
        for scalar in source.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: clean.append(" ")
            default: clean.append(scalar)
            }
        }
        let text = String(clean).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : Line(text: text, box: box)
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

    /// Small excerpts let a detail late in a paragraph outrank the start.
    /// Split only for ranking, never for Find, extraction, copying or counting.
    private struct Excerpt {
        let line: Line
        let sourceIndex: Int
    }

    private static func excerpts(_ lines: [Line]) -> [Excerpt] {
        // Three adjacent passages fit a question, five fit a summary.
        let cap = (summaryBytes - 4) / 5
        var parts: [Excerpt] = []
        for (index, line) in lines.enumerated() {
            let text = line.text
            guard text.utf8.count > cap else {
                parts.append(Excerpt(line: line, sourceIndex: index))
                continue
            }
            var start = text.startIndex
            while start < text.endIndex {
                var end = start
                var lastSpace: String.Index?
                var bytes = 0
                while end < text.endIndex {
                    let character = text[end]
                    bytes += character.utf8.count
                    guard bytes <= cap else { break }
                    text.formIndex(after: &end)
                    if character.isWhitespace { lastSpace = end }
                    if bytes >= cap / 2, ".!?。！？".contains(character),
                       end == text.endIndex || text[end].isWhitespace { break }
                }
                if start == end {
                    // A single grapheme can be larger than the entire budget.
                    text.formIndex(after: &start)
                    continue
                }
                if bytes > cap, let lastSpace { end = lastSpace }
                let part = text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                if !part.isEmpty {
                    parts.append(Excerpt(line: Line(text: part, box: line.box), sourceIndex: index))
                }
                start = end
            }
        }
        return parts
    }

    func relevant(to question: String, limit: Int = 5) -> [Line] {
        Self.relevant(to: question, in: Self.excerpts(lines), limit: limit)
    }

    private static func relevant(to question: String, in parts: [Excerpt], limit: Int) -> [Line] {
        let terms = Set(words(question)).subtracting(filler)
        guard limit > 0, !terms.isEmpty else { return [] }
        let ranked = parts.enumerated().compactMap { n, part -> (Int, Int)? in
            let score = terms.intersection(words(part.line.text)).count
            return score > 0 ? (n, score) : nil
        }.sorted { lhs, rhs in
            lhs.1 == rhs.1 ? lhs.0 < rhs.0 : lhs.1 > rhs.1
        }.map(\.0)
        guard let best = ranked.first else { return [] }

        // A label at the end of an excerpt may have its value just across
        // the boundary. Include immediate neighbors from the same paragraph.
        var nearby = [best]
        if limit > 1, best + 1 < parts.count, parts[best + 1].sourceIndex == parts[best].sourceIndex {
            nearby.append(best + 1)
        }
        if nearby.count < limit, best > 0, parts[best - 1].sourceIndex == parts[best].sourceIndex {
            nearby.insert(best - 1, at: 0)
        }
        let ordered = nearby + ranked.filter { !nearby.contains($0) }
        return ordered.prefix(limit).map { parts[$0].line }
    }

    var keyLines: [Line] { Self.keyLines(in: Self.excerpts(lines).map(\.line)) }

    private static func keyLines(in parts: [Line]) -> [Line] {
        // Prefer a heading and substantial, distinct lines, in original order.
        var seen: Set<String> = []
        let distinct = parts.enumerated().filter { seen.insert(fold($0.element.text)).inserted }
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
        let budget = question == nil ? Self.summaryBytes : Self.questionBytes
        // Redact before splitting. Otherwise a value can survive in a later
        // excerpt after the identifying label has been removed.
        let safe = PromptText.scrub(lines)
        let full = safe.map(\.text).joined(separator: "\n")
        guard full.utf8.count > budget else { return (full, limited) }
        let parts = Self.excerpts(safe)
        let lines = parts.map(\.line)
        let priority = question.map { Self.relevant(to: $0, in: parts, limit: 8) } ?? Self.keyLines(in: lines)
        var result = ""
        var used: Set<String> = []
        for line in priority + lines where used.insert(line.text).inserted {
            let separator = result.isEmpty ? "" : "\n"
            guard result.utf8.count + separator.utf8.count + line.text.utf8.count <= budget else { continue }
            result += separator + line.text
        }
        return (result, true)
    }
}

/// Best-effort masking for on-device prompts only. The replacement fits even
/// the shortest recognized assignment, so masking never enlarges a prompt.
enum PromptText {
    private static let assignment = #"(?i)\b(?:password|passcode|one-time code|access[_ -]?token|(?:client[_ -]?)?secret|api[_ -]?key|authorization)[ \t]*[:=]"#
    private static let pendingValue = try! NSRegularExpression(pattern: assignment + #"[ \t]*$"#)
    private static let patterns = [
        assignment + #"[^\r\n]+"#,
        #"\b(?:sk-|ghp_|github_pat_)[A-Za-z0-9_\-]{12,}"#
    ].map { try! NSRegularExpression(pattern: $0) }

    static func scrub(_ lines: [Line]) -> [Line] {
        var hideNext = false
        return lines.map { line in
            let raw = line.text
            let hide = hideNext
            hideNext = (raw.last == ":" || raw.last == "=")
                && pendingValue.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) != nil
            // A label and its value may be two OCR observations or lines.
            // One ASCII byte always fits the original nonempty value.
            return Line(text: hide ? "*" : scrub(raw), box: line.box)
        }
    }

    static func scrub(_ text: String) -> String {
        patterns.reduce(text) { value, pattern in
            pattern.stringByReplacingMatches(in: value, range: NSRange(value.startIndex..., in: value),
                                             withTemplate: "[hidden]")
        }
    }
}

struct Answer: Equatable, Sendable {
    let title: String
    let body: String
    var note: String = ""
    var highlights: [Line] = []
    var searchTerm: String?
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
            let found = document.find(query)
            let matches = found.map { $0.preview(for: query) }
            guard !matches.isEmpty else {
                return Answer(title: "No match in the source", body: "Try a shorter label or choose another source.", note: caveat)
            }
            let title = matches.count == 1 ? "1 matching line" : "\(matches.count) matching lines"
            let note = matches == found ? "Matched the text you provided." : "Showing excerpts. Choose Show text for the full passage."
            return Answer(title: title, body: matches.map(\.text).joined(separator: "\n"),
                          note: document.limited ? caveat : note, highlights: matches, searchTerm: query)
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
