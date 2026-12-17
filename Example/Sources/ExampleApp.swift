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
    let content: ComposerContent
}

struct ContentView: View {
    @State private var composer = ComposerViewModel()
    @State private var messages: [SentMessage] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MessageList(messages: messages)
                if let suggestion = composer.suggestion {
                    SuggestionList(composer: composer, suggestion: suggestion)
                }
                ComposerBar(composer: composer, send: send)
            }
            .onAppear { composer.textView.accessibilityIdentifier = "composer" }
            .navigationTitle("SwiftlyComposer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Options", systemImage: "ellipsis.circle") {
                        Toggle("Markdown mode", isOn: $composer.isPlainTextMode)
                        Toggle("Maximise", isOn: $composer.isMaximised)
                        Button("Load sample") { composer.setContent(markdown: Self.sample) }
                    }
                }
            }
        }
    }

    private func send() {
        guard !composer.isEmpty else { return }
        messages.append(SentMessage(content: composer.content))
        composer.clear()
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

struct MessageList: View {
    let messages: [SentMessage]

    var body: some View {
        List(messages) { message in
            VStack(alignment: .leading, spacing: 6) {
                Text(message.content.markdown)
                    .accessibilityIdentifier("message.markdown")
                Text(message.content.html)
                    .accessibilityIdentifier("message.html")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.plain)
        .overlay {
            if messages.isEmpty {
                ContentUnavailableView("No messages", systemImage: "text.bubble", description: Text("Sent messages show their Markdown and HTML here."))
            }
        }
    }
}
