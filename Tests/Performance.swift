import Foundation

/// Offline, release-optimized microbenchmark. Synthetic inputs only. Never
/// include setup, the app UI or artificial run-loop delays in these timings.
enum PerformanceChecks {
    enum Failure: Error { case wrongAnswer, modelUsed, badBudget }

    static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let time = start.duration(to: .now).components
        return Double(time.seconds) * 1000 + Double(time.attoseconds) / 1e15
    }

    private static func measure(_ name: String, count: Int,
                                operation: (Int) async throws -> Void) async throws {
        try await operation(0)
        var data: [Double] = []
        for n in 0..<count {
            let start = ContinuousClock.now
            try await operation(n)
            data.append(milliseconds(since: start))
        }
        data.sort()
        let median = data[(count - 1) / 2]
        let p95 = data[Int(ceil(Double(count) * 0.95)) - 1]
        print(name, "n=\(count)", String(format: "median %.3f ms, p95 %.3f ms", median, p95))
    }

    static func run() async throws {
        let sample = Sample.boardingPass()
        let first = ContinuousClock.now
        let ticket = try await Snapshot.recognize(sample, sample: true)
        print(String(format: "First sample OCR %.3f ms", milliseconds(since: first)))
        try await measure("Vision OCR on a 1200x720 pass", count: 12) { _ in
            let snap = try await Snapshot.recognize(sample, sample: true)
            guard !snap.document.find("B12").isEmpty else { throw Failure.wrongAnswer }
        }
        let launches = ["Open Chrome", "Open Notes and Calculator", "Igris, open VS Code", "Open YouTube in Chrome",
                        "Search Google for swift code", "Switch to WhatsApp", "Open Safari and then open Word"]
        try await measure("Plan a launch, no signature check or dispatch", count: 1_000) { n in
            guard case .preview = Command.parse(launches[n % launches.count]) else { throw Failure.wrongAnswer }
        }
        let requests = [("15% of 240", "36"), ("12 miles to km", "19.312128"),
                        ("Find Gate", "B12"), ("What time is boarding?", "8:30"),
                        ("Shortcut for screenshot", "⇧⌘4"), ("What is my seat?", "4A"),
                        ("Show key lines", "Igris"), ("Show me how to save as PDF", "PDF")]
        try await measure("Parse and answer eight rotating built-ins", count: 1_000) { n in
            let (query, expected) = requests[n % requests.count]
            let result = try await LocalModel.answer(Command.parse(query), in: ticket.document)
            guard result.body.contains(expected) else {
                print("Failed fixture:", query)
                throw Failure.wrongAnswer
            }
            guard result.modelAttempts == 0 else { throw Failure.modelUsed }
        }
        let lines = (0..<350).map { n in
            Line(text: "Report item \(n) was reviewed on Tuesday. Please double check the attached figures.", box: .zero)
        } + [Line(text: "The emergency meeting is in the Aurora room at noon.", box: .zero)]
        let report = Document(lines: lines)
        try await measure("Search 351 lines", count: 250) { _ in
            guard report.find("aurora").count == 1 else { throw Failure.wrongAnswer }
        }
        let context = report.context(for: "When is the meeting in Aurora?")
        guard context.text.contains("Aurora"), context.text.utf8.count <= 1_500 else { throw Failure.badBudget }
        print("Source bytes:", report.text.utf8.count, "question context:", context.text.utf8.count,
              "summary context:", report.context(for: nil).text.utf8.count)
        guard let fields = Document(plainText: "Meeting room: Aurora 912\nEvent coordinator: Mina") else { throw Failure.wrongAnswer }
        try await measure("Parse and quote a labeled field", count: 250) { _ in
            let answer = try await LocalModel.answer(Command.parse("What is the meeting room?"), in: fields)
            guard answer.body == "Meeting room: Aurora 912" else { throw Failure.wrongAnswer }
            guard answer.modelAttempts == 0 else { throw Failure.modelUsed }
        }
        let tail = "Aurora rehearsal in room 912. Contact team@example.org"
        let paragraph = String(repeating: "Review the latest draft. ", count: 2_500) + tail
        try await measure("Import, search and extract a long paragraph", count: 50) { _ in
            guard let source = Document(plainText: paragraph), source.text == paragraph,
                  source.find("room 912").count == 1, TextTool.emails.run(source).body == "team@example.org"
            else { throw Failure.wrongAnswer }
        }
        guard let source = Document(plainText: paragraph) else { throw Failure.wrongAnswer }
        try await measure("Rank long paragraph for a question", count: 50) { _ in
            let excerpt = source.context(for: "Where is the Aurora rehearsal?")
            guard excerpt.text.contains("room 912"), excerpt.text.utf8.count <= 1_500 else { throw Failure.badBudget }
        }
        print("Paragraph bytes:", paragraph.utf8.count, "question context:", source.context(for: "Where is the Aurora rehearsal?").text.utf8.count)
        print("Verified 1,000 timed built-in answers without a language model call.")
    }
}
