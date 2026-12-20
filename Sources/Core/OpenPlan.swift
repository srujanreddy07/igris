import Foundation

enum WebSite: String, CaseIterable, Sendable {
    case google = "Google", youtube = "YouTube", maps = "Google Maps", gmail = "Gmail"
    case drive = "Google Drive", calendar = "Google Calendar", docs = "Google Docs"
    case github = "GitHub", linkedin = "LinkedIn", chatGPT = "ChatGPT", wikipedia = "Wikipedia"
    case reddit = "Reddit", netflix = "Netflix"

    var home: String {
        switch self {
        case .google: "https://www.google.com/"
        case .youtube: "https://www.youtube.com/"
        case .maps: "https://www.google.com/maps"
        case .gmail: "https://mail.google.com/"
        case .drive: "https://drive.google.com/"
        case .calendar: "https://calendar.google.com/"
        case .docs: "https://docs.google.com/"
        case .github: "https://github.com/"
        case .linkedin: "https://www.linkedin.com/"
        case .chatGPT: "https://chatgpt.com/"
        case .wikipedia: "https://www.wikipedia.org/"
        case .reddit: "https://www.reddit.com/"
        case .netflix: "https://www.netflix.com/"
        }
    }

    static func named(_ input: String) -> Self? {
        switch input.lowercased() {
        case "you tube": .youtube
        case "chat gpt", "chat g p t": .chatGPT
        case "git hub": .github
        case "linked in": .linkedin
        case "g mail": .gmail
        default: allCases.first { $0.rawValue.lowercased() == input.lowercased() }
        }
    }

    func url(query: String?) -> URL? {
        guard let query else { return URL(string: home) }
        guard query.utf8.count <= 400, !query.isEmpty, PromptText.scrub(query) == query else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        switch self {
        case .google: parts.host = "www.google.com"; parts.path = "/search"
        case .youtube: parts.host = "www.youtube.com"; parts.path = "/results"
        case .github: parts.host = "github.com"; parts.path = "/search"
        case .maps: parts.host = "www.google.com"; parts.path = "/maps/search/"
        case .wikipedia: parts.host = "en.wikipedia.org"; parts.path = "/w/index.php"
        default: return nil
        }
        let key: String
        switch self {
        case .youtube: key = "search_query"
        case .maps: key = "query"
        case .wikipedia: key = "search"
        default: key = "q"
        }
        var items: [URLQueryItem] = []
        if self == .maps { items.append(URLQueryItem(name: "api", value: "1")) }
        items.append(URLQueryItem(name: key, value: query))
        parts.queryItems = items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }
}

struct WebRequest: Equatable, Sendable {
    let site: WebSite
    let browser: SupportedApp
    let query: String?

    init?(_ site: WebSite, browser: SupportedApp, query: String? = nil) {
        guard browser == .safari || browser == .chrome, site.url(query: query) != nil else { return nil }
        self.site = site
        self.browser = browser
        self.query = query
    }

    var url: URL? { site.url(query: query) }
}

struct OpenPlan: Equatable, Sendable {
    let apps: [SupportedApp]
    let web: WebRequest?

    init(_ app: SupportedApp) { apps = [app]; web = nil }
    private init(apps: [SupportedApp], web: WebRequest?) { self.apps = apps; self.web = web }

    var title: String { web?.site.rawValue ?? apps.map(\.rawValue).joined(separator: " and ") }
    var search: String? { web?.query }
    var singleApp: SupportedApp? { web == nil && apps.count == 1 ? apps.first : nil }
    var details: String {
        if let web {
            let site = web.url?.host ?? web.site.rawValue
            return web.query.map { "Search on \(site) in \(web.browser.rawValue)\n“\($0)”" }
                ?? "Visit \(site) in \(web.browser.rawValue)"
        }
        return apps.map(\.path).joined(separator: "\n")
    }

