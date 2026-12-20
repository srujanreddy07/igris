import AppKit
import SwiftUI

extension Color {
    static let dive = Color(red: 0.39, green: 0.22, blue: 0.78)
    static let lilac = Color(red: 0.77, green: 0.68, blue: 1)
}

struct PanelView: View {
    @ObservedObject var session: Session
    @Environment(\.colorScheme) private var scheme
    @FocusState private var inputFocused: Bool
    private var dark: Bool { scheme == .dark }
    private var tint: Color { dark ? .lilac : .dive }
    private var surface: Color { dark ? Color(red: 0.127, green: 0.118, blue: 0.205) : .white }
    private var backdrop: Color { dark ? Color(red: 0.066, green: 0.061, blue: 0.105) : Color(red: 0.96, green: 0.966, blue: 0.985) }

    private var secondaryPage: Bool { session.library || session.writing || session.help }

    var body: some View {
        Group {
            if let live = session.live {
                LiveBar(live: live, shortcut: session.shortcut)
            } else if session.compact {
                QuickBar(session: session)
            } else {
                fullPanel
            }
        }
        .ignoresSafeArea()
        .onChange(of: session.sizeCode) { _, _ in session.layoutChanged?() }
        .onChange(of: session.followSystem) { _, _ in session.layoutChanged?() }
        .background {
            HStack {
                Button("Live voice") { session.prepareLive() }.keyboardShortcut("l", modifiers: [.command, .shift])
                    .disabled(secondaryPage || session.busy || session.preview != nil)
                Button("Clear") { session.clear() }.keyboardShortcut("n", modifiers: .command)
                Button("Quick bar") { session.setCompact(!session.compact) }
                    .keyboardShortcut("b", modifiers: [.command, .shift]).disabled(secondaryPage || session.preview != nil)
                Button("Commands") { session.showLibrary() }.keyboardShortcut("k", modifiers: .command).disabled(session.writing)
                Button("Dictate") { session.toggleVoice(dictate: true) }.keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(secondaryPage || session.busy)
                Button("Speak") { session.toggleVoice() }.keyboardShortcut("d", modifiers: .command)
                    .disabled(secondaryPage)
            }.frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
        .onExitCommand {
            if let live = session.live { live.stop() }
            else if session.busy || session.preview != nil { session.cancel() }
            else if session.help { session.toggleHelp() }
            else if session.library { session.showLibrary() }
            else if session.writing { session.endText() }
            else if session.hasData { session.clear() }
            else { NSApp.keyWindow?.performClose(nil) }
        }
    }

    private var fullPanel: some View {
        GeometryReader { geometry in
            layout(compact: geometry.size.height < 560)
        }
        .ignoresSafeArea()
    }

    private func layout(compact: Bool) -> some View {
        VStack(spacing: 0) {
            header(compact: compact)
            if !secondaryPage {
                composer.padding(.horizontal, 26).padding(.top, -47)
            }
            if !session.message.isEmpty {
                Text(verbatim: session.message)
                    .foregroundStyle(tint).font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 30).padding(.top, 12)
                    .accessibilityAddTraits(.isStaticText)
            }
            Group {
                if session.writing {
                    TextWorkspace(session: session)
                } else if session.library {
                    CommandLibrary(session: session)
                } else if session.help {
                    GuideView(session: session)
                } else if let work = session.work {
                    loading(work)
                } else if let candidate = session.preview {
                    ApprovalCard(session: session, preview: candidate)
                } else if let answer = session.answer {
                    ResultView(session: session, answer: answer)
                } else {
                    suggestions(compact: compact)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 26)
            footer
        }
        .background(backdrop)
        .tint(tint)
        .ignoresSafeArea()
        .onAppear { inputFocused = true }
        .onChange(of: session.focus) { _, _ in inputFocused = true }
    }

    private func header(compact: Bool) -> some View {
        let tall = session.home
        let height: CGFloat = tall ? (compact ? 176 : 202) : (secondaryPage ? 96 : 135)
        return ZStack(alignment: .topLeading) {
            GeometryReader { proxy in
                Image(decorative: Artwork.panorama, scale: 2.5)
                    .resizable().frame(width: proxy.size.width, height: tall ? (compact ? 181 : 207) : 140)
                    .offset(y: tall ? 0 : -12)
                    .accessibilityHidden(true)
            }
            .clipped()
            VStack(alignment: .leading, spacing: 4) {
                Text("IGRIS")
                    .font(.system(size: tall ? 38 : 26, weight: .semibold, design: .serif))
                    .tracking(4.5)
                if tall {
                    Text("At your command, my liege.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                }
            }
            .padding(.leading, 31).padding(.top, tall ? (compact ? 39 : 52) : 37)
            if !session.home && !secondaryPage {
                Button { session.clear() } label: {
                    Label("New", systemImage: "plus").fixedSize()
                }
                .buttonStyle(HeaderButton())
                .padding(.leading, 164).padding(.top, 40)
                .help("Clear this session (⌘N)")
            }
            HStack(spacing: 9) {
                Spacer()
                if !secondaryPage {
                    Button { session.prepareLive() } label: {
                        Label("Live", systemImage: "waveform").fixedSize()
                    }
                    .disabled(session.busy || session.preview != nil)
                    .help("Talk hands-free across apps (⇧⌘L)")
                }
                Button {
                    if session.writing { session.endText() }
                    else if session.library { session.showLibrary() }
                    else { session.toggleHelp() }
                } label: {
                    Label(secondaryPage ? "Back" : "Guide", systemImage: secondaryPage ? "chevron.left" : "questionmark.circle")
                        .fixedSize()
                }
                .keyboardShortcut("/", modifiers: .command)
                .help("Commands and privacy (⌘/)")
            }
            .buttonStyle(HeaderButton())
            .padding(.top, 16).padding(.horizontal, 22)
        }
        .foregroundStyle(.white)
        .frame(height: height)
    }

    private var composer: some View {
        let recording = session.voiceState == .listening
        return VStack(spacing: 11) {
            HStack(spacing: 10) {
                TextField(session.source == nil ? "Ask Igris or type a command…" : "Ask about this source…",
                          text: Binding(get: { session.input }, set: { value in session.edit(value) }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .regular))
                    .focused($inputFocused)
                    .autocorrectionDisabled(true)
                    .disabled(session.busy && !session.canInterrupt)
                    .accessibilityLabel("Ask Igris")
                    .onSubmit { if !session.input.isEmpty { session.submit() } }
                Button { session.toggleVoice() } label: {
                    Image(systemName: recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(recording ? .white : tint)
                        .frame(width: 38, height: 38)
                        .background(recording ? Color.red : tint.opacity(0.11), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled((session.work != nil && !session.canInterrupt) || (session.voiceState != .idle && !recording))
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .accessibilityLabel(recording ? "Stop recording" : "Speak a command")
                .help(recording ? "Stop (⌘D)" : "Speak a command (⌘D) or dictate a draft (⇧⌘D)")
                .contextMenu {
                    Button("Speak a command") { session.toggleVoice() }.disabled(session.busy)
                    Button("Dictate a draft") { session.toggleVoice(dictate: true) }.disabled(session.busy)
                }
                Button { session.submit() } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Color.dive.opacity(canSubmit ? 1 : 0.54), in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .accessibilityLabel("Ask")
                .help("Ask (Return)")
            }
            HStack(spacing: 8) {
                if session.voiceState != .idle {
                    Image(systemName: "waveform")
                        .foregroundStyle(.red)
                    Text(voiceHint)
                    Spacer()
                    Button("Cancel") { session.cancel() }.buttonStyle(.link)
                } else {
                    if session.source != nil {
                        Button { session.clear() } label: {
                            let name = session.textSource != nil ? "Text" : (session.snapshot?.isSample == true ? "Sample" : "Snapshot")
                            Label((session.source?.limited == true ? "Partial " + name.lowercased() : name) + "  ×",
                                  systemImage: session.textSource != nil ? "doc.text" : "photo")
                        }
                        .help("Remove this source and clear the session")
                        .accessibilityLabel(session.textSource != nil ? "Clear text and session" : "Clear snapshot and session")
                        .buttonStyle(PillButton(tint: tint))
                    } else {
                        Button { session.chooseWindow() } label: {
                            Label("Choose window", systemImage: "macwindow.badge.plus")
                        }
                        .help("Read one window. Avoid sensitive content. (⇧⌘O)")
                        .keyboardShortcut("o", modifiers: [.command, .shift])
                        .disabled(session.busy)
                        .buttonStyle(PillButton(tint: tint))
                    }
                    if session.source == nil {
                        Button { session.beginText() } label: { Label("Text", systemImage: "doc.text") }
                            .buttonStyle(PillButton(tint: tint)).disabled(session.busy)
                            .help("Type or paste a block of text")
                    }
                    Button { session.showLibrary() } label: { Label("Tools", systemImage: "square.grid.2x2") }
                        .buttonStyle(PillButton(tint: tint)).disabled(session.busy)
                        .help("Search and pin commands (⌘K)")
                    Spacer()
                    Menu {
                        Button("Auto · On-device AI when needed") { session.setAI(true) }
                        Button("Built-ins only · No language model") { session.setAI(false) }
                    } label: {
                        Label(session.aiEnabled ? "On device · Auto" : "Built-ins only", systemImage: "lock.fill")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    }
                    .fixedSize().menuStyle(.borderlessButton)
                    .help("No cloud model. Choose Built-ins only to disable generated replies.")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .frame(height: 26)
        }
        .padding(.leading, 18).padding(.trailing, 14).padding(.top, 13).padding(.bottom, 12)
        .background(surface, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .stroke(inputFocused ? tint.opacity(0.38) : Color.primary.opacity(0.10), lineWidth: 1)
        }
        .shadow(color: Color(red: 0.07, green: 0.11, blue: 0.29).opacity(0.105), radius: 12, y: 5)
    }

    private var canSubmit: Bool {
        !session.busy && !session.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var voiceHint: String {
        switch session.voiceState {
        case .authorizing: "Waiting for permission…"
        case .listening: session.dictating ? "Dictating a draft · 20 second limit" : "Listening in English · Up to 20 seconds"
        case .finishing: "Finishing on this Mac…"
        case .idle: ""
        }
    }

    private func suggestions(compact: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text("PINNED COMMANDS").tracking(1.15)
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
                    .padding(.leading, 6).padding(.bottom, 6)
                ForEach(Array(session.pinned.enumerated()), id: \.element) { index, itemID in
                    if let item = Catalog.item(itemID) {
                        let hue: Color = index == 0 ? tint : (index == 1 ? (dark ? .mint : Color.teal) : (dark ? .pink : Color.indigo))
                        Suggestion(icon: item.icon, accent: hue, title: item.title,
                                   subtitle: item.detail, hint: itemID == "demo" ? "Demo" : nil) {
                            session.perform(item)
                        }
                    }
                }
            }
            .disabled(session.busy)
            .padding(.vertical, compact ? 10 : 21)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func loading(_ work: Session.Work) -> some View {
        VStack(spacing: 13) {
            ProgressView().controlSize(.small)
            if session.draft.isEmpty {
                Text(work.rawValue).font(.headline)
            } else {
                ScrollView {
                    Text(verbatim: session.draft).lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                }
            }
            if work == .choosing {
                Text("Avoid windows with private information.").foregroundStyle(.secondary)
            }
            Button("Stop") { session.cancel() }
        }.padding(.vertical, 14)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                if !session.shortcut.isEmpty {
                    Text(session.shortcut).fontWeight(.medium).foregroundStyle(.primary)
                    Button("Quick bar") { session.setCompact(true) }
                        .buttonStyle(.plain).disabled(secondaryPage || session.preview != nil)
                        .help("Switch to the compact command bar (⇧⌘B)")
                } else {
                    Text("Open from the menu bar")
                }
                Button("⌘K  Commands") { session.showLibrary() }.buttonStyle(.plain)
                    .disabled(session.busy || session.writing).padding(.leading, 12)
                Spacer()
                if !session.home {
                    Image(systemName: "timer").imageScale(.small)
                    Text("3 min idle limit")
                }
                Button { NSApp.terminate(nil) } label: {
                    Label("Quit", systemImage: "power")
                }
                .buttonStyle(.plain).padding(.leading, 13).keyboardShortcut("q")
                .help("Quit Igris (⌘Q)")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 29).frame(height: 41)
        }
    }
}

private struct HeaderButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).frame(height: 28)
            .background(.black.opacity(configuration.isPressed ? 0.48 : 0.27), in: Capsule())
            .overlay { Capsule().stroke(.white.opacity(0.28), lineWidth: 1) }
            .contentShape(Capsule())
    }
}

struct PillButton: ButtonStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).foregroundStyle(tint)
            .padding(.horizontal, 10).frame(height: 26)
            .background(tint.opacity(configuration.isPressed ? 0.20 : 0.085), in: Capsule())
            .contentShape(Capsule())
    }
}

private struct Suggestion: View {
    let icon: String
    let accent: Color
    let title: String
    let subtitle: String
    var hint: String? = nil
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(accent).frame(width: 39, height: 39)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                if let hint {
                    Text(hint).font(.system(size: 11, weight: .medium)).foregroundStyle(accent)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(accent.opacity(0.09), in: Capsule())
                }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).frame(height: 59)
            .background(Color.primary.opacity(hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
