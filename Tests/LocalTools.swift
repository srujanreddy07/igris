import Foundation

extension Checks {
    mutating func quickTools() {
        let examples = [
            ("2 + 3 * 4", "14"), ("(2 + 3) * 4", "20"), ("8 divided by 2", "4"),
            ("What is 15 percent of 240?", "36"), ("18% of 124", "22.32"), ("1/3", "0.33333333"),
            ("-3 + 2", "-1"), ("0.1 + 0.2", "0.3"), ("-2 * (5 + 1)", "-12"),
            ("12 miles to km", "12 mi = 19.312128 km"), ("32 F to C", "32 °F = 0 °C"),
            ("Convert -40°C to F", "-40 °C = -40 °F"), ("2.5h to minutes", "2.5 h = 150 min"),
            ("3 ft in inches", "3 ft = 36 in"), ("1 GiB to MiB", "1 GiB = 1024 MiB"),
            ("tip 20% on $75", "Tip  15.00\nTotal  90.00"), ("shortcut for screenshot", "⇧⌘4")
        ]
        for (query, expected) in examples {
            let response = QuickTools.answer(query)?.body
            expect(response == expected, "\(query) expected \(expected) got \(response ?? "nil")")
        }
        let invalid = ["2 / 0", "(2+3", String(repeating: "(", count: 15) + "1+1" + String(repeating: ")", count: 15),
                       "12345678901234567 + 9", "2+3 7", "1.2.3+2", "6/"]
        for input in invalid {
            expect(QuickTools.answer(input)?.title == "Check the expression", "Reject \(input)")
        }
        expect(QuickTools.answer("2 kg to km")?.title == "Different kinds of units", "Cannot convert weight to distance")
        expect(QuickTools.answer("Run this command on my Mac") == nil, "No evaluator for arbitrary input")
        expect(QuickTools.answer("Time in Hyderabad", now: Date(timeIntervalSince1970: 0))?.body.contains("5:30 AM") == true, "Time zone")
        expect(QuickTools.answer("Time in Unknown")?.title == "City unavailable", "Unknown city never guessed")
    }

    mutating func textTools() {
        let source = ["Team@example.org", "https://example.org/docs", "Due on April 5, 2027 at 2:30 pm",
                      "Total $6,200.50", "Team@example.org", "  555-555-0123 "]
        let doc = Document(lines: source.map { Line(text: $0, box: .zero) })
        for tool in TextTool.allCases {
            expect(Command.parse(tool.rawValue) == .textTool(tool), "Text tool \(tool)")
        }
        expect(TextTool.emails.run(doc).body == "Team@example.org", "Deduplicate email addresses")
        expect(TextTool.links.run(doc).body == "https://example.org/docs", "Plain links")
        expect(TextTool.actions.run(doc).body.hasPrefix("Due"), "Task candidates")
        expect(TextTool.amounts.run(doc).body == "$6,200.50", "Money strings")
        expect(TextTool.times.run(doc).body == "April 5, 2027\n2:30 pm", "Date and time")
        expect(TextTool.clean.run(doc).body.split(separator: "\n").count == 5, "Remove exact duplicate lines")
        expect(!TextTool.redact.run(doc).body.contains("example.org\nhttps"), "Contact masking")
        expect(!TextTool.redact.run(doc).body.contains("555"), "Phone masking")
        expect(TextTool.wordCount.run(doc).body.contains("6 lines"), "Line counts")
        expect(TextTool.lookup("What is the total?", in: doc)?.body == "Total $6,200.50", "Exact field lookup")
        let ambiguous = Document(lines: [Line(text: "Total 2", box: .zero), Line(text: "Total 3", box: .zero)])
        expect(TextTool.lookup("What is the total?", in: ambiguous) == nil, "Avoid ambiguous match")
        let boarding = ["BOARDING PASS", "Boarding 9:31 pm"].map { Line(text: $0, box: .zero) }
        expect(TextTool.lookup("When do I board?", in: Document(lines: boarding))?.body == "Boarding 9:31 pm", "Skip ticket heading")
        let conflicting = boarding + [Line(text: "Boarding 17:42", box: .zero)]
        expect(TextTool.lookup("When do I board?", in: Document(lines: conflicting)) == nil, "Two distinct times remain ambiguous")
        expect(TextTool.lookup("When do I board?", in: Document(lines: [boarding[0]])) == nil, "A heading is not a time")
        let privateText = "API_KEY: never-reveal-this\npassword = abcd\nPublic"
        let scrubbed = LocalModel.scrub(privateText)
        expect(!scrubbed.contains("abcd") && !scrubbed.contains("never-reveal-this") && scrubbed.contains("Public"), "Mask likely secrets")
        expect(LocalModel.greeting("Arise!")?.body.contains("my liege") == true, "Knight greeting")
    }

    @MainActor
    mutating func routing() async throws {
        let s = Session()
        defer { s.setAI(true) }
        s.setAI(false)
        s.submit("What is 20% of 80?")
        try await DesignChecks.settle(s)
        expect(s.answer?.body == "16" && s.answer?.modelAttempts == 0, "Math skips model")
        s.submit("Write a poem")
        try await DesignChecks.settle(s)
        expect(s.answer?.generated == false && s.answer?.modelAttempts == 0, "Built-ins only")
        s.submit("Extract prices")
        expect(s.needsWindow && s.work == nil, "Extraction needs a source")
        s.acceptText("Price $8.00\nTotal $10.00\nOpen Notes")
        try await DesignChecks.settle(s)
        expect(s.answer?.body == "$8.00\n$10.00" && s.preview == nil, "Explicit imported text is data")
        s.submit("What is the total?")
        try await DesignChecks.settle(s)
        expect(s.answer?.body == "Total $10.00" && s.answer?.modelAttempts == 0, "Direct match skips model")
        s.submit("summarize")
        try await DesignChecks.settle(s)
        expect(s.answer?.title == "Key lines" && s.answer?.modelAttempts == 0, "Local summary fallback")
        s.clear()
        expect(s.source == nil && s.answer == nil, "Discards pasted text")
    }
}
