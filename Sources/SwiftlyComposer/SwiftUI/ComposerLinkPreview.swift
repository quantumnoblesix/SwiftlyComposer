#if canImport(UIKit)
import Foundation
import Observation

/// A preview of a link in the message: what the card above the field shows, and
/// what the message can carry so its readers don't have to load the page.
public struct ComposerLinkPreview: Hashable, Sendable {
    /// A picture for the preview.
    public enum ImageSource: Hashable, Sendable {
        /// An encoded image, such as JPEG or PNG.
        case data(Data)
        /// An image file on disk, which stays the provider's to delete.
        case file(URL)
    }

    /// The link as it is written in the message.
    public var url: URL
    public var title: String?
    /// The page's own description of itself.
    public var summary: String?
    public var image: ImageSource?
    /// The site's name, or `nil` to show the link's host.
    public var siteName: String?

    public init(url: URL, title: String? = nil, summary: String? = nil, image: ImageSource? = nil, siteName: String? = nil) {
        self.url = url
        self.title = title
        self.summary = summary
        self.image = image
        self.siteName = siteName
    }

    /// Whether there is more to show than the link itself.
    var hasContent: Bool {
        title?.isEmpty == false || summary?.isEmpty == false || image != nil
    }

    /// The site's name, or the link's host without "www.".
    var displayedSite: String {
        if let siteName, !siteName.isEmpty { return siteName }
        return Self.site(of: url)
    }

    static func site(of url: URL) -> String {
        let host = url.host() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Loads link previews for ``ComposerLinkPreviewModel``.
///
/// Loading a page tells its site the user's IP address and which link they are writing
/// about, before the message is sent and even if it never is. A link can also contain a
/// secret, such as an invitation. An app where that matters can load previews through a
/// server of its own, only ask for them after the user agrees, or have none.
///
/// ``SystemLinkPreviewProvider`` loads pages directly from the device.
public protocol ComposerLinkPreviewProvider: Sendable {
    /// Returns the preview of a link, or `nil` when there is nothing to show.
    /// The task is cancelled when the link changes or leaves the text.
    func preview(for url: URL) async throws -> ComposerLinkPreview?
}

/// Finds the first web link in the text being written and loads its preview.
///
/// Nothing is loaded until the app sets a ``provider``, because loading a page reveals
/// the user's IP address and what they are writing; see ``ComposerLinkPreviewProvider``.
///
/// ```swift
/// let linkPreviews = ComposerLinkPreviewModel(provider: SystemLinkPreviewProvider())
/// linkPreviews.update(text: text)          // whenever the text changes
/// ComposerLinkPreviewCard(model: linkPreviews, theme: theme)
/// let preview = linkPreviews.preview       // when sending
/// ```
@MainActor
@Observable
public final class ComposerLinkPreviewModel {
    public enum State: Hashable, Sendable {
        /// No link, no provider, a preview the user closed, or one that couldn't be loaded.
        case hidden
        case loading(URL)
        case loaded(ComposerLinkPreview)
    }

    public private(set) var state: State = .hidden

    /// The loaded preview, to send with the message.
    public var preview: ComposerLinkPreview? {
        if case .loaded(let preview) = state { preview } else { nil }
    }

    /// Loads the previews. Without one nothing is loaded; setting `nil` hides the
    /// preview and forgets those loaded before.
    @ObservationIgnored public var provider: (any ComposerLinkPreviewProvider)? {
        didSet {
            if provider == nil { cache = [] }
            // Replacing one provider with another only matters for the next link.
            if (provider == nil) != (oldValue == nil) { refresh() }
        }
    }

    /// The web links in the text, in order.
    @ObservationIgnored private var links: [URL] = []
    /// Links whose preview the user closed, until they leave the text.
    @ObservationIgnored private var dismissed: Set<URL> = []
    /// Links without a preview, not tried again until they leave the text.
    @ObservationIgnored private var failed: Set<URL> = []
    /// Loaded previews, most recent last.
    @ObservationIgnored private var cache: [(link: URL, preview: ComposerLinkPreview)] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    /// How many previews are kept, as each can hold an image.
    static let cacheLimit = 20

    /// - Parameters:
    ///   - provider: Loads the previews; `nil` (the default) loads nothing.
    ///   - delay: How long typing has to pause before a preview is loaded.
    public convenience init(provider: (any ComposerLinkPreviewProvider)? = nil, delay: Duration = .milliseconds(700)) {
        self.init(provider: provider, delay: delay) { try await Task.sleep(for: $0) }
    }

    /// `sleep` is replaced in tests.
    init(provider: (any ComposerLinkPreviewProvider)?, delay: Duration, sleep: @escaping @Sendable (Duration) async throws -> Void) {
        self.provider = provider
        self.delay = delay
        self.sleep = sleep
    }

    // MARK: - Updating

    /// Call whenever the text changes, also when it is emptied after sending.
    public func update(text: String) {
        update(links: Self.links(in: text))
    }

    /// Like ``update(text:)``, for text whose links are already known, such as formatted
    /// links. Leave out mentions: they are links too, but not to web pages.
    public func update(links: [URL]) {
        self.links = links.filter(Self.isPreviewable)
        dismissed.formIntersection(self.links)
        failed.formIntersection(self.links)
        refresh()
    }

    /// Hides the preview, or stops loading it, until its link leaves the text.
    public func dismiss() {
        switch state {
        case .hidden: return
        case .loading, .loaded: break
        }
        if let link = links.first { dismissed.insert(link) }
        refresh()
    }

    /// The `http` and `https` links in a text, in order. Addresses written without a
    /// scheme are left out: "readme.md" could be meant as a file and not as a site.
    public nonisolated static func links(in text: String) -> [URL] {
        guard text.contains("://"),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let string = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: string.length)).compactMap { match in
            guard let url = match.url, isPreviewable(url) else { return nil }
            let written = string.substring(with: match.range).lowercased()
            return written.hasPrefix("http://") || written.hasPrefix("https://") ? url : nil
        }
    }

