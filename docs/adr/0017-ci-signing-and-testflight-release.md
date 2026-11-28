# 17. CI scope, signing and TestFlight release

- Status: Accepted
- Date: 2026-11-28

## Context

#21 asked for five decisions: the build configuration layout, secrets, CI scope, signing and release. ADR-0013 settled the first two and left the rest here. CI (#2) is the next piece of work and needs to know what it runs. No build has reached TestFlight yet.

Earlier ADRs already settle part of it:

- **ADR-0002.** The app is for the author and TestFlight testers, with no App Store release. Distribution goes through App Store Connect. iPhone and iPad apps are offered on Apple silicon Macs and Apple Vision Pro by default, and both have to be turned off. TestFlight builds expire 90 days after upload. The minimum OS equals the SDK, and the toolchain moves with each OS release.
- **ADR-0006.** A tool needs the ADR that introduces it, which names it, its license and how it is installed. Tools are standalone binaries (Homebrew locally), pinned in CI by version and SHA-256 when they can change whether CI passes, and CI prints every tool's version. Actions from GitHub's `actions` organization are pinned by major tag, others by commit SHA. CI builds with `-onlyUsePackageVersionsFromResolvedFile`. SDK and toolchain tools that ship with Xcode need no admission.
- **ADR-0009.** A new schema version is deployed to CloudKit's production environment in the CloudKit Console before the TestFlight build that carries it. Before the first TestFlight build with sync, the adapter is checked on two devices.
- **ADR-0012.** `just` is admitted. `just test` runs every test on the iOS Simulator and fails when no tests ran. There are no UI tests.
- **ADR-0013.** Every app target setting lives in `Config/BikeComponents.xcconfig`, including `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, `CODE_SIGN_STYLE = Automatic` and the committed `DEVELOPMENT_TEAM`. The target level of the project holds no settings, and CI may check that. Per-developer values go in the git-ignored `Config/Secrets.xcconfig`, which CI doesn't get. A missing value builds silently and fails at launch. A job that holds the secrets file never prints build settings. "A release ADR that has CI archive builds also decides how CI gets the secrets file."
- **ADR-0016.** Crash reports come only from Apple: crashes from TestFlight builds are read in the Xcode Organizer and App Store Connect. Build settings and `Info.plist` values are never logged.
- **ADR-0003, ADR-0008.** Core imports only Foundation, and files in `Presentation/` import only Foundation, Observation and `BikeComponentsCore`. No automated check exists yet, so `CLAUDE.md` asks for both to be checked by hand.

Forces at play:

- **The repository is public.** Workflows triggered by a pull request must never see signing credentials or the Strava values. A release has to come from reviewed code on `main`.
- **One author.** The author is the only one who pushes to the repository, and the only person who can approve a change.
- **Agents write much of the code.** Formatting that agents and people produce differently makes noisy diffs. Rules that only review checks, such as Core's imports, get missed.
- **The `xcode-27` GitHub runner image is generally available** (runner-images issue 15397, 2026-10-15). Its image 20261123 has Xcode 27.0, 27.1 (the default) and 27.2 (`/Applications/Xcode_27.2.app`, build 27B52, the same build as local), the iOS 27.2 SDK and an iPhone 18 Pro simulator on iOS 27.2.
- **Tools, checked 2026-11-28.** SwiftFormat (`nicklockwood/SwiftFormat`, MIT): latest release 0.64.7 on 2026-11-14, the version installed locally. SwiftLint (`realm/SwiftLint`, MIT): latest release 0.65.1 on 2026-08-21, installed locally. Both have commits from the past week. Apple's `swift-format` 6.4.4 ships in Xcode 27.2's toolchain.
- **Apple's upload and signing tools, as `xcodebuild -help` and `altool --help` describe them in Xcode 27.2:**
  - `xcodebuild -allowProvisioningUpdates` creates and updates certificates and profiles for automatically signed targets. It needs an account in Xcode or an App Store Connect API key, passed with `-authenticationKeyPath`, `-authenticationKeyID` and `-authenticationKeyIssuerID`.
  - The export options include `method` (`app-store-connect` among others), `destination` (`export` or `upload`), `manageAppVersionAndBuildNumber` ("Should Xcode manage the app's build number when uploading to App Store Connect? Defaults to YES."), `uploadSymbols` (defaults to YES) and `testFlightInternalTestingOnly`.
  - `xcrun altool --upload-package <ipa> --api-key <id> --api-issuer <issuer>` uploads with an API key, looking for `AuthKey_<id>.p8` in `$API_PRIVATE_KEYS_DIR` among other places.
- **Not checked, and only reported in Apple's developer forums:** that cloud-managed distribution signing with an API key needs a key with the Admin role (App Manager and Developer keys report a cloud signing permission error), and that `destination: upload` worked only with an Apple ID signed in to Xcode, not with an API key. No App Store Connect app record exists yet to check either.
- **Reference project.** investment-simulator-2026 runs SwiftFormat and SwiftLint `--strict` as CI gates ([ADR-0008](https://github.com/cebartling/investment-simulator-2026/blob/main/docs/adr/0008-swiftformat-and-swiftlint-as-ci-gates.md)), with custom SwiftLint rules that hold Core and Presentation to their imports. Its CI runs on the `xcode-27` image with Xcode selected explicitly, calls `just` recipes, pins both tools by version and SHA-256 and downloads them through the GitHub API ([ADR-0009](https://github.com/cebartling/investment-simulator-2026/blob/main/docs/adr/0009-github-actions-ci-on-pinned-xcode-runner.md)). A `v*` tag on `main` runs `release.yml`, which signs with a Developer ID certificate imported into a temporary keychain, notarizes and publishes a GitHub Release. The version comes from the tag and the build number from `GITHUB_RUN_NUMBER`, and the credentials live in a `release` environment that only tags can deploy to ([ADR-0018](https://github.com/cebartling/investment-simulator-2026/blob/main/docs/adr/0018-release-and-distribution.md)). Developer ID, notarization and GitHub Releases are macOS-only (ADR-0002).

## Decision

We will gate every pull request on format, lint, build and test in GitHub Actions. A `vMAJOR.MINOR.PATCH` tag on `main` will build, sign and upload a TestFlight build from the same workflow setup, with cloud-managed signing through an App Store Connect API key, on the terms below. #2 implements CI. A later change implements the release workflow, before the first TestFlight build.

### Format and lint

- **SwiftFormat formats and SwiftLint lints,** as in the reference project. Both are admitted as tools under ADR-0006: MIT-licensed, maintained, installed with Homebrew locally (`brew install swiftformat swiftlint`) and pinned in CI.
- **SwiftFormat owns layout.** `just format` rewrites the Swift files in `BikeComponents/`, `BikeComponentsKit/Sources/`, `BikeComponentsKit/Tests/` and `BikeComponentsKit/Package.swift`. Its defaults are kept, including rewriting Swift Testing names to raw identifiers (ADR-0012's style). A `.swiftformat` file is added only when a default has to change, with a comment saying why. SwiftFormat reads the Swift version from `.swift-version` (`6.4`, Xcode 27.2's), which moves with the toolchain (ADR-0002).
- **SwiftLint owns code-quality rules, run with `--strict`,** so a warning fails. Where the two tools disagree, SwiftFormat wins and `.swiftlint.yml` disables the SwiftLint rule with a comment (`trailing_comma` is the known case). SwiftLint gets the same paths explicitly, so it never scans `.build/`.
- **Import rules become checks.** `.swiftlint.yml` has custom rules, error severity, adapted from the reference project's allow-list regexes: files in `BikeComponentsKit/Sources/BikeComponentsCore/` import only Foundation (ADR-0003), and files in `BikeComponentsKit/Sources/BikeComponentsUI/Presentation/` import only Foundation, Observation and `BikeComponentsCore` (ADR-0008). A rule that only enforces an accepted ADR needs no new ADR, so later ones (such as SwiftData outside `BikeComponentsPersistence`, ADR-0007) are added as they become worth it.
- **`just lint` checks without changing files:** `swiftformat --lint`, `swiftlint lint --strict`, and ADR-0013's check that the app target has no build settings (every configuration of `xcrun xcodeproj setting list --project BikeComponents.xcodeproj --target BikeComponents` reports `(no build settings)`). Contributors and agents run `just format` before committing. CI never fixes anything.

### CI on pull requests

- **`.github/workflows/ci.yml`** runs on pull requests and pushes to `main`, with `permissions: contents: read`, a `concurrency` group per workflow and ref that cancels superseded runs, and a timeout.
- **It runs on the `xcode-27` image and selects `/Applications/Xcode_27.2.app`** with `xcode-select`, because the image's default is 27.1. When ADR-0002 moves the toolchain, the same change moves the path, and the move waits until the image carries the new Xcode (CI must pass to merge).
- **One setup action holds the toolchain and the pins.** A composite action in this repository, `.github/actions/setup/action.yml`, selects Xcode, installs the tools and prints their versions, and both `ci.yml` and `release.yml` use it. So the Xcode path, the tool versions and their SHA-256 live in one file, and a pin moved for CI can't leave the next release (which runs only on a tag) on the old one. Only the `runs-on` label stays in each workflow, because an action can't set it. An action defined in this repository isn't a third-party action under ADR-0006.
- **The setup action installs** `just` from Homebrew (unpinned, as ADR-0006 allows) and SwiftFormat and SwiftLint at the versions installed locally (0.64.7 and 0.65.1 today), downloaded through the GitHub API (`gh release download`) and checked against their SHA-256 before they run, as the reference project does. GitHub's CLI, `gh` (MIT), is preinstalled on the image (2.105.0 today) and used unpinned, because it only downloads. It prints the versions of Xcode, Swift, `gh`, `just`, SwiftFormat and SwiftLint.
- **It calls `just` recipes only, in order: `just lint`, `just build`, `just test`.** CI has no build definition of its own, so local and CI runs match. `just build` covers the app target and composition root, which no test builds. The recipes pass `-onlyUsePackageVersionsFromResolvedFile` (ADR-0006) from the first package on, or earlier if `xcodebuild` accepts it without a resolved file (#2 checks).
- **CI never signs and never has secrets.** It builds for the simulator without `Config/Secrets.xcconfig` (ADR-0013). If a capability later makes a simulator build want a signing account, CI passes `CODE_SIGNING_ALLOWED=NO` to the recipes; #2 or the capability's change decides.
- **Not in CI:** UI tests (ADR-0012 has none), code coverage, build artifacts, caching (added only where it measurably helps, as #2 says) and a scheduled run.
- **The CI job is a required status check on `main`,** once it is green there (#2).

### Signing

- **Automatic signing everywhere,** as ADR-0013 left it: `CODE_SIGN_STYLE = Automatic` and the committed `DEVELOPMENT_TEAM` stay in `Config/BikeComponents.xcconfig`. Local builds sign with the author's account in Xcode.
- **Release builds use cloud-managed signing.** The release job passes `-allowProvisioningUpdates` with an App Store Connect team API key (`-authenticationKeyPath`, `-authenticationKeyID`, `-authenticationKeyIssuerID`) to the archive and the export. Apple holds the distribution certificate and Xcode creates the profile, so no distribution certificate, `.p12`, password or provisioning profile is stored or renewed by hand. The archive is signed for development first and the export re-signs it, so a fresh runner may get a new Apple Development certificate on every run (reported, not checked).
- **The key has the Admin role,** because forum reports say cloud-managed distribution signing refuses App Manager and Developer keys. It is a team-wide credential, not a project one: through the App Store Connect API it reaches every app on team `RDD45JXSRK`, its users, certificates and profiles, including investment-simulator-2026's signing. So it lives only in the `release` environment (below), is written to the runner's temporary directory for the job and deleted at the end even on failure, and is revoked in App Store Connect if it ever leaks.
- **If cloud-managed signing with the key fails** on the first release, or the developer portal's Certificates list shows a new Apple Development certificate for each of the first two releases, stop and revisit this ADR. The fallback is the option below of a stored distribution certificate and profile.

### Release

- **TestFlight only,** as ADR-0002 decided. Builds are uploaded to App Store Connect, and the author adds them to tester groups and writes "What to Test" there by hand. The first build of a version for external testers goes through Beta App Review, and every tag is a new version, so every external build waits for review. Internal testers (team members in App Store Connect) get builds without it.
- **A pushed tag starts a release.** `.github/workflows/release.yml` runs on `v*` tags and fails, uploading nothing, unless the tag is `vMAJOR.MINOR.PATCH` and its commit is on `main`. A tag push runs the `release.yml` of the tagged commit, so this check catches mistakes, not a changed workflow: the environment's required reviewer (below) is the boundary. Then it checks that every secret it needs is set (a missing one would otherwise build silently with an empty value: ADR-0013), runs the same setup action as `ci.yml`, runs `just lint` and `just test`, writes `Config/Secrets.xcconfig` from the environment's secrets, archives, exports and uploads, and in a final step that always runs deletes the secrets file, the API key and the build products. It never prints build settings and has `permissions: contents: read`. A `concurrency` group lets one release run at a time without cancelling one in progress, so an upload is never cut off.
- **Versions come from the tag.** Tag `v1.2.3` gives `MARKETING_VERSION=1.2.3` and `CURRENT_PROJECT_VERSION=$GITHUB_RUN_NUMBER`, passed on the `xcodebuild archive` command line, where they beat the `.xcconfig`. The values in `Config/BikeComponents.xcconfig` are placeholders for development builds and aren't bumped. The run number only grows, so build numbers stay unique. A rerun keeps its run number, so a rerun after a successful upload is rejected as a duplicate: tag a new version instead. Renaming `release.yml` restarts the numbering, so it keeps its name.
- **The release steps are `just` recipes,** so the archive can be rehearsed locally with the author's Xcode account:
  - `just archive VERSION BUILD` archives the `BikeComponents` scheme for `generic/platform=iOS` with `-allowProvisioningUpdates`, adding the API key flags when the key's environment variables are set.
  - `just export-ipa` exports the archive with a committed `Config/ExportOptions.plist`: `method` `app-store-connect`, `destination` `export`, `signingStyle` `automatic`, `manageAppVersionAndBuildNumber` `false` (it applies only when Xcode uploads, which this export doesn't, but it stays off so a later switch to `destination: upload` can't renumber the run-number build) and `uploadSymbols` `true`, because ADR-0016's crash reports symbolicate in the Organizer only from the symbols uploaded with the build, and the job deletes the archive and its dSYMs.
  - `just upload` uploads the `.ipa` with `xcrun altool --upload-package` and the API key. Exporting and uploading are separate steps because both are documented to work with an API key, while uploading from the export is reported to need an Apple ID.
- **The `release` GitHub environment holds every release secret,** with a deployment rule that only `v*` tags can deploy to it, so no pull request or branch workflow can read them, and the author as its required reviewer, so every release waits in GitHub for the author's approval before the job gets a secret. A tag pushed by mistake, or on a commit that isn't on `main`, stops there. Agents never approve deployments. The secrets are `ASC_API_KEY_P8_BASE64`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, and the Strava values #3 names for `Config/Secrets.xcconfig`.
- **Export compliance is declared in the build.** The app's only encryption is HTTPS through Apple's frameworks, which is exempt, so the release change adds `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO` to `Config/BikeComponents.xcconfig` and App Store Connect stops asking at every upload.
- **No GitHub Release.** An iOS build can't be installed from a download, and the `.ipa` carries `Info.plist` values that aren't for the public (ADR-0013). The tag is the record of what shipped.
- **Testers need a build every 90 days.** Nothing automates it: the author tags a release before the last one expires. App Store Connect shows each build's expiry.
- **Manual steps the workflow can't do** go in `docs/releasing.md`, written with the release workflow: one-time setup (the App Store Connect app record, turning off Mac and Apple Vision Pro availability, the API key, the `release` environment with its deployment rule, required reviewer and secrets, tester groups, Beta App Review's test information with a way to sign in to Strava), and before each release deploying a new schema version to CloudKit production (ADR-0009).

### Options considered

Format and lint:

- **SwiftFormat and SwiftLint (chosen).** Formatting is automatic, and SwiftLint's custom rules turn two hand checks into errors. Two tools to install and pin, with overlapping rules to settle.
- **Apple's `swift-format` only.** It ships with Xcode, so no admission or CI pin, and it both formats and lints. Rejected: it has no custom rules, so the import checks stay manual, and the reference project's configuration couldn't be reused.
- **No format or lint gate yet.** No cost now. Rejected: agents and people already write the code together, and reformatting later touches every file.

Where CI runs:

- **GitHub Actions on the `xcode-27` image with Xcode 27.2 selected (chosen).** The same toolchain as local, in the repository's own host.
- **The setup steps copied into each workflow,** as the reference project does. Rejected: a pin moved in `ci.yml` alone passes CI and leaves the release on the old one, found only at the next tag. A local setup action (chosen) keeps one copy.
- **The image's default Xcode.** Rejected: it is 27.1, below ADR-0002's minimum SDK.
- **Xcode Cloud.** No secrets in GitHub, and 25 compute hours a month come with the Developer Program. Rejected: its workflows are configured in App Store Connect, not reviewed in git, and CI would be split between two systems.
- **A self-hosted runner.** Full control of Xcode versions. Rejected: a machine to maintain and secure, running pull request code from a public repository.

How release builds reach App Store Connect:

- **A tag-driven GitHub Actions workflow (chosen).** Every build comes from reviewed code on `main`, in the same environment as CI, and the steps are `just` recipes.
- **By hand from Xcode's Organizer.** No credentials in GitHub. Rejected: a build can come from any local state, and the steps live in a checklist instead of code.
- **fastlane.** Rejected: a Ruby toolchain and a tool to admit under ADR-0006, for what `xcodebuild` and `altool` do in a few commands.
- **Uploading from the export (`destination: upload`).** One command fewer. Rejected for now: forum reports say it needs an Apple ID signed in to Xcode, not an API key.

How the release job signs:

- **Cloud-managed signing through an Admin API key (chosen).** Nothing to store or renew but the key.
- **A stored distribution certificate and profile.** A `.p12`, its password and an App Store profile in secrets, imported into a temporary keychain as the reference project does, with an App Manager key only for the upload. Less power in the key, but the certificate and profile expire and have to be renewed and re-uploaded. The fallback if cloud-managed signing fails.

Versions and build numbers:

- **From the tag and the release run number (chosen).** No commit per release, and the tag and build can't disagree.
- **Committed in `Config/BikeComponents.xcconfig` and bumped in a release pull request.** The repository shows the current version. Rejected: a commit per build, and the tag and file can disagree.
- **The version committed, the build number from the commit count on `main`.** Works for any release path. Rejected: the version still needs a commit, and two builds of one commit would share a number.

### Where this diverges from the reference project

- **Distribution.** The reference project publishes notarized zips as GitHub Releases. This app goes to TestFlight through App Store Connect and publishes no GitHub Release.
- **Signing.** The reference project imports a Developer ID certificate into a temporary keychain. Here Apple holds the distribution certificate, and the release environment holds only an API key.
- **Upload.** The reference project uses its API key (Developer role) for notarization. Here it signs and uploads, and needs the Admin role.
- **Xcode.** The reference project builds with SwiftPM and selects Xcode 27.1. This project builds with `xcodebuild` on Xcode 27.2.
- **Lint paths and rules.** The same tools and the same allow-list approach, over this project's app folder and package, with `.swift-version` at 6.4 instead of 6.2, and the target settings check added.
- **Setup steps.** The reference project copies its tool installation into both workflows and bumps the pins in both. Here both workflows use one local setup action.

## Consequences

- **Easier:** every pull request is formatted, linted, built and tested on the same toolchain as local development; Core's and `Presentation/`'s imports are checked by a machine; a release is `git tag v1.2.3 && git push origin v1.2.3` and an approval in GitHub; no distribution certificate or profile has to be renewed.
- **Harder:** two more tools to install, keep current and pin; a team-wide Admin API key stored in GitHub; a toolchain move waits for the runner image; the first release depends on behaviour reported only in forums (the Admin role, uploading through `altool`); testers lose the app if no release is tagged for 90 days; every build for external testers waits for Beta App Review, and the wait counts against those 90 days.
- **CI (#2)** writes `ci.yml`, the setup action, `.swiftlint.yml`, `.swift-version` and the `just format` and `just lint` recipes, formats the existing code in its own commit, checks `-onlyUsePackageVersionsFromResolvedFile` without a resolved file, and makes the job a required check. `CLAUDE.md` and `README.md` then document `just format` and `just lint`.
- **The release change** (before the first TestFlight build) writes `release.yml`, `Config/ExportOptions.plist`, the `just archive`, `just export-ipa` and `just upload` recipes, the export compliance setting and `docs/releasing.md`. The user creates the App Store Connect app record, the API key and the `release` environment, which an agent can't. It checks on the first release that cloud-managed signing works with the key and that `altool` uploads with it, and after the second that releases don't pile up Apple Development certificates.
- **Before the first TestFlight build:** the app needs an icon, which App Store Connect requires for an upload (#19 decides the design). #3 decides whether the Strava client secret ships in the app (ADR-0002, ADR-0013), and its values become `release` environment secrets. ADR-0009's two-device checks run. Beta App Review needs a way to sign in to Strava (a test account or sign-in notes), because the app's data comes only from Strava. App Store Connect may report further upload requirements, such as a privacy manifest declaring required-reason APIs; those are fixed as they are reported.
- **ADR-0013** is unchanged: the team ID stays committed, CI on pull requests never has the secrets file, and the release job is the one job that writes it.
- **ADR-0002's toolchain move** now also changes the Xcode path in the setup action, `.swift-version` and, for a new image, the `runs-on` label in both workflows, and moves the tool pins if the tools need an update to build with it.
- **Agents.** `CLAUDE.md` records the CI gates and the release path. Agents run `just format` and `just lint` before committing once #2 adds them, never push tags, never approve deployments, and never handle the API key.
