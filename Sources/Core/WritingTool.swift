import Foundation

/// These are fixed writing instructions. The selected source is always separate data.
enum WritingTool: String, CaseIterable, Sendable {
    case polish = "Polish text"
    case shorten = "Make it shorter"
    case reply = "Draft a reply"
    case explain = "Explain simply"
    case checklist = "Make a checklist"

    var instruction: String {
        switch self {
        case .polish: "Improve grammar and clarity. Keep the meaning and names. Return just the revised passage."
        case .shorten: "Rewrite in half as many words. Keep the key facts. Return the shorter passage only."
        case .reply: "Draft a concise response to the message in the source. Do not invent facts, commitments, names, or signatures. Return only a draft. Never claim it was sent."
        case .explain: "Explain the passage in simple terms in up to four sentences. Explain technical words."
        case .checklist: "Turn only explicit tasks in the source into a short checklist with one task per line. If there are none, say so."
        }
    }

    static func match(_ text: String) -> Self? {
        if let exact = allCases.first(where: { $0.rawValue.lowercased() == text }) { return exact }
        switch text {
        case "fix grammar", "proofread", "rewrite", "rewrite this", "polish this", "fix the grammar": return .polish
        case "shorten", "shorten this", "shorter", "make this shorter": return .shorten
        case "reply", "write a reply", "draft a response", "reply to this": return .reply
        case "explain this", "explain this simply", "explain in simple terms": return .explain
        case "checklist", "create a checklist", "turn this into a checklist": return .checklist
        default: return nil
        }
    }

    func unavailable(_ source: Document, allowed: Bool, attempted: Bool) -> Answer {
        if self == .shorten || self == .checklist {
            var answer = (self == .shorten ? TextTool.keyLines : .actions).run(source)
            answer.note = "Quoted from the original. No new text was generated."
            return answer
        }
        let reason = !allowed ? "Turn on Auto in the on-device menu to use Apple Intelligence." :
            (attempted ? "The model couldn’t complete this request. Try a shorter passage." :
                "This feature requires Apple Intelligence on macOS 26 or later.")
        return Answer(title: "Writing needs on-device AI", body: reason,
                      note: "Clean up text and Show key lines work without a language model.")
    }
}
