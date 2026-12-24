import SwiftUI
import SwiftlyComposer

@main
struct ExampleApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct SentMessage: Identifiable {
    let id = UUID()
    var content: ComposerContent
    var note: String?
}

struct ContentView: View {
    @State private var composer = ComposerViewModel()
    @State private var messages: [SentMessage] = []
    @State private var usesBrandTheme = false
    @State private var returnSends = false
    @State private var hasCharacterLimit = false
    @State private var attachmentPlacement = AttachmentPlacementOption.leading
    @State private var holdToRecord = true
    @State private var simulatedMicrophone = true
    @State private var waveformShape = VoiceWaveformStyle.Shape.bars
    @State private var showsTypingIndicator = false
    @AppStorage("unifiedBar") private var unifiedBar = false
    @State private var viewOnce = false
    @State private var allowsMentions = true
    @State private var savedDraft: Data?

    var body: some View {
        NavigationStack {
            MessageList(messages: messages, composer: composer)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ComposerBar(viewModel: composer, placeholder: "Message", onSend: receive)
                        .attachmentActions([
                            .photoLibrary,
                            .camera,
                            .files,
                            .custom(id: "location", title: "Location", image: Image(systemName: "location")) { note("📍 Location") },
                            .custom(id: "poll", title: "Poll", image: Image(systemName: "chart.bar.xaxis")) { note("📊 Poll") },
                            .textFormatting,
                        ])
                        .onAttachments(receive)
                        .expandHandle(.whileFormatting)
                        .attachmentButton(placement: attachmentPlacement.placement)
                        .fieldAccessory(.trailing) {
                            ComposerFieldButton(Image(systemName: "face.smiling"), label: "Stickers") {
                                composer.textView.insertText("😄")
                            }
                        }
                        .trailingAccessory {
                            ComposerCircleButton(Image(systemName: "camera"), label: "Camera") { note("📷 Camera") }
                        }
                        .onEditLastMessage {
                            if let last = messages.last {
                                composer.startEditing(ComposerEdit(id: last.id.uuidString), html: last.content.html)
                            }
                        }
                        .suggestionProvider { suggestion in
                            await SampleData.suggestions(for: suggestion)
                        }
                        .voiceRecordingAccessory {
                            Button { viewOnce.toggle() } label: {
                                Image(systemName: viewOnce ? "1.circle.fill" : "1.circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(viewOnce ? Color.accentColor : .secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("View once")
                            .accessibilityAddTraits(viewOnce ? .isSelected : [])
                        }
                        .topAccessory {
                            if showsTypingIndicator {
                                Text("Alice is typing…")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 6)
                            }
                        }
                }
                .onAppear {
                    composer.textView.accessibilityIdentifier = "composer"
                    composer.theme.barStyle = unifiedBar ? .unified : .separated
                    composer.voiceRecorder = simulatedMicrophone ? SimulatedRecorder() : AudioRecorder()
                }
                .navigationTitle("SwiftlyComposer")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Options", systemImage: "ellipsis.circle") {
                            Toggle("Markdown mode", isOn: $composer.isPlainTextMode)
                            Toggle("Maximise", isOn: $composer.isMaximised)
                            Toggle("Return sends", isOn: $returnSends)
                            Toggle("Brand theme", isOn: $usesBrandTheme)
                            Toggle("One capsule (WhatsApp style)", isOn: $unifiedBar)
                            Toggle("50-character limit", isOn: $hasCharacterLimit)
                            Picker("+ button", selection: $attachmentPlacement) {
                                ForEach(AttachmentPlacementOption.allCases) { Text($0.rawValue).tag($0) }
                            }
                            Section("Voice messages") {
                                Toggle("Hold to record", isOn: $holdToRecord)
                                Toggle("Simulated microphone", isOn: $simulatedMicrophone)
                                Picker("Waveform", selection: $waveformShape) {
                                    ForEach(VoiceWaveformStyle.Shape.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }
                            }
                            Toggle("Typing indicator", isOn: $showsTypingIndicator)
                            Toggle("Allow mentions", isOn: $allowsMentions)
                            Button("Save draft and clear") {
                                savedDraft = try? JSONEncoder().encode(composer.draft)
                                composer.restore(ComposerDraft(html: nil, markdown: ""))
                            }
                            Button("Restore draft") {
                                if let savedDraft, let draft = try? JSONDecoder().decode(ComposerDraft.self, from: savedDraft) {
                                    composer.restore(draft)
                                }
                            }
                            .disabled(savedDraft == nil)
                            Button("Load sample") { composer.setContent(markdown: Self.sample) }
                        }
                    }
                }
                .onChange(of: holdToRecord) { composer.voiceRecordingGesture = holdToRecord ? .hold : .tap }
                .onChange(of: simulatedMicrophone) {
                    composer.voiceRecorder = simulatedMicrophone ? SimulatedRecorder() : AudioRecorder()
                }
                .onChange(of: waveformShape) { composer.theme.waveform = .preset(waveformShape) }
                .onChange(of: returnSends) { composer.returnKeyBehavior = returnSends ? .send : .newline }
                .onChange(of: hasCharacterLimit) { composer.characterLimit = hasCharacterLimit ? 50 : nil }
                .onChange(of: allowsMentions) { composer.allowsMentions = allowsMentions }
                .onChange(of: unifiedBar) { composer.theme.barStyle = unifiedBar ? .unified : .separated }
                .onChange(of: usesBrandTheme) {
                    composer.theme = usesBrandTheme ? .brand : .standard
                    composer.theme.barStyle = unifiedBar ? .unified : .separated
                    composer.mentionRenderer = usesBrandTheme
                        ? PillMentionRenderer(appearance: .text(prefix: "@"))
                        : PillMentionRenderer()
                }
        }
    }

    private func note(_ text: String) {
        messages.append(SentMessage(content: ComposerContent(markdown: text, html: text)))
    }

    private func receive(_ attachments: [ComposerAttachment]) {
        let names = attachments.map(\.fileURL.lastPathComponent).joined(separator: ", ")
        note("📎 \(attachments.count) attachment\(attachments.count == 1 ? "" : "s"): \(names)")
    }

    private func receive(_ message: ComposerMessage) {
        switch message {
        case .text(let content, _, let mode):
            switch mode {
            case .edit(let edit):
                if let index = messages.firstIndex(where: { $0.id.uuidString == edit.id }) {
                    messages[index].content = content
                    messages[index].note = "edited"
                }
            case .reply(let reply):
                messages.append(SentMessage(content: content, note: "reply to \(reply.senderName)"))
            case .newMessage:
                messages.append(SentMessage(content: content))
            }
        case .voice(let voice, _):
            let duration = Duration.seconds(voice.duration).formatted(.time(pattern: .minuteSecond))
            let text = "🎤 Voice message, \(duration)" + (viewOnce ? " (view once)" : "")
            messages.append(SentMessage(content: ComposerContent(markdown: text, html: text), note: voice.fileURL.lastPathComponent))
        }
    }

    static let sample = """
    Hello **SwiftlyComposer**! Try *formatting*, `code` and [links](https://example.org).
    - Lists
      - can nest
    > Quotes
    ```
    let code = "blocks"
    ```
    """
}

