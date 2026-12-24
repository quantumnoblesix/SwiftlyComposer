# Contributing

Thanks for helping! A few rules keep the project healthy.

## Your own work

Contribute only code, tests and assets that you wrote or that are licensed compatibly with
Apache-2.0, and say where they come from.

## Security problems

Report them privately, as [SECURITY.md](SECURITY.md) explains, not in an issue or pull request.

## Branches (git-flow)

- `main` holds releases; every release is tagged (`0.1.0`, `0.2.0`, …).
- `develop` is the integration branch.
- Work happens on `feature/<name>` branches from `develop`, merged back with `--no-ff`.
- Releases use `release/<version>` and fixes to a release use `hotfix/<version>`.

## Commit messages

Start every commit message with one of:

- `wip:` progress on a feature that isn't finished yet
- `fix:` a correction
- `done:` the commit that completes a feature, milestone or release

## Tests

```bash
swift test
```

UIKit, snapshot and UI tests run on an iOS simulator:

```bash
xcodebuild test -scheme SwiftlyComposer-Package -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:SwiftlyComposerTests
```

```bash
cd Example && xcodegen generate && xcodebuild test -project SwiftlyComposerExample.xcodeproj -scheme SwiftlyComposerExample -destination 'platform=iOS Simulator,name=iPhone 17'
```

Snapshot references live in `Tests/SwiftlyComposerTests/__Snapshots__`, one per iOS major
version and screen scale. After an intended visual change, record them again with
`TEST_RUNNER_SNAPSHOT_RECORD=1` and review the images before committing.
