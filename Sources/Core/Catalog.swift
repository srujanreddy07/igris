import Foundation

struct CatalogItem: Identifiable, Sendable {
    enum Action: Sendable {
        case demo, window, text, compact, help, dictate, live
        case request(String)
        case template(String)
    }
    let id: String
    let title: String
    let detail: String
    let icon: String
    let action: Action

    var keywords: String {
        switch action {
        case .template(let value), .request(let value): return detail + " " + value
        default: return detail
        }
    }

    init(_ id: String, _ title: String, _ detail: String, _ icon: String, _ action: Action) {
        self.id = id
        self.title = title
        self.detail = detail
        self.icon = icon
        self.action = action
    }
}

enum Catalog {
    static let defaults = ["demo", "window", FileManager.default.fileExists(atPath: SupportedApp.chrome.path)
                           ? SupportedApp.chrome.identifier : SupportedApp.calculator.identifier]
    static let tools: [CatalogItem] = {
        var list: [CatalogItem] = [
            .init("demo", "Find “Gate”", "Try a sample boarding pass without sharing your screen.", "viewfinder", .demo),
            .init("window", "Read a window", "Pick one window to search, summarize or copy text.", "macwindow", .window),
            .init("text", "Work with text", "Paste a passage for private analysis.", "text.cursor", .text),
            .init("live", "Live voice", "Keep talking while you work in other apps.", "waveform", .live),
            .init("dictate", "Dictate a draft", "Speak into an editable draft. No commands run.", "waveform", .dictate),
            .init("quick", "Quick bar", "Keep a small command bar above your work.", "rectangle.compress.vertical", .compact),
            .init("highlight", "Highlight a label", "Find and mark text in your chosen window.", "scope", .template("Find ")),
            .init("summary", "Summarize", "Use on-device AI if enabled, or pull out key lines.", "text.alignleft", .request("Summarize")),
            .init("math", "Calculate", "Try parentheses, arithmetic or percentages.", "plus.forwardslash.minus", .template("15% of 240")),
            .init("convert", "Convert units", "Length, speed, time, volume, weight, data and temperature.", "arrow.left.arrow.right", .template("12 miles to km")),
            .init("time", "World clock", "Look up the time in a city.", "globe", .template("Time in Hyderabad")),
            .init("tip", "Calculate a tip", "See the tip and the new total.", "percent", .template("Tip 18% on 45")),
            .init("keys", "Mac shortcut lookup", "Try screenshot, switch apps, new tab or emoji.", "keyboard", .template("Shortcut for screenshot")),
            .init("read", "Show text", "Read the entire current source.", "text.viewfinder", .request("Show text"))
        ]
        for tool in TextTool.allCases {
            list.append(.init("text." + tool.rawValue, tool.rawValue, "Local text tool · No AI required", tool.icon, .request(tool.rawValue)))
        }
        for tool in WritingTool.allCases {
            list.append(.init("write." + tool.rawValue, tool.rawValue, "Writing · Apple Intelligence on this Mac",
                              "pencil.and.scribble", .request(tool.rawValue)))
        }
        for topic in Coach.Topic.allCases {
            list.append(.init("guide." + topic.rawValue, topic.rawValue, "Step-by-step Mac guide · No AI required",
                              "list.number", .request("Show me how to " + topic.rawValue)))
        }
        for app in SupportedApp.allCases {
            let label = "Open " + app.rawValue
            let symbol = app == .calculator ? "plus.forwardslash.minus" : "macwindow.badge.plus"
            list.append(.init(app.identifier, label, "Review the request before opening an app.", symbol, .request(label)))
        }
        for site in WebSite.allCases {
            let label = "Open " + site.rawValue
            list.append(.init("web." + site.rawValue, label, "Review the website and browser before visiting.", "globe", .request(label)))
        }
        list.append(.init("webSearch", "Search the web", "Review the exact query before Google receives it.", "magnifyingglass", .template("Search for ")))
        list.append(.init("help", "Guide and settings", "Privacy, shortcuts and on-device AI.", "gearshape", .help))
        return list
    }()
    static func item(_ id: String) -> CatalogItem? { tools.first { $0.id == id } }
    static func matches(_ search: String) -> [CatalogItem] {
        let value = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return tools }
        let direct = tools.filter { $0.title.localizedCaseInsensitiveContains(value) }
        let additional = tools.filter { candidate in
            !direct.contains(where: { $0.id == candidate.id }) && candidate.keywords.localizedCaseInsensitiveContains(value)
        }
        return direct + additional
    }
}
