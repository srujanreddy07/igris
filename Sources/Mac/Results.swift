import SwiftUI

struct ApprovalCard: View {
    @ObservedObject var session: Session
    let preview: LaunchApproval.Preview

    var body: some View {
        VStack(spacing: 15) {
            Image(systemName: "macwindow.badge.plus").font(.system(size: 27, weight: .medium))
                .foregroundStyle(.tint)
            Text("Open \(preview.plan.title)?").font(.title2.bold()).multilineTextAlignment(.center)
            Text(preview.plan.web == nil ? "Igris will check each app’s location and signature." :
                    "Your browser will contact this site. Searches can appear in its history.")
                .multilineTextAlignment(.center)
            ScrollView {
                Text(verbatim: preview.plan.details)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .frame(maxWidth: .infinity)
            }.frame(height: preview.plan.search == nil ? 55 : 100)
            HStack(spacing: 12) {
                Button("Cancel") { session.cancel() }
                Button(preview.plan.search == nil ? "Open" : "Search") { session.approve(preview) }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            Text("One request only. Approval expires in 30 seconds.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }
}

struct LessonReader: View {
    @ObservedObject var session: Session
    let steps: [String]

    var body: some View {
        if steps.indices.contains(session.stepIndex) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Text("Step \(session.stepIndex + 1) of \(steps.count)")
                        .font(.callout.bold()).foregroundStyle(.tint)
                    ProgressView(value: Double(session.stepIndex + 1), total: Double(steps.count))
                        .frame(maxWidth: 155)
                }
                Text(verbatim: steps[session.stepIndex])
                    .font(.system(size: 17, weight: .medium))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    Button("Previous") { session.changeStep(-1) }.disabled(session.stepIndex == 0)
                    if session.stepIndex + 1 < steps.count {
                        Button("Next step") { session.changeStep(1) }.buttonStyle(.borderedProminent)
                    } else {
                        Button("Done") { session.clear() }.buttonStyle(.borderedProminent)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MatchControls: View {
    @ObservedObject var session: Session
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Button { session.moveMatch(.previous) } label: {
                Image(systemName: "chevron.left").frame(width: 21, height: 22)
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .help("Previous match (⇧⌘G)")
            .accessibilityLabel("Previous match")
            if let index = session.matchIndex {
                Text("\(index + 1) / \(count)").monospacedDigit()
                    .accessibilityLabel("Match \(index + 1) of \(count)")
            } else {
                Text("Overview")
            }
            Button { session.moveMatch(.next) } label: {
                Image(systemName: "chevron.right").frame(width: 21, height: 22)
            }
            .keyboardShortcut("g", modifiers: .command)
            .help("Next match (⌘G)")
            .accessibilityLabel("Next match")
            Divider().frame(height: 13)
            Button("All") { session.moveMatch(.all) }
                .disabled(session.matchIndex == nil)
                .help("Show all matches")
                .accessibilityLabel("Show all matches")
                .padding(.horizontal, 4)
        }
        .buttonStyle(.borderless)
        .disabled(session.busy)
        .font(.system(size: 12, weight: .medium))
        .fixedSize()
        .padding(.horizontal, 5).padding(.vertical, 2)
        .background(Color.primary.opacity(0.065), in: Capsule())
    }
}

struct ResultView: View {
    @ObservedObject var session: Session
    let answer: Answer
    @State private var expanded = false

    private var bodyText: Text {
        let value = session.focusedMatch?.text ?? answer.body
        guard let query = answer.searchTerm, session.snapshot == nil else { return Text(verbatim: value) }
        return Text(Self.highlighted(value, query: query))
    }

    /// Build styled plain text without interpreting links or Markdown.
    static func highlighted(_ text: String, query: String) -> AttributedString {
        var result = AttributedString()
        var cursor = text.startIndex
        for _ in 0..<80 {
            guard let match = Line.range(of: query, in: text, from: cursor), !match.isEmpty else { break }
            result += AttributedString(String(text[cursor..<match.lowerBound]))
            var hit = AttributedString(String(text[match]))
            hit.backgroundColor = Color.yellow.opacity(0.35)
            hit.inlinePresentationIntent = .stronglyEmphasized
            result += hit
            cursor = match.upperBound
        }
        result += AttributedString(String(text[cursor...]))
        return result
    }

    private var usageDetail: String {
        let elapsed = answer.elapsedMS.map { " · \($0) ms" } ?? ""
        return "\(answer.contextBytes) source bytes · \(answer.modelAttempts) model calls\(elapsed). No cloud requests."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: answer.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                Spacer()
                if session.canBrowseMatches {
                    MatchControls(session: session, count: answer.highlights.count)
                }
                Text(answer.usage).font(.caption).foregroundStyle(.secondary).fixedSize()
                    .help(usageDetail)
                if session.snapshot != nil {
                    Button { expanded.toggle() } label: {
                        Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    }
                    .help(expanded ? "Show answer" : "Enlarge image")
                    .accessibilityLabel(expanded ? "Show answer" : "Enlarge image")
                    .buttonStyle(.borderless)
                    .padding(.leading, 5)
                }
            }
            HStack(alignment: .top, spacing: 18) {
                if let snapshot = session.snapshot {
                    SnapshotView(snapshot: snapshot, highlights: session.focusedMatch.map { [$0] } ?? answer.highlights,
                                 expanded: expanded)
                        .frame(maxWidth: expanded ? .infinity : 325)
                        .onTapGesture { expanded.toggle() }
                }
                if !expanded || session.snapshot == nil {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if session.snapshot?.target != nil, let first = session.focusedMatch ?? answer.highlights.first {
                                if session.focusedMatch != nil || answer.highlights.count == 1 {
                                    Button { session.showOnMac(first) } label: {
                                        Label("Point & clear", systemImage: "scope")
                                    }
                                    .help("Clear this session and outline the match on your Mac for 2.5 seconds. No clicks.")
                                } else {
                                    Menu("Point & clear…") {
                                        ForEach(Array(answer.highlights.prefix(12).enumerated()), id: \.offset) { index, line in
                                            Button("\(index + 1)   \(line.text.prefix(45))") { session.showOnMac(line) }
                                        }
                                    }.fixedSize()
                                    .help("Select a match here, or use ⌘G to reach later matches.")
                                }
                            }
                            if !answer.steps.isEmpty {
                                LessonReader(session: session, steps: answer.steps)
                            } else {
                                bodyText
                                    .textSelection(.enabled)
                                    .font(.system(size: 15))
                                    .lineSpacing(4)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                    .padding(.trailing, 6)
                            }
                            if session.snapshot?.isSample == true && answer.searchTerm != nil {
                                Divider()
                                Text("Try a follow-up").font(.subheadline).foregroundStyle(.secondary)
                                Button { session.submit("What time is boarding?") } label: {
                                    Label("What time is boarding?", systemImage: "arrow.turn.down.right")
                                }
                                .buttonStyle(.link)
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .id(session.matchIndex)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            if !answer.note.isEmpty {
                let capped = session.snapshot != nil && session.matchIndex == nil && answer.highlights.count > SnapshotView.outlineLimit
                let note = capped ? "First \(SnapshotView.outlineLimit) outlines shown. Type “Match \(SnapshotView.outlineLimit + 1)” or use ⌘G to see more." : answer.note
                Text(verbatim: note).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if session.needsWindow {
                    Button("Choose window") { session.chooseWindow() }.buttonStyle(.borderedProminent)
                    Button("Paste text") { session.beginText() }
                    Button("Try demo") { session.chooseWindow(sample: true) }
                } else {
                    if session.source != nil {
                        Button("Show text") { session.submit("Show text") }
                        Button("Summarize") { session.submit("Summarize") }
                        Menu("More") {
                            Menu("Write") {
                                ForEach(WritingTool.allCases, id: \.rawValue) { tool in
                                    Button(tool.rawValue) { session.submit(tool.rawValue) }
                                }
                            }
                            Divider()
                            ForEach(TextTool.allCases, id: \.rawValue) { tool in
                                Button(tool.rawValue) { session.submit(tool.rawValue) }
                            }
                        }.fixedSize()
                    }
                    Spacer()
                    Button { session.toggleSpeech() } label: { Label(session.speaking ? "Stop" : "Read aloud", systemImage: session.speaking ? "stop.fill" : "speaker.wave.2") }
                        .help("Read aloud or stop. Reads up to 1,600 characters.")
                    Button { session.copyAnswer() } label: { Label(session.focusedMatch == nil ? "Copy" : "Copy line", systemImage: "square.on.square") }
                        .help("Copy as plain text to this Mac’s clipboard")
                }
            }
            .controlSize(.regular)
        }
        .padding(.vertical, 20)
        .onChange(of: answer) { _, _ in expanded = false }
    }
}

private struct SnapshotView: View {
    static let outlineLimit = 80
    let snapshot: Snapshot
    let highlights: [Line]
    let expanded: Bool

    var body: some View {
        GeometryReader { proxy in
            let image = snapshot.image
            let size = CGSize(width: image.width, height: image.height)
            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                ForEach(Array(highlights.prefix(Self.outlineLimit).enumerated()), id: \.offset) { _, line in
                    let box = Geometry.overlay(line.box, image: size, view: proxy.size).insetBy(dx: -3, dy: -3)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.yellow.opacity(0.35))
                        .overlay { RoundedRectangle(cornerRadius: 4).stroke(Color.orange, lineWidth: 2) }
                        .frame(width: box.width, height: box.height)
                        .position(x: box.midX, y: box.midY)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Snapshot with \(min(Self.outlineLimit, highlights.count)) highlighted lines")
        .help(expanded ? "Click to show answer" : "Click to enlarge")
    }
}

struct GuideView: View {
    @ObservedObject var session: Session
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Using Igris").font(.system(size: 22, weight: .bold))
                #if IGRIS_CONTROL
                section("hand.raised", "Igris Control · Outside App Sandbox",
                        "Enable controls explicitly in Live. In Chrome or Safari, try “New tab”, “Next tab” or “Click Back”. In TextEdit with an insertion point, try “Type hello”. Check the preview and confirm. Revoke Accessibility in System Settings at any time.")
                #endif
                Toggle("Follow Mac appearance", isOn: $session.followSystem)
                Toggle("Use on-device AI for requests that need it", isOn: Binding(get: { session.aiEnabled }, set: { session.setAI($0) }))
                Toggle("Hold ⌥⇧V to talk from any app until quit", isOn: Binding(get: { session.holdEnabled }, set: { session.setHoldEnabled($0) }))
                    .help("Set up the microphone first. Release the shortcut to finish.")
                section("square.grid.2x2", "Tools and quick bar",
                        "Use ⌘K to search and pin tools. Press ⇧⌘B to switch between the full window and a compact bar. Say “Arise” to greet Igris.")
                section("list.number", "Guided tasks",
                        "Ask “Show me how to save as PDF”. Use Next step and Previous, or say them aloud with the mic. Read aloud plays the current step.")
                section("waveform", "Live voice",
                        "Press ⇧⌘L, then Start listening. For 3 minutes, complete commands can open apps and websites while you work. Review web searches and say “Confirm search” within 15 seconds. Say “Stop listening” when the mic is on, or use Stop at any time. Hide Igris to clear the session.")
                section("mic", "Voice or keyboard",
                        "Type and press Return, or tap the mic (⌘D). To stop, tap again. English speech runs on this Mac for up to 20 seconds. Press ⇧⌘D to dictate a draft without running commands. The first permission prompt never starts a recording. Esc cancels.")
                section("macwindow", "One window at a time",
                        "Choose a window to take one snapshot. Try “Find Export”, “Show text” or “Summarize”. Click the image to enlarge it. Use ⌘G or say “Next match”, “Previous match”, “Match 3” or “Show all matches”. On macOS 15.2 or later, use Point & clear within 30 seconds to outline a visible match on your Mac. You make the click. Scrolling can change the result.")
                #if !IGRIS_CONTROL
                section("text.cursor", "Send a selection",
                        "In apps that support macOS Services, select text and choose Services → Inspect with Igris. Review the selection, then choose Use text.")
                #endif
                section("lock", "What stays on this Mac",
                        "Igris uses on-device speech and AI. Visiting a site or searching opens a browser, which can save history. Igris saves only pinned tool IDs, theme and AI preference. Avoid capturing sensitive material. Igris clears this session when you hide or close the window, press ⌘N, or leave it idle for 3 minutes. Copied text stays on your clipboard.")
                section("sparkles", "On-device answers", LocalModel.available ?
                        "Apple Intelligence is available on this Mac. Ask a question about the selected window or start a new session for a general question. Verify important details." :
                        "Apple Intelligence is unavailable. Search, text recognition and selected excerpts still work. Generated answers need Apple Intelligence on macOS 26 or later.")
                section("checkmark.shield", "Opening apps and websites",
                        "Try “Open Notes and Calendar”, “Open YouTube in Chrome” or “Search for pizza”. Review the request within 30 seconds. The default browser for websites is Safari.")
                LazyVGrid(columns: [.init(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(SupportedApp.allCases, id: \.rawValue) { app in
                        Button(app.rawValue) { session.submit("Open " + app.rawValue) }
                            .help("Preview opening \(app.rawValue)")
                    }
                }
                LazyVGrid(columns: [.init(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(WebSite.allCases, id: \.rawValue) { site in
                        Button(site.rawValue) { session.submit("Open " + site.rawValue) }
                            .help("Preview visiting \(site.rawValue)")
                    }
                }
                Divider()
                Text("Igris 2.0 · Independent voice and window assistant\nIncludes code from Freefall under the MIT license. See LICENSE and NOTICE in the app resources.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 22).padding(.horizontal, 6)
        }
    }

    private func section(_ icon: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundStyle(.tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(body).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