    /// Whether the link leads to a web page and holds no user name or password.
    private nonisolated static func isPreviewable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return false }
        return url.host()?.isEmpty == false && url.user() == nil && url.password() == nil
    }

    // MARK: - Loading

    private func refresh() {
        guard provider != nil, let link = links.first, !dismissed.contains(link), !failed.contains(link) else {
            return show(.hidden)
        }
        if let cached = cache.last(where: { $0.link == link }) {
            return show(.loaded(cached.preview))
        }
        // Typing after the link doesn't start its load over.
        if state == .loading(link) { return }
        show(.hidden)
        task = Task { [weak self, delay, sleep] in
            guard (try? await sleep(delay)) != nil, !Task.isCancelled else { return }
            await self?.load(link)
        }
    }

    private func load(_ link: URL) async {
        guard let provider else { return }
        state = .loading(link)
        let loaded = try? await provider.preview(for: link)
        // Cancelled: the state belongs to another link by now.
        guard !Task.isCancelled else { return }
        task = nil
        guard var preview = loaded, preview.hasContent else {
            failed.insert(link)
            state = .hidden
            return
        }
        preview.url = link
        cache.append((link, preview))
        if cache.count > Self.cacheLimit { cache.removeFirst() }
        state = .loaded(preview)
    }

    /// Cancels what is waiting or loading and shows `newState`.
    private func show(_ newState: State) {
        task?.cancel()
        task = nil
        if state != newState { state = newState }
    }
}

extension Document {
    /// The web links to preview, in order. Leaves out mentions, links in code, and links in
    /// spoilers, whose preview would reveal them.
    var previewableLinks: [URL] {
        var links: [URL] = []
        for paragraph in paragraphs where !paragraph.isCodeBlock {
            // Written addresses can change format halfway.
            var text = ""
            func endText() {
                links += ComposerLinkPreviewModel.links(in: text)
                text = ""
            }
            for inline in paragraph.inlines {
                if case .text(let string, let style) = inline, style.link == nil, style.spoiler == nil, !style.formats.contains(.inlineCode) {
                    text += string
                    continue
                }
                endText()
                if case .text(_, let style) = inline, style.spoiler == nil, let link = style.link.flatMap(URL.init(string:)), links.last != link {
                    links.append(link)
                }
            }
            endText()
        }
        return links
    }
}

/// The strings of link previews, in English by default.
public struct ComposerLinkPreviewStrings: Hashable, Sendable {
    /// Announced by VoiceOver before the preview's title.
    public var linkPreview = "Link preview"
    public var loading = "Loading preview"
    public var remove = "Remove link preview"

    public init() {}
}
#endif
