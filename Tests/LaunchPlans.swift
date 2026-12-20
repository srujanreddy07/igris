import Foundation

extension Checks {
    mutating func launchPlans() {
        func plan(_ text: String) -> OpenPlan? {
            if case .preview(let plan) = Command.parse(text) { return plan }
            return nil
        }
        expect(plan("Open Notes and Calculator")?.apps == [.notes, .calculator], "Two apps")
        expect(plan("Hey Igris, open Notes, Chrome and then open VS Code.")?.apps == [.notes, .chrome, .vsCode], "Three apps")
        expect(plan("Please switch to Py Charm")?.singleApp == .pyCharm, "Speech alias")
        expect(plan("Open up the Notes app")?.singleApp == .notes, "Natural app phrase")
        expect(plan("Take me to YouTube")?.web?.site == .youtube, "Natural website phrase")
        expect(plan("Open Whats App")?.singleApp == .whatsApp, "Do not remove an app name suffix")
        expect(plan("Look up jazz on YouTube")?.web?.site == .youtube, "Natural search")
        expect(plan("Open Chrome") == OpenPlan(.chrome), "Use the fixed Google Chrome application")
        expect(plan("Can you please open Google Chrome for me?") == OpenPlan(.chrome), "Conversational Chrome request")
        expect(plan("Hey Igris, open the Chrome browser.") == OpenPlan(.chrome), "Spoken Chrome request")
        expect(plan("Bring up word")?.singleApp == .word, "App alias")
        expect(plan("Open Safari and mail")?.apps == [.safari, .mail], "Exactly two approved targets")
        for request in ["Open Notes and Notes", "Open Notes and Terminal", "Open Mail then click Send",
                        "Open Notes and Safari and Calculator and Pages", "Open WhatsApp and send a message",
                        "Open youtube.com", "Open https://youtube.com", "Open Chrome and go to file:///etc",
                        "Go to javascript:alert(1)", "Switch to the app", "Open Safari in Chrome",
                        "Search for secret:123", "Search for " + String(repeating: "x", count: 401)] {
            expect(plan(request) == nil, "No launch from unsafe or ambiguous input \(request.prefix(40))")
        }
        for site in WebSite.allCases {
            let web = plan("Open " + site.rawValue)?.web
            expect(web?.site == site && web?.browser == .safari && web?.url?.absoluteString == site.home,
                   "Fixed HTTPS destination for \(site.rawValue)")
        }
        expect(plan("Open YouTube in Chrome")?.web?.browser == .chrome, "Open website in Chrome")
        expect(plan("Open Google Chrome and go to GitHub")?.web?.site == .github, "Combined browser command")
        expect(plan("Open YouTube and search for jazz")?.web?.query == "jazz", "Website search")
        expect(plan("Search for jazz on YouTube")?.web?.site == .youtube, "Spoken site suffix")
        expect(plan("Open Chrome and search for jazz")?.web?.browser == .chrome, "Search in Chrome")
        expect(WebRequest(.google, browser: .notes) == nil, "Only verified browsers")
        for site in [WebSite.google, .youtube, .github, .maps, .wikipedia] {
            let query = "C++ & Swift #1 ?x=123 https://example.org"
            guard let web = plan("Search \(site.rawValue) for " + query)?.web, let url = web.url,
                  let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                expect(false, "Construct query \(site.rawValue)")
                continue
            }
            expect(web.site == site && url.scheme == "https" && parts.fragment == nil && parts.user == nil,
                   "Fixed search provider \(site.rawValue)")
            expect(parts.queryItems?.last?.value == query && parts.queryItems?.count == (site == .maps ? 2 : 1)
                && url.absoluteString.contains("%2B"), "Encoded query \(site.rawValue)")
        }
        let calculator = URL(fileURLWithPath: SupportedApp.calculator.path)
        expect((try? SystemActions.verify(calculator, as: .notes)) == nil, "Reject wrong Apple ID")
        expect((try? SystemActions.verify(calculator, as: .chrome)) == nil, "Reject wrong publisher")
        let browser = plan("Search Google for jazz")
        if let browser {
            var gate = LaunchApproval()
            let ask = gate.propose(browser, now: .zero)
            expect(gate.take(ask, now: .seconds(1)) == browser, "Approval binds exact query")
            expect(gate.take(ask, now: .seconds(2)) == nil, "Cannot replay a search")
        } else { expect(false, "Prepare a web search") }
    }
}
