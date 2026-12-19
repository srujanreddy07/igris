import Foundation

enum TextTool: String, CaseIterable, Sendable {
    case emails = "Extract emails"
    case links = "Extract links"
    case times = "Extract dates and times"
    case amounts = "Extract prices"
    case actions = "Find action items"
    case wordCount = "Count words"
    case clean = "Clean up text"
    case sort = "Sort lines"
    case redact = "Mask contact details"
    case keyLines = "Show key lines"

    var icon: String {
        switch self {
        case .emails: "at"
        case .links: "link"
        case .times: "calendar"
        case .amounts: "dollarsign.circle"
        case .actions: "checklist"
        case .wordCount: "number"
        case .clean: "text.badge.checkmark"
        case .sort: "textformat.abc"
        case .redact: "eye.slash"
        case .keyLines: "text.alignleft"
        }
    }

    static func match(_ input: String) -> TextTool? {
        if let exact = allCases.first(where: { $0.rawValue.lowercased() == input }) { return exact }
        switch input {
        case "emails", "email addresses", "extract email addresses", "find emails", "show emails": return .emails
        case "urls", "extract urls", "links", "find links", "show links": return .links
        case "times", "dates", "extract dates", "extract times", "find dates", "show times": return .times
        case "prices", "extract amounts", "show prices", "find prices": return .amounts
        case "action items", "tasks", "extract tasks", "extract action items", "find tasks": return .actions
        case "word count", "how many words", "count characters", "text stats": return .wordCount
        case "clean text", "remove duplicates", "deduplicate", "remove duplicate lines": return .clean
        case "sort", "alphabetize", "alphabetize lines": return .sort
        case "redact", "hide emails", "hide phone numbers", "hide contact details": return .redact
        case "key lines", "quick summary", "instant summary", "highlights": return .keyLines
        default: return nil
        }
    }

    private var pattern: String? {
        switch self {
        case .emails: #"(?<![a-z0-9._%+\-])[a-z0-9._%+\-]{1,64}@[a-z0-9.\-]{1,253}\.[a-z]{2,63}\b"#
        case .links: #"\b(?:https?://|www\.)[^\s<>\x22]+\b"#
        case .times: #"\b(?:[0-9]{4}[-/][0-9]{1,2}[-/][0-9]{1,2}|[0-9]{1,2}[-/][0-9]{1,2}[-/][0-9]{2,4}|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\s+[0-9]{1,2}(?:,\s*[0-9]{4})?|[0-9]{1,2}:[0-9]{2}(?:\s*[ap]m)?|[0-9]{1,2}\s*[ap]m)\b"#
        case .amounts: #"(?:[$£€₹¥]|USD|GBP|EUR|INR)\s*[0-9]+(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?"#
        case .actions: #"\b(?:to[- ]?do|action items?|due|deadline|please|follow[- ]?up|must|reminder)\b|☐|□|\[\s*\]"#
        default: nil
        }
    }

    static func mask(_ text: String) -> String {
        let phone = #"(?<!\w)\+?\d[\d .()\-]{6,32}\d(?!\w)"#
        return text
            .replacingOccurrences(of: emails.pattern!, with: "[email]", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: phone, with: "[number]", options: .regularExpression)
    }

    func run(_ document: Document) -> Answer {
        let lines = document.lines
        let body = document.text
        let note = document.limited ? "This source was shortened. Check the original." : "Check matches against the original."
        if let pattern, let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
            var seen: Set<String> = []
            var values: [String] = []
            var selected: [Line] = []
            for line in lines {
                let source = line.text
                let range = NSRange(source.startIndex..., in: source)
                if self == .actions {
                    // An action is a whole line, even if a long paragraph
                    // contains thousands of matching words.
                    if regex.firstMatch(in: source, range: range) != nil {
                        selected.append(line)
                        if seen.insert(source).inserted { values.append(source) }
                    }
                    continue
                }
                let matches = regex.matches(in: source, range: range)
                guard !matches.isEmpty else { continue }
                selected.append(line)
                for match in matches {
                    guard let range = Range(match.range, in: source) else { continue }
                    let text = String(source[range])
                    if seen.insert(text).inserted { values.append(text) }
                }
            }
            let title = rawValue + " · \(values.count)"
            return Answer(title: title, body: values.isEmpty ? "No matches in the current text." : values.joined(separator: "\n"),
                          note: note, highlights: selected)
        }
        switch self {
        case .wordCount:
            let words = body.split(whereSeparator: \.isWhitespace).count
            let characters = body.count
            let reading = max(1, Int(ceil(Double(words) / 220)))
            func count(_ n: Int, _ unit: String) -> String { "\(n) \(unit)" + (n == 1 ? "" : "s") }
            let stats = [count(words, "word"), count(characters, "character"), count(lines.count, "line")]
            return Answer(title: "Text statistics", body: stats.joined(separator: "\n"),
                          note: "About \(reading) min at 220 words per minute." + (document.limited ? " " + note : ""))
        case .clean, .sort:
            var seen: Set<String> = []
            var items = lines.map { $0.text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
                .filter { seen.insert($0).inserted }
            if self == .sort { items.sort { $0.localizedStandardCompare($1) == .orderedAscending } }
            return Answer(title: rawValue, body: items.joined(separator: "\n"),
                          note: "Removed \(lines.count - items.count) duplicate lines. The source is unchanged.")
        case .redact:
            return Answer(title: "Masked text", body: Self.mask(body),
                          note: "Only this output is masked. Review carefully for missed details before copying.")
        default:
            let key = document.keyLines
            return Answer(title: "Key lines", body: key.map(\.text).joined(separator: "\n"),
                          note: "Selected from the source. " + note, highlights: key)
        }
    }

