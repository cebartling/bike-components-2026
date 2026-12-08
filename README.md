# bike-components-2026

A bike components inventory app built in Swift and SwiftUI.

## Status

Early setup. The project skeleton builds, launches and tests, with no features yet. Its architecture is decided and recorded as [Architecture Decision Records](docs/adr/README.md), and the first features come next.

## Requirements

| Requirement | Value |
| --- | --- |
| Xcode | 27.2, the version that ships the latest iOS SDK ([ADR-0002](docs/adr/0002-target-platforms-and-minimum-os-versions.md)) |
| Swift | 6.4, as shipped with Xcode 27.2, in Swift 6 language mode ([ADR-0005](docs/adr/0005-concurrency-model.md)) |
| Target platforms | iPhone and iPad ([ADR-0002](docs/adr/0002-target-platforms-and-minimum-os-versions.md)) |
| Minimum OS versions | iOS 27.2, iPadOS 27.2: latest release only, including point releases ([ADR-0002](docs/adr/0002-target-platforms-and-minimum-os-versions.md)) |
| Apple Developer Program | A development team, for the iCloud (CloudKit) capability and TestFlight ([ADR-0009](docs/adr/0009-sync-and-backup-with-cloudkit.md)) |
| SwiftFormat, SwiftLint | Installed with Homebrew (`brew install swiftformat swiftlint`), for `just format` and `just lint`, at the versions CI pins (0.64.7 and 0.65.1) ([ADR-0017](docs/adr/0017-ci-signing-and-testflight-release.md)) |
| blueprint | Installed with Homebrew (`brew install mustafanatur/tap/blueprint`), for `just debug-icon`, only when the app icon changes ([ADR-0021](docs/adr/0021-debug-app-icon-with-blueprint.md)) |
| Distribution | TestFlight only: a `vMAJOR.MINOR.PATCH` tag on `main` builds, signs and uploads a build, once the release workflow exists ([ADR-0017](docs/adr/0017-ci-signing-and-testflight-release.md)) |
| Audience | The author alone: the project is a spike, with no App Store release or external testers planned; accessibility work is deferred ([ADR-0027](docs/adr/0027-author-only-spike.md), which supersedes [ADR-0022](docs/adr/0022-public-app-store-audience.md)) |
| Token broker | A Cloudflare Worker in the private repository `cebartling/oauth-token-broker`, shared by the author's apps, holds the Strava client secret; the app knows only its host ([ADR-0023](docs/adr/0023-oauth-token-broker-on-cloudflare-workers.md)) |

## Build, run and test

The app is a thin Xcode project, `BikeComponents.xcodeproj`, with its modules in the local Swift package `BikeComponentsKit/` ([ADR-0004](docs/adr/0004-project-structure-and-module-boundaries.md)). Commands run through [`just`](https://github.com/casey/just), installed with Homebrew (`brew install just`):

- `just build` builds the app for the iPhone 18 Pro simulator (iOS 27.2).
- `just test` runs every test in `BikeComponentsKit` on that simulator, with Swift Testing ([ADR-0012](docs/adr/0012-testing-strategy.md)).
- `just test-only '<identifier>'` runs one test, suite or target, for example ``just test-only 'BikeComponentsCoreTests/`Source errors`'``. It fails when the identifier matches nothing.
- `just format` rewrites the Swift files with SwiftFormat. Run it before committing.
- `just lint` checks formatting and SwiftLint's rules (including Core's and `Presentation/`'s imports, and string literals where a localized key belongs) without changing files, and fails if the app target has build settings of its own ([ADR-0017](docs/adr/0017-ci-signing-and-testflight-release.md)).
- `just debug-icon` redraws `BikeComponents/AppIconDebug.icon`, the blueprint icon Debug builds use, from `BikeComponents/AppIcon.icon`. Run it after any change to the app icon, and commit both ([ADR-0021](docs/adr/0021-debug-app-icon-with-blueprint.md)).

CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs `just lint`, `just build` and `just test` on every pull request and push to `main`, with Xcode 27.2 on GitHub's `xcode-27` image, so a local run of the three is the same check ([ADR-0017](docs/adr/0017-ci-signing-and-testflight-release.md)).

To run the app, open `BikeComponents.xcodeproj` in Xcode, or install the built app with `xcrun simctl`. The app target's build settings live in `Config/BikeComponents.xcconfig` ([ADR-0013](docs/adr/0013-build-configuration-and-secrets.md)), and project changes are made with Apple's `xcodeproj` tool ([ADR-0015](docs/adr/0015-project-file-changes-with-xcodeproj.md)). No Strava credential is an app setting: the app's one broker setting is its host, `TOKEN_BROKER_HOST` ([ADR-0023](docs/adr/0023-oauth-token-broker-on-cloudflare-workers.md)). Per-developer overrides, such as your own broker's host, go in a local, git-ignored `Config/Secrets.xcconfig`. The app's launch fails while `TOKEN_BROKER_HOST` is empty (`StravaConfiguration.brokerHost is empty`) or isn't a bare host name such as `broker.example.com` (`StravaConfiguration.brokerHost isn't a host name`). The committed host is the deployed broker, `oauth-token-broker.cebartling.workers.dev` ([ADR-0025](docs/adr/0025-strava-connection-and-sync.md)).

## Documentation

- [`docs/`](docs/) holds longer-form project documentation.
- [`docs/adr/`](docs/adr/README.md) holds the Architecture Decision Records and their index.
- [`docs/privacy-policy.md`](docs/privacy-policy.md) is the app's privacy policy, which the app links ([ADR-0033](docs/adr/0033-privacy-policy-support-contact-and-strava-account-link.md)). Its support contact is this repository's issues.

## License

[MIT](LICENSE)
