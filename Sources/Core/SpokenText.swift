import Foundation

/// Small spoken English numbers often arrive as words in short utterances.
/// Reject ambiguous sequences instead of guessing what a number was.
enum SpokenText {
    private static let units = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
                                "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen",
                                "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    private static func small(_ words: ArraySlice<String>) -> Int? {
        guard let first = words.first else { return nil }
        if words.count == 1, let n = units.firstIndex(of: first) { return n }
        guard let n = tens.firstIndex(of: first) else { return nil }
        if words.count == 1 { return (n + 2) * 10 }
        guard words.count == 2, let last = words.last, let digit = units.firstIndex(of: last),
              (1...9).contains(digit) else { return nil }
        return (n + 2) * 10 + digit
    }

    private static func number(_ words: [String]) -> Int? {
        if let n = small(words[...]) { return n }
        guard words.count >= 2, words[1] == "hundred",
              let first = units.firstIndex(of: words[0]), (1...9).contains(first) else { return nil }
        if words.count == 2 { return first * 100 }
        let start = words[2] == "and" ? 3 : 2
        guard let rest = small(words.dropFirst(start)), rest > 0 else { return nil }
        return first * 100 + rest
    }

    static func digits(_ text: String) -> String {
        guard text.utf8.count <= 250 else { return text }
        var words: [String] = []
        var output: [String] = []
        func flush() {
            guard !words.isEmpty else { return }
            output.append(number(words).map(String.init) ?? words.joined(separator: " "))
            words.removeAll(keepingCapacity: true)
        }
        for word in text.split(separator: " ").map(String.init) {
            if units.contains(word) || tens.contains(word) || word == "hundred" || (word == "and" && words.last == "hundred") {
                words.append(word)
            } else if let dash = word.firstIndex(of: "-"), tens.contains(String(word[..<dash])),
                      units.contains(String(word[word.index(after: dash)...])) {
                words += word.components(separatedBy: "-")
            } else {
                flush()
                output.append(word)
            }
        }
        flush()
        return output.joined(separator: " ")
    }

    static func control(_ text: String) -> String {
        var value = text.lowercased().trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        for prefix in ["hey igris ", "hey igris, ", "igris ", "igris, "] where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
            break
        }
        return value
    }

    /// Follow-ups can only produce an inert local utility question.
    static func followUp(_ command: Command, after result: Answer?) -> Command {
        guard case .question(let text) = command, let result else { return command }
        let phrase = control(text)
        if result.title == "Calculation", Double(result.body) != nil, !result.body.lowercased().contains("e") {
            for prefix in ["plus ", "minus ", "times ", "divided by ", "multiplied by "] where phrase.hasPrefix(prefix) {
                let combined = result.body + " " + phrase
                if QuickTools.answer(combined)?.title == "Calculation" { return .question(combined) }
            }
        }
        if TimeZone(identifier: result.note) != nil {
            for prefix in ["what about ", "how about ", "and "] where phrase.hasPrefix(prefix) {
                let query = "time in " + phrase.dropFirst(prefix.count)
                if let next = QuickTools.answer(query), next.title != "City unavailable" { return .question(query) }
            }
        }
        return command
    }

    static func spoken(_ result: Answer) -> String {
        if let step = result.steps.first { return step }
        if TimeZone(identifier: result.note) != nil { return result.title + ". " + result.body }
        if result.title == "Try a built-in command" { return result.note }
        return result.body
    }

    static func isUnsupportedAction(_ phrase: String) -> Bool {
        let actions = ["send ", "email ", "pay ", "buy ", "purchase ", "order ", "erase ", "delete ",
                       "transfer ", "run ", "install ", "uninstall ", "submit ", "post ", "type ",
                       "press ", "sign in", "log in", "close ", "quit ", "call ", "text ", "paste ", "save "]
        return ["", "please ", "can you ", "could you ", "would you "].contains { prefix in
            actions.contains { phrase.hasPrefix(prefix + $0) }
        }
    }
}
