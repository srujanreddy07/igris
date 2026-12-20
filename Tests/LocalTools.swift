import Foundation

extension Checks {
    mutating func quickTools() {
        let examples = [
            ("What’s six times seven?", "42"), ("fifteen percent of two hundred forty", "36"),
            ("twelve miles to km", "12 mi = 19.312128 km"), ("twenty-one plus thirty two", "53"),
            ("six hundred and fifteen divided by five", "123"),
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
        let fields = Document(lines: ["Meeting room: Aurora 912", "Project owner = Mina", "Backup meeting room: 310",
                                      "Order date: 2026-12-18", "Flight status: 12 minutes late"].map { Line(text: $0, box: .zero) })
        expect(TextTool.lookup("What is the meeting room?", in: fields)?.body == "Meeting room: Aurora 912",
               "Exact labels work without a model")
        expect(TextTool.lookup("Who’s the project owner?", in: fields)?.body == "Project owner = Mina",
               "Spoken contractions work for fields")
        expect(TextTool.lookup("What is the order number?", in: fields) == nil, "An order date is not an identifier")
        expect(TextTool.lookup("What is my flight number?", in: fields) == nil, "A delay is not a flight number")
        expect(TextTool.lookup("What is the room?", in: fields) == nil, "Do not guess a partial label")
        let conflicts = Document(lines: fields.lines + [Line(text: "MEETING ROOM: Ruby 313", box: .zero)])
        expect(TextTool.lookup("What is the meeting room?", in: conflicts) == nil, "Repeated labels are ambiguous")
        let sensitive = Document(lines: [Line(text: "Password: example", box: .zero)])
        expect(TextTool.lookup("What is my password?", in: sensitive) == nil, "Skip masked fields")
        let privateText = "API_KEY: never-reveal-this\npassword = abcd\nPublic"
        let scrubbed = PromptText.scrub(privateText)
        expect(!scrubbed.contains("abcd") && !scrubbed.contains("never-reveal-this") && scrubbed.contains("Public"), "Mask likely secrets")
        expect(LocalModel.greeting("Arise!")?.body.contains("my liege") == true, "Knight greeting")
    }

    mutating func longText() {
        let paragraph = String(repeating: "The project draft is under review. ", count: 170)
            + "The rehearsal is in Aurora room 912. Contact team@example.org"
        guard let long = Document(plainText: paragraph),
              let dense = Document(plainText: String(repeating: "文", count: 20_000)),
              let single = Document(plainText: String(repeating: "a", count: 64_000)),
              let many = Document(plainText: String(repeating: "\n   \nrow\r\n", count: 401)) else {
            expect(false, "Accept bounded plain text")
            return
        }
        expect(long.text == paragraph && !long.limited && long.lines.count == 1, "Keep the full paragraph")
        expect(long.find("room 912").first?.text == paragraph, "Search a detail late in a line")
        expect(TextTool.emails.run(long).body == "team@example.org", "Extract after character 500")
        expect(!TextTool.redact.run(long).body.contains("team@example.org"), "Mask late contact details")
        expect(TextTool.wordCount.run(long).body.hasSuffix("1 line"), "Do not count internal fragments as lines")
        let question = "Where is the Aurora rehearsal?"
        let context = long.context(for: question)
        expect(context.truncated && context.text.contains("room 912") && context.text.utf8.count <= 1_500,
               "Prioritize late answers in the question budget")
        expect(WindowReadout.local(.question(question), document: long).body.contains("room 912"),
               "Local excerpts also reach the end")
        let multi = dense.context(for: nil)
        expect(!multi.text.isEmpty && multi.text.utf8.count <= 2_400 && !multi.text.contains("�")
               && dense.text.count == 20_000, "Preserve multibyte unbroken passages")
        expect(single.text.utf8.count == 64_000 && TextTool.emails.run(single).highlights.isEmpty,
               "Extract safely at exactly 64,000 bytes")
        expect(Document(plainText: single.text + "z") == nil, "Reject oversized input")
        expect(Document(plainText: String(repeating: "文", count: 21_334)) == nil, "Check bytes rather than character count")
        expect(many.limited && many.lines.count == 400, "Only nonempty lines use the line budget")
        let clean = Document(plainText: "Hello\u{202E}World\n\u{200B}\nSecond\tline")
        expect(clean?.text == "Hello World\nSecond line", "Sanitize hidden controls in long-text imports")
        let image = Document(lines: [Line(text: paragraph, box: .zero)])
        expect(image.limited && image.text.count == 500, "Preserve the separate OCR cap")
        let privateLine = "API_KEY: " + String(repeating: "synthetic ", count: 250) + "never-include-this"
        let masked = Document(plainText: privateLine + "\n" + paragraph)?.context(for: "synthetic never include")
        expect(masked?.text.contains("synthetic") == false && masked?.text.contains("never-include-this") == false,
               "Mask before selecting fragments of a long secret")
        let short = String(repeating: "secret:x\n", count: 160)
        expect(PromptText.scrub(short).utf8.count <= short.utf8.count, "Masking cannot exceed the prompt budget")
        let splitSecret = "Password:\nexample-passphrase\nAccess_token =\nsample-value\nPublic text"
        let safe = Document(plainText: splitSecret)?.context(for: "What does it say?")
        expect(safe?.text.contains("example-passphrase") == false && safe?.text.contains("sample-value") == false
               && safe?.text.contains("Public text") == true, "Hide a value on the following line without losing the next field")
        let marker = "Authorization: Bearer fictional-value"
        expect(!PromptText.scrub(marker).contains("fictional-value"), "Mask an authorization assignment")
        let limits = [(1_500, "question" as String?), (2_400, nil)]
        for (size, query) in limits {
            let exact = String(repeating: "文", count: size / 3)
            let full = Document(plainText: exact)?.context(for: query)
            let beyond = Document(plainText: exact + "a")?.context(for: query)
            expect(full?.text == exact && full?.truncated == false, "Keep exactly \(size) bytes")
            expect(beyond?.truncated == true && (beyond?.text.utf8.count ?? Int.max) <= size, "Enforce the \(size) byte budget")
        }
        let actionLine = String(repeating: "Due ", count: 15_999) + "now"
        if let actions = Document(plainText: actionLine) {
            let result = TextTool.actions.run(actions)
            expect(result.body == actionLine && result.highlights.count == 1, "One action line despite many keywords")
        }
        let split = String(repeating: "z ", count: 236) + "Aurora room 912"
        let filler = (1...24).map { "Item \($0) " + String(repeating: "x", count: 125) }.joined(separator: "\n")
        if let edge = Document(plainText: filler + "\n" + split) {
            let lookup = "Where is Aurora?"
            let relevant = edge.relevant(to: lookup).map(\.text).joined(separator: " ")
            let context = edge.context(for: lookup)
            expect(relevant.contains("Aurora room 912") && context.text.contains("room 912")
                   && context.text.utf8.count <= 1_500, "Keep a value across an excerpt boundary")
        }
        let prose = Document(plainText: "Total " + paragraph)
        expect(prose.flatMap { TextTool.lookup("What is the total?", in: $0) } == nil, "Long prose is not a field")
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
        s.setAI(true)
        s.acceptText("Meeting room: Aurora 912\nNext action: Open Notes")
        try await DesignChecks.settle(s)
        s.submit("What is the meeting room?")
        try await DesignChecks.settle(s)
        expect(s.resultText == "Meeting room: Aurora 912" && s.answer?.modelAttempts == 0, "Labeled fields bypass enabled AI")
        s.submit("What’s the next action?")
        try await DesignChecks.settle(s)
        expect(s.resultText == "Next action: Open Notes" && s.preview == nil, "A quoted action is never executed")
        s.clear()
        let long = String(repeating: "Review this document. ", count: 180) + "Open Notes near the end."
        s.acceptText(long)
        try await DesignChecks.settle(s)
        expect(s.answer?.body == long && s.preview == nil && s.source?.limited == false,
               "Pasted commands remain inert and visible beyond 500 characters")
        s.submit("Find Open Notes")
        try await DesignChecks.settle(s)
        expect(s.answer?.body.contains("Open Notes near the end.") == true && s.answer?.body.hasPrefix("…") == true
               && s.answer?.modelAttempts == 0 && s.preview == nil, "Find surfaces a late match without AI")
        s.submit("Show text")
        try await DesignChecks.settle(s)
        expect(s.resultText == long, "The Find preview leaves the entire paragraph intact")
        s.submit("Polish text")
        try await DesignChecks.settle(s)
        expect(s.answer?.title == "Choose a shorter passage" && s.answer?.modelAttempts == 0,
               "A long single paragraph cannot bypass the writing limit")
        s.clear()
    }
}
