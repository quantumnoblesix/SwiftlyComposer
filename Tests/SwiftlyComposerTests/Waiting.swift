#if canImport(UIKit)
import Foundation
import Testing

/// Waits until `condition` holds, which normally takes milliseconds. The limit is generous
/// because CI machines can be far slower. The test stops there, as what follows relies on it.
@MainActor
func waitUntil(_ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(90)
    while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    try #require(condition(), comment, sourceLocation: sourceLocation)
}
#endif
