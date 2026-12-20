import SwiftUI

struct QuickBar: View {
    @ObservedObject var session: Session
    @FocusState private var focused: Bool

    private static let badge = Artwork.icon(128)

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Image(decorative: Self.badge, scale: 2)
                    .resizable().frame(width: 44, height: 44)
                TextField("At your command…", text: Binding(get: { session.input }, set: { session.edit($0) }))
                    .textFieldStyle(.plain).font(.system(size: 18))
                    .focused($focused).autocorrectionDisabled(true)
                    .disabled(session.busy && !session.canInterrupt)
                    .accessibilityLabel("Ask Igris")
                    .onSubmit { if !session.input.isEmpty { session.submit() } }
                if session.busy || session.speaking {
                    Button {
                        if session.voiceState == .listening { session.toggleVoice() }
                        else { session.cancel() }
                    } label: {
                        Label(session.voiceState == .listening ? "Done" : "Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(.borderedProminent).tint(.red)
                } else {
                    Button { session.prepareLive() } label: {
                        Label("Live", systemImage: "waveform")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.lilac)
                    }.help("Talk hands-free across apps (⇧⌘L)")
                    Button { session.toggleVoice() } label: { Image(systemName: "mic.fill") }
                        .help("Speak (⌘D)").accessibilityLabel("Speak")
                        .keyboardShortcut("m", modifiers: [.command, .shift])
                    Button { session.submit() } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                        .disabled(session.input.isEmpty).accessibilityLabel("Ask")
                }
                Button { session.setCompact(false) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .accessibilityLabel("Expand").help("Expand (⇧⌘B)")
                Button { NSApp.keyWindow?.performClose(nil) } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Clear and hide")
            }
            .buttonStyle(.plain).font(.system(size: 16))
            HStack(spacing: 11) {
                if session.busy {
                    Text(session.work?.rawValue ?? (session.voiceState == .listening ? (session.dictating ? "Dictating · 20 second limit" : "Listening · 20 second limit") : "Preparing voice…"))
                    Spacer()
                    Button("Cancel") { session.cancel() }
                } else if !session.message.isEmpty {
                    Text(verbatim: session.message).lineLimit(1).help(session.message)
                    Spacer()
                } else {
                    Button { session.showLibrary() } label: { Label("Tools", systemImage: "square.grid.2x2") }
                    Button { session.chooseWindow() } label: { Label("Window", systemImage: "macwindow") }
                    Button { session.beginText() } label: { Label("Text", systemImage: "doc.text") }
                    if session.hasData { Button("Clear") { session.clear() } }
                    Spacer()
                    if let answer = session.answer {
                        Button(session.focusedMatch == nil ? "Copy" : "Copy line") { session.copyAnswer() }
                        Text(answer.usage)
                    } else {
                        Text("⌘D  Voice    ·    ⌘K  Commands")
                    }
                }
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.lilac)
            .padding(.horizontal, 6)
            if let body = session.resultText ?? (session.draft.isEmpty ? nil : session.draft) {
                Divider()
                ScrollView {
                    Text(verbatim: body).textSelection(.enabled).font(.body).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .topLeading).padding(.horizontal, 6)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15).padding(.top, 10).padding(.bottom, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.07, green: 0.066, blue: 0.13),
                                            Color(red: 0.16, green: 0.102, blue: 0.26)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
        .onAppear { focused = true }
        .onChange(of: session.focus) { _, _ in focused = true }
    }
}
