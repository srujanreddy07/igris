import SwiftUI

struct CommandLibrary: View {
    @ObservedObject var session: Session
    @State private var filter = ""
    @State private var selected = 0
    @FocusState private var isFocused: Bool
    private var matches: [CatalogItem] { Catalog.matches(filter) }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search tools and apps…", text: $filter)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17))
                    .focused($isFocused)
                    .onChange(of: filter) { _, _ in selected = 0; session.activity() }
                    .onSubmit { if matches.indices.contains(selected) { session.perform(matches[selected]) } }
                    .onKeyPress(.upArrow) { selected = max(0, selected - 1); return .handled }
                    .onKeyPress(.downArrow) { selected = max(0, min(matches.count - 1, selected + 1)); return .handled }
                Text("\(matches.count) commands").font(.caption).foregroundStyle(.secondary)
            }
            .padding(13)
            .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Text("Pin up to three commands to your home screen.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Reset pins") { session.resetPins() }.buttonStyle(.link)
            }.padding(.horizontal, 5)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 10) {
                                Button { session.perform(item) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: item.icon).frame(width: 26).foregroundStyle(.tint)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(verbatim: item.title).fontWeight(.semibold)
                                            Text(verbatim: item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        if index == selected { Image(systemName: "return").foregroundStyle(.secondary) }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                Button { session.togglePin(item) } label: {
                                    Image(systemName: session.pinned.contains(item.id) ? "pin.fill" : "pin").frame(width: 32, height: 30)
                                }
                                .buttonStyle(.borderless)
                                .help(session.pinned.contains(item.id) ? "Unpin from home" : "Pin to home")
                                .accessibilityLabel((session.pinned.contains(item.id) ? "Unpin " : "Pin ") + item.title)
                            }
                            .padding(.horizontal, 10).frame(height: 51)
                            .background(Color.lilac.opacity(index == selected ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 10))
                            .id(index)
                        }
                        if matches.isEmpty { Text("No matches. Try “time”, “emails” or “notes”.").padding(.top, 35) }
                    }
                }
                .onChange(of: selected) { _, index in proxy.scrollTo(index) }
            }
        }
        .padding(.vertical, 15)
        .onAppear { isFocused = true }
    }
}

struct TextWorkspace: View {
    @ObservedObject var session: Session
    @State private var text: String

    init(session: Session) {
        self.session = session
        _text = State(initialValue: session.offeredText ?? "")
    }
    @FocusState private var writing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(session.dictating ? "Review dictation" : (session.offeredText == nil ? "Work with text" : "Review selected text")).font(.title2.bold())
            Text("Use text replaces the current source for this session. Igris reads the first 400 nonempty lines.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $text).font(.body)
                .scrollContentBackground(.hidden).autocorrectionDisabled()
                .focused($writing)
                .onChange(of: text) { _, _ in session.activity() }
                .padding(12).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).stroke(.secondary.opacity(0.2)) }
                .accessibilityLabel("Source text")
            HStack {
                let bytes = text.utf8.count
                let over = bytes > Document.maximumTextBytes
                Text("\(bytes) / \(Document.maximumTextBytes) bytes")
                    .help("The limit is 64,000 UTF-8 bytes. A character can use more than one byte.")
                    .font(.callout).foregroundStyle(over ? .red : .secondary)
                Spacer()
                Button("Cancel") { session.endText() }
                Button("Copy draft") { session.copyDraft(text) }
                    .disabled(over || text.isEmpty)
                Button("Use text") { session.acceptText(text) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(over || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .controlSize(.large)
        }
        .padding(.vertical, 18).onAppear { writing = true }
    }
}