    /// Run only after Command has rejected multi-line and hidden characters.
    /// No partial success in parsing. Unknown targets reject the entire plan.
    static func parse(_ request: String) -> Command? {
        var value = request
        var browser = SupportedApp.safari
        let lower = request.lowercased()
        let verbs = ["open up ", "open ", "launch ", "start ", "switch to ", "bring up ", "go to ", "take me to ", "pull up "]
        let verb = verbs.first(where: { lower.hasPrefix($0) })
        if let verb { value = String(value.dropFirst(verb.count)) }
        if verb != nil, value.lowercased().hasSuffix(" for me") { value.removeLast(7) }
        let target = value.lowercased()
        if verb != nil {
            let joins = [" and then ", " and ", " then "]
            if let join = joins.first(where: { target.contains($0) }),
               let separator = value.range(of: join, options: .caseInsensitive) {
                let first = String(value[..<separator.lowerBound])
                let next = String(value[separator.upperBound...])
                let rest = next.lowercased()
                if let app = SupportedApp.matching(first), app == .safari || app == .chrome {
                    if rest.hasPrefix("search ") || rest.hasPrefix("go to ") || rest.hasPrefix("open ") {
                        let destination = String(next.dropFirst(rest.hasPrefix("go to ") ? 6 : 5))
                        if rest.hasPrefix("search ") || WebSite.named(destination) != nil {
                            browser = app
                            value = rest.hasPrefix("search ") ? next : destination
                        }
                    }
                } else if let site = WebSite.named(first), rest.hasPrefix("search for ") {
                    value = "search \(site.rawValue) for " + next.dropFirst(11)
                }
            }
        }
        let suffixes = [" in chrome", " in google chrome", " in safari"]
        if let suffix = suffixes.first(where: { value.lowercased().hasSuffix($0) }) {
            browser = suffix == " in safari" ? .safari : .chrome
            value.removeLast(suffix.count)
        }
        let searchPrefixes: [(String, WebSite)] = [
            ("look up ", .google), ("search the web for ", .google), ("search google for ", .google),
            ("google search for ", .google), ("search for ", .google),
            ("search youtube for ", .youtube), ("search you tube for ", .youtube),
            ("search github for ", .github), ("search git hub for ", .github),
            ("search google maps for ", .maps), ("search wikipedia for ", .wikipedia)
        ]
        for (prefix, site) in searchPrefixes where value.lowercased().hasPrefix(prefix) {
            var query = String(value.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            var provider = site
            if ["search for ", "look up "].contains(prefix), let range = query.range(of: " on ", options: [.caseInsensitive, .backwards]),
               let named = WebSite.named(String(query[range.upperBound...])) {
                provider = named
                query = String(query[..<range.lowerBound])
            }
            guard let web = WebRequest(provider, browser: browser, query: query) else { return .invalid }
            return .preview(OpenPlan(apps: [browser], web: web))
        }
        guard verb != nil else { return nil }
        if let site = WebSite.named(value), let web = WebRequest(site, browser: browser) {
            return .preview(OpenPlan(apps: [browser], web: web))
        }
        guard value.lowercased() == target else { return .unsupportedApp }
        let normalized = target.replacingOccurrences(of: " and then ", with: " and ")
            .replacingOccurrences(of: " then ", with: " and ")
            .replacingOccurrences(of: ", and ", with: " and ")
            .replacingOccurrences(of: ", ", with: " and ")
        let parts = normalized.components(separatedBy: " and ")
        guard (1...3).contains(parts.count) else { return .unsupportedApp }
        var apps: [SupportedApp] = []
        for (i, part) in parts.enumerated() {
            var name = part
            if i > 0, let prefix = verbs.first(where: { name.hasPrefix($0) }) { name.removeFirst(prefix.count) }
            if let app = SupportedApp.matching(name), !apps.contains(app) {
                apps.append(app)
                continue
            }
            if name.hasPrefix("the ") { name.removeFirst(4) }
            if name.hasSuffix(" app") { name.removeLast(4) }
            guard let app = SupportedApp.matching(name), !apps.contains(app) else { return .unsupportedApp }
            apps.append(app)
        }
        return .preview(OpenPlan(apps: apps, web: nil))
    }
}
