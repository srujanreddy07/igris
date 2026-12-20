import SwiftUI

struct LiveBar: View {
    @ObservedObject var live: LiveConversation
    let shortcut: String
    #if IGRIS_CONTROL
    static let height: CGFloat = 304
    #else
    static let height: CGFloat = 216
    #endif
    private static let badge = Artwork.icon(128)
    private var accent: Color { live.isListening ? Color(red: 1, green: 0.48, blue: 0.53) : .lilac }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                Image(decorative: Self.badge, scale: 2).resizable().frame(width: 38, height: 38)
                #if IGRIS_CONTROL
                Text("IGRIS CONTROL").tracking(1).font(.system(size: 13, weight: .semibold, design: .serif))
                #else
                Text("IGRIS").tracking(2).font(.system(size: 16, weight: .semibold, design: .serif))
                #endif
                Capsule().fill(Color.white.opacity(0.22)).frame(width: 1, height: 16)
                Image(systemName: live.isListening ? "mic.fill" : (live.phase == .speaking ? "speaker.wave.2.fill" : "waveform"))
                    .foregroundStyle(accent)
                Text(live.dictating && live.isListening ? "Dictating" : live.phase.rawValue)
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                Spacer()
                if !live.inSetup {
                    Text(String(format: "%d:%02d", live.seconds / 60, live.seconds % 60))
                        .monospacedDigit().font(.callout).foregroundStyle(.secondary)
                    Button { live.toggleMute() } label: {
                        Image(systemName: live.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 27, height: 25)
                    }.buttonStyle(.plain).help(live.muted ? "Speak replies" : "Mute replies")
                        .accessibilityLabel(live.muted ? "Speak replies" : "Mute replies")
                    Button { live.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                        .buttonStyle(.borderedProminent).tint(Color(red: 0.71, green: 0.16, blue: 0.23))
                }
            }
            if live.inSetup { setup } else { active }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red: 0.066, green: 0.06, blue: 0.12),
                                            Color(red: 0.15, green: 0.10, blue: 0.27)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var setup: some View {
        #if IGRIS_CONTROL
        Text("Say “Open PyCharm” or “Open Chrome.” Click where you want to write, then say “Type hello” or “Start typing.” Say “Stop typing” to return to commands.")
            .font(.system(size: 14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 12) {
            Button(live.controlsEnabled ? "Disable controls" : "Allow Accessibility") { live.toggleControls() }
            Toggle("Direct typing", isOn: $live.directTyping)
                .disabled(!live.controlsEnabled).toggleStyle(.checkbox)
            Spacer()
            Picker("Session", selection: Binding(get: { live.duration / 60 }, set: { live.setMinutes($0) })) {
                ForEach([3, 15, 30, 60], id: \.self) { Text("\($0) min").tag($0) }
            }.labelsHidden().frame(width: 90).accessibilityLabel("Session length")
        }.disabled(live.phase != .ready)
        Text("Nearby voices can open apps and sites\(live.directTyping && live.controlsEnabled ? " and type without review" : ""). Only start in a trusted place.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Text(verbatim: live.response.isEmpty ? (live.voiceReady ? "Voice is ready. Say “Stop listening” to finish." : "Start listening will request Microphone and Speech Recognition.") : live.response)
            .font(.callout).foregroundStyle(Color.lilac).lineLimit(2)
            .task {
                while !Task.isCancelled {
                    live.refreshPermissions()
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
        #else
        Text("Talk hands-free for 3 minutes across apps. Nearby voices can open verified apps and sites. Say “Confirm search” to share a query with a website.")
            .font(.system(size: 14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        if !live.response.isEmpty {
            Text(verbatim: live.response).font(.callout).foregroundStyle(Color.lilac).lineLimit(2)
        } else {
            Text(live.hasSource ? "Replies may read your selected source aloud." : "Igris pauses the mic while speaking. Say “Stop listening” to finish.")
                .font(.callout).foregroundStyle(Color.lilac)
        }
        #endif
        Spacer(minLength: 0)
        HStack(spacing: 13) {
            Toggle("Speak replies", isOn: Binding(get: { !live.muted }, set: { _ in live.toggleMute() }))
                .toggleStyle(.checkbox).font(.callout)
            Spacer()
            #if IGRIS_CONTROL
            Button { PhoneStation.shared.show() } label: { Label("iPhone", systemImage: "iphone") }
                .disabled(live.phase != .ready)
            #endif
            Button("Cancel") { live.stop() }
            Button("Start listening") { live.start() }
                .buttonStyle(.borderedProminent).tint(Color.dive).disabled(live.phase != .ready)
                .keyboardShortcut(.return, modifiers: .command)
        }.controlSize(.large)
    }

    @ViewBuilder private var active: some View {
        Text(verbatim: live.transcript.isEmpty ? "Try “Open Chrome” or “What time is it in London?”" : live.transcript)
            .font(.system(size: 14)).foregroundStyle(Color.lilac).lineLimit(1).truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
        ScrollView {
            Text(verbatim: live.response.isEmpty ? (live.phase == .thinking ? "Working on this Mac…" : "At your command, my liege.") : live.response)
                .font(.system(size: live.pendingSearch == nil ? 17 : 15, weight: .medium))
                .textSelection(.enabled).lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.id(live.pendingSearch?.search)
        #if IGRIS_CONTROL
        if let review = live.review {
            Text("Say “\(review.confirmation.capitalized)” or “Cancel” within 15 seconds.").foregroundStyle(Color.lilac)
        } else if let label = live.typingLabel {
            Label("Typing in \(label)  ·  Say “Stop typing” for commands.", systemImage: "keyboard")
                .font(.callout.bold()).foregroundStyle(Color.lilac)
        } else if live.controlsEnabled {
            Text(live.directTyping ? "Direct typing on  ·  Click a text field and say “Start typing”." : "Review mode  ·  Try “New tab” in Chrome or “Type hello”.")
                .font(.callout).foregroundStyle(Color.lilac)
        }
        #endif
        Divider().overlay(Color.white.opacity(0.06))
        HStack(spacing: 9) {
            if live.pendingSearch != nil {
                Text(live.caption).foregroundStyle(Color.lilac)
                Spacer()
                Text("Say “Confirm search” or “Cancel”").fontWeight(.semibold)
            } else {
                Text(live.caption.isEmpty ? (shortcut.isEmpty ? "Use Stop to finish" : "\(shortcut) to stop and hide") : live.caption)
                    .foregroundStyle(Color.lilac)
                Spacer()
                if live.canSkip {
                    Button("Skip") { live.skip() }
                } else if live.isListening {
                    #if IGRIS_CONTROL
                    Button(live.typingLabel != nil ? "Stop typing" : "Done speaking") { live.endPhrase() }
                    #else
                    Button("Done speaking") { live.endPhrase() }
                    #endif
                } else {
                    Text("Microphone off").foregroundStyle(.secondary)
                }
            }
        }.font(.callout).frame(height: 24)
    }
}