    /// Match an explicit label and separator. Only quote a complete, unique
    /// field and keep its original box for window navigation.
    private static func labeledLine(_ question: String, in document: Document) -> Line? {
        let prefixes = ["what is ", "what's ", "who is ", "who's ", "when is ", "when's "]
        guard let prefix = prefixes.first(where: { question.hasPrefix($0) }) else { return nil }
        var label = question.dropFirst(prefix.count)
        if label.hasPrefix("the ") { label = label.dropFirst(4) }
        else if label.hasPrefix("my ") { label = label.dropFirst(3) }
        guard (2...60).contains(label.count), label.split(separator: " ").count <= 6,
              label.first?.isLetter == true, label.allSatisfy({ $0.isLetter || $0.isNumber || " -_".contains($0) })
        else { return nil }
        var result: Line?
        for line in document.lines {
            guard let split = line.text.firstIndex(where: { $0 == ":" || $0 == "=" }),
                  line.text[..<split].trimmingCharacters(in: .whitespaces).lowercased() == label else { continue }
            let value = line.text[line.text.index(after: split)...].trimmingCharacters(in: .whitespaces)
            guard result == nil, !value.isEmpty, value.first != "=", line.text.utf8.count <= 500,
                  PromptText.scrub(line.text) == line.text else { return nil }
            result = line
        }
        return result
    }

    /// Only resolve narrow, unambiguous lookups. Return verbatim source text,
    /// never a guessed value or an action based on the document.
    static func lookup(_ question: String, in document: Document) -> Answer? {
        guard !document.limited else { return nil }
        let text = question.lowercased().replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .punctuationCharacters)
        let keys: [String: [String]] = [
            "gate": ["what gate", "what is the gate", "what gate is listed", "which gate", "what's the gate", "what is my gate"],
            "seat": ["what seat", "what is my seat", "what's my seat", "what is the seat", "which seat"],
            "boarding": ["what time is boarding", "when is boarding", "when do i board", "what is the boarding time"],
            "total": ["what is the total", "what's the total", "how much is the total", "what is the total amount"],
            "deadline": ["when is the deadline", "what is the deadline", "what's the deadline"],
            "flight": ["what flight", "what is the flight number", "what is my flight number"],
            "order": ["what is the order number", "what's the order number"]
        ]
        let note = "Direct match. Check the source for accuracy."
        guard let key = keys.first(where: { $0.value.contains(text) })?.key else {
            guard let field = labeledLine(text, in: document) else { return nil }
            return Answer(title: "Found in the text", body: field.text, note: note, highlights: [field])
        }
        let matches = document.lines.filter { line in
            let parts = line.text.lowercased().split(whereSeparator: { !$0.isNumber && !$0.isLetter })
            guard parts.count > 1, parts[0] == key else { return false }
            if key == "order" || key == "flight" {
                // A date or status alone does not identify the trip or order.
                if ["date", "time", "status", "total", "confirmed", "details"].contains(parts[1]) { return false }
                return parts.dropFirst().contains { $0.contains(where: \.isNumber) }
            }
            if key == "boarding" {
                // A heading such as "BOARDING PASS" is not a time.
                return line.text.range(of: #"\b(?:[01]?\d|2[0-3]):[0-5]\d(?:\s*[ap]m)?\b|\b(?:0?[1-9]|1[0-2])\s*[ap]m\b|\b(?:noon|midnight)\b"#,
                                       options: [.regularExpression, .caseInsensitive]) != nil
            }
            return true
        }
        guard matches.count == 1, let line = matches.first, line.text.utf8.count <= 500,
              PromptText.scrub(line.text) == line.text else { return nil }
        return Answer(title: "Found in the text", body: line.text, note: note, highlights: [line])
    }
}
