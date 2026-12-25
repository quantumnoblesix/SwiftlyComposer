#if canImport(UIKit)
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import SwiftlyComposer

/// Loads previews when the test says so.
@MainActor
private final class FakePreviewProvider: ComposerLinkPreviewProvider {
    private(set) var requested: [URL] = []
    private(set) var cancelled: [URL] = []
    private var waiting: [URL: CheckedContinuation<ComposerLinkPreview?, any Error>] = [:]

    @MainActor func preview(for url: URL) async throws -> ComposerLinkPreview? {
        requested.append(url)
        let preview = try await withCheckedThrowingContinuation { waiting[url] = $0 }
        if Task.isCancelled { cancelled.append(url) }
        return preview
    }

    func finish(_ url: URL, with result: Result<ComposerLinkPreview?, any Error>) {
        waiting.removeValue(forKey: url)?.resume(with: result)
    }

    func succeed(_ url: URL, title: String = "Title") {
        finish(url, with: .success(ComposerLinkPreview(url: url, title: title)))
    }
}

/// A pause in typing that ends when the test says so.
@MainActor
private final class FakePause {
    private(set) var started = 0
    private(set) var cancelled = 0
    private var waiting: [Int: CheckedContinuation<Void, any Error>] = [:]

    func sleep() async throws {
        started += 1
        let id = started
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    cancelled += 1
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiting[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor in
                guard let continuation = self.waiting.removeValue(forKey: id) else { return }
                self.cancelled += 1
                continuation.resume(throwing: CancellationError())
            }
        }
    }

    /// Lets the time of every pause pass.
    func end() {
        let continuations = waiting.values
        waiting = [:]
        for continuation in continuations { continuation.resume() }
    }
}

@MainActor
private func eventually(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
    let deadline = ContinuousClock.now + .seconds(90)
    while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    #expect(condition(), sourceLocation: sourceLocation)
}

/// Gives everything that could still happen the chance to.
@MainActor
private func settle() async {
    for _ in 0..<50 { await Task.yield() }
}

@MainActor
@Suite struct LinkPreviewTests {
    private let provider = FakePreviewProvider()
    private let pause = FakePause()
    private let a = URL(string: "https://a.example/page")!
    private let b = URL(string: "https://b.example")!

    private func makeModel(hasProvider: Bool = true) -> ComposerLinkPreviewModel {
        ComposerLinkPreviewModel(provider: hasProvider ? provider : nil, delay: .seconds(1)) { [pause] _ in try await pause.sleep() }
    }

    /// Writes a text and waits until its preview is being loaded.
    private func startLoading(_ model: ComposerLinkPreviewModel, _ text: String, _ url: URL) async {
        let count = provider.requested.count
        let pauses = pause.started
        model.update(text: text)
        await eventually { pause.started == pauses + 1 }
        pause.end()
        await eventually { provider.requested.count == count + 1 }
        #expect(model.state == .loading(url))
    }

    // MARK: Finding links

    @Test(arguments: [
        ("see https://a.example/page, ok", ["https://a.example/page"]),
        ("(http://a.example) https://b.example.", ["http://a.example", "https://b.example"]),
        ("[text](https://a.example/page)", ["https://a.example/page"]),
        ("readme.md www.example.com example.com", []),
        ("mailto:me@example.com ftp://a.example tel://123", []),
        ("https://user:secret@a.example", []),
        ("HTTPS://a.example", ["HTTPS://a.example"]),
        ("", []),
    ])
    func webLinksAreFound(text: String, expected: [String]) {
        #expect(ComposerLinkPreviewModel.links(in: text).map(\.absoluteString) == expected)
    }

    // MARK: Loading

    @Test func nothingIsLoadedWithoutAProvider() async {
        let model = makeModel(hasProvider: false)
        model.update(text: "https://a.example/page")
        await settle()
        #expect(pause.started == 0)
        #expect(model.state == .hidden)

        // Choosing one later previews the link that is already there.
        model.provider = provider
        await eventually { pause.started == 1 }
        pause.end()
        await eventually { provider.requested == [a] }

        // Removing it cancels the load.
        model.provider = nil
        #expect(model.state == .hidden)
        provider.succeed(a)
        await eventually { provider.cancelled == [a] }
        #expect(model.state == .hidden)
    }

    @Test func loadingWaitsUntilTypingPauses() async {
        let model = makeModel()
        for (index, text) in ["https://a.example/p", "https://a.example/pa", "https://a.example/page", "https://a.example/page hi"].enumerated() {
            model.update(text: text)
            await eventually { pause.started == index + 1 }
        }
        await eventually { pause.cancelled == 3 }
        #expect(provider.requested.isEmpty)
        #expect(model.state == .hidden)
        pause.end()
        await eventually { provider.requested == [a] }
        provider.succeed(a, title: "Page")
        await eventually { model.preview?.title == "Page" }
        #expect(provider.requested == [a])
    }

    @Test func theDefaultDelayUsesRealTime() async throws {
        let model = ComposerLinkPreviewModel(provider: provider, delay: .milliseconds(1))
        model.update(text: "https://a.example/page")
        try await waitUntil { !provider.requested.isEmpty }
        #expect(provider.requested == [a])
        provider.succeed(a)
    }