enum AttachmentPlacementOption: String, CaseIterable, Identifiable {
    case leading = "+ on the left"
    case insideStart = "+ inside, start"
    case insideEnd = "+ inside, end"

    var id: Self { self }

    var placement: ComposerAccessoryPlacement {
        switch self {
        case .leading: .leading
        case .insideStart: .insideField(.leading)
        case .insideEnd: .insideField(.trailing)
        }
    }
}

extension ComposerTheme {
    /// An example of a branded theme: accent colour, solid field and border.
    static var brand: ComposerTheme {
        var theme = ComposerTheme.with(font: ComposerStyle.font(named: "AvenirNext-Regular", size: 17), accent: Color(red: 0.22, green: 0.69, blue: 0.6))
        theme.surface = .solid(Color(.secondarySystemBackground))
        theme.colors.fieldBorder = Color(.separator)
        theme.text.mentionTextColor = .systemBlue
        theme.text.listMarkerColor = UIColor(red: 0.22, green: 0.69, blue: 0.6, alpha: 1)
        theme.icons.send = Image(systemName: "paperplane.fill")
        return theme
    }
}

struct MessageList: View {
    let messages: [SentMessage]
    let composer: ComposerViewModel

    var body: some View {
        List(messages) { message in
            VStack(alignment: .leading, spacing: 6) {
                if let note = message.note {
                    Text(note).font(.caption2).foregroundStyle(.tertiary)
                }
                Text(message.content.markdown)
                    .accessibilityIdentifier("message.markdown")
                Text(message.content.html)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("message.html")
            }
            .contextMenu {
                Button("Reply", systemImage: "arrowshape.turn.up.left") {
                    composer.startReply(ComposerReply(id: message.id.uuidString, senderName: "Me", preview: message.content.markdown))
                }
                Button("Edit", systemImage: "pencil") {
                    composer.startEditing(ComposerEdit(id: message.id.uuidString), html: message.content.html)
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if messages.isEmpty {
                ContentUnavailableView("No messages", systemImage: "text.bubble", description: Text("Sent messages show their Markdown and HTML here. Long-press one to reply or edit."))
            }
        }
    }
}