    @Test func typingAfterTheLinkKeepsItsLoad() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        model.update(text: "https://a.example/page and more")
        await settle()
        #expect(model.state == .loading(a))
        #expect(pause.started == 1)
        provider.succeed(a)
        await eventually { model.preview != nil }
        #expect(provider.cancelled.isEmpty)
    }

    @Test func anotherLinkCancelsTheLoad() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        await startLoading(model, "https://b.example", b)
        // The outdated answer arrives last and changes nothing.
        provider.succeed(b, title: "B")
        await eventually { model.preview?.title == "B" }
        provider.succeed(a, title: "A")
        await eventually { provider.cancelled == [a] }
        await settle()
        #expect(model.preview?.title == "B")
    }

    @Test func removingTheLinkHidesThePreview() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        provider.succeed(a)
        await eventually { model.preview != nil }
        model.update(text: "")
        #expect(model.state == .hidden)
        #expect(model.preview == nil)
    }

    @Test func onlyTheFirstLinkIsPreviewed() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page https://b.example", a)
        provider.succeed(a)
        await eventually { model.preview?.url == a }
        await settle()
        #expect(provider.requested == [a])
    }

    @Test func knownLinksAreFiltered() async {
        let model = makeModel()
        model.update(links: [URL(string: "mailto:me@example.com")!, URL(string: "https://me:pw@a.example")!, b])
        await eventually { pause.started == 1 }
        pause.end()
        await eventually { provider.requested == [b] }
        provider.succeed(b)
    }

    @Test func thePreviewKeepsTheLinkAsWritten() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        provider.finish(a, with: .success(ComposerLinkPreview(url: b, title: "Moved")))
        await eventually { model.preview != nil }
        #expect(model.preview?.url == a)
    }

    // MARK: Cache

    @Test func aLoadedPreviewIsNotLoadedAgain() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        provider.succeed(a, title: "A")
        await eventually { model.preview != nil }
        model.update(text: "")
        model.update(text: "again https://a.example/page")
        // At once, without a pause.
        #expect(model.preview?.title == "A")
        await settle()
        #expect(provider.requested == [a])
    }

    @Test func theCacheIsLimitedAndForgottenWithItsProvider() async {
        let model = makeModel()
        for index in 0...ComposerLinkPreviewModel.cacheLimit {
            let url = URL(string: "https://a.example/\(index)")!
            await startLoading(model, url.absoluteString, url)
            provider.succeed(url)
            await eventually { model.preview != nil }
        }
        model.update(text: "https://a.example/1")
        #expect(model.preview != nil)
        model.update(text: "https://a.example/0")
        #expect(model.preview == nil)
        model.provider = nil
        model.provider = provider
        model.update(text: "https://a.example/1")
        #expect(model.preview == nil)
    }

    // MARK: Failures

    @Test(arguments: [true, false])
    func failuresHideThePreviewAndAreNotRepeated(throwing: Bool) async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        provider.finish(a, with: throwing ? .failure(URLError(.notConnectedToInternet)) : .success(ComposerLinkPreview(url: a, title: "")))
        await eventually { model.state == .hidden }
        model.update(text: "https://a.example/page and")
        await settle()
        #expect(pause.started == 1)
        // Writing the link anew tries again.
        model.update(text: "")
        await startLoading(model, "https://a.example/page", a)
        provider.succeed(a)
        await eventually { model.preview != nil }
    }

    // MARK: Dismissing

    @Test func aDismissedPreviewStaysAwayUntilItsLinkLeaves() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        provider.succeed(a)
        await eventually { model.preview != nil }
        model.dismiss()
        #expect(model.state == .hidden)
        model.update(text: "https://a.example/page and https://b.example")
        #expect(model.state == .hidden)
        // Another link in front gets its own preview, and doesn't bring the first one back.
        await startLoading(model, "https://b.example https://a.example/page", b)
        model.update(text: "https://a.example/page")
        #expect(model.state == .hidden)

        model.update(text: "")
        model.update(text: "https://a.example/page")
        #expect(model.preview?.url == a)
        provider.succeed(b)
    }

    @Test func dismissingStopsTheLoad() async {
        let model = makeModel()
        await startLoading(model, "https://a.example/page", a)
        model.dismiss()
        #expect(model.state == .hidden)
        provider.succeed(a)
        await eventually { provider.cancelled == [a] }
        #expect(model.state == .hidden)
    }

    @Test func dismissingNothingHasNoEffect() async {
        let model = makeModel()
        model.update(text: "https://a.example/page")
        await eventually { pause.started == 1 }
        model.dismiss()
        pause.end()
        await eventually { provider.requested == [a] }
        provider.succeed(a)
        await eventually { model.preview != nil }
    }

    // MARK: Card and image

    @Test func siteNames() {
        #expect(ComposerLinkPreview(url: URL(string: "https://www.example.org/x")!).displayedSite == "example.org")
        #expect(ComposerLinkPreview(url: a, siteName: "Site").displayedSite == "Site")
        #expect(ComposerLinkPreview(url: a, siteName: "").displayedSite == "a.example")
    }

    @Test func imagesAreReduced() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let large = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000), format: format).image {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        }
        let data = try #require(large.pngData())
        let reduced = try #require(SystemLinkPreviewProvider.reduced(data).flatMap(UIImage.init(data:)))
        #expect(reduced.size == CGSize(width: 600, height: 300))
        #expect(SystemLinkPreviewProvider.reduced(Data("no image".utf8)) == nil)

        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(ComposerLinkPreview.thumbnail(of: .file(file), maximumSize: 100)?.size.width == 100)
    }

    @Test func theCardOnlyTakesRoomWithSomethingToShow() {
        func height(_ state: ComposerLinkPreviewModel.State) -> CGFloat {
            let card = ComposerLinkPreviewCard(state: state, theme: .standard) {}
            return UIHostingController(rootView: card).sizeThatFits(in: CGSize(width: 360, height: 1000)).height
        }
        #expect(height(.hidden) == 0)
        #expect(height(.loading(a)) >= 44)
        #expect(height(.loaded(ComposerLinkPreview(url: a, title: "Title"))) == height(.loading(a)))
    }
}
#endif
