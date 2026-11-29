# 21. Debug app icon with blueprint

- Status: Accepted
- Date: 2026-11-29

## Context

Debug builds from Xcode and TestFlight builds share one bundle identifier (ADR-0013), so on a device they replace each other, and both show the chainring icon (ADR-0019, ADR-0020, #43). Nothing on the home screen says which one is installed. #45 asks for a distinct icon on Debug builds.

- **[`blueprint`](https://github.com/MustafaNatur/blueprint)** is a command-line tool that redraws an app icon as a blueprint: blue paper, a grid, and the icon's layers traced as outlines, with an optional text badge. It reads and writes Icon Composer `.icon` documents.
- **ADR-0006** admits a tool only through an accepted ADR, which names it, its license and how it's installed. A tool needs an OSI-approved license and must be maintained.
- **ADR-0013** keeps every app target setting in `Config/BikeComponents.xcconfig`. It adds a per-configuration file, such as `Config/BikeComponents-Debug.xcconfig` including the shared one, only when a setting first has to differ between Debug and Release. The icon name is the first.
- **Dependency check (2026-11-29, version 1.5.0):**
  - **License:** MIT (`LICENSE`, and the Homebrew formula's `license "MIT"`). GitHub's license detection reports none for the repository, but the file is the standard MIT text. Its dependencies are `swift-argument-parser` (Apple, Apache-2.0) and `icon-kit` (MIT).
  - **Source and install:** the author's tap, `brew install mustafanatur/tap/blueprint`, builds it from source with `swift build`, from the tagged release's tarball, with a SHA-256 in the formula.
  - **Maintained:** release 1.5.0 on 2026-10-29, last push 2026-11-04. It builds with Xcode 27.2 (installed on 2026-11-29).
  - **Data:** no network code. A search of the sources for `URLSession`, URL strings and analytics found only the SVG namespace URL.
  - **Runs locally:** it reads the `.icon`, writes the new one, and by default opens it in Icon Composer (`--no-open` turns that off).
- **Checked with Xcode 27.2,** in a scratch clone of the #43 branch:
  - **Output:** `blueprint BikeComponents/AppIcon.icon --output …/AppIconDebug.icon --badge DEBUG --no-open` wrote an `.icon` with `"squares": "shared"`. Its layers are a traced `chainring.svg`, `Badge.svg`, `Grid.svg` and `Background.svg`. Icon Composer's `ictool` rendered it in the default, dark, tinted and clear looks, and the badge reads in each.
  - **Reruns:** a second run over the same output was byte-identical, and it removed a stray file placed in the output folder, so the tool replaces the folder.
  - **Two configurations:** with `Config/BikeComponents-Debug.xcconfig` (`#include "BikeComponents.xcconfig"`, then `ASSETCATALOG_COMPILER_APPICON_NAME = AppIconDebug`) set as the Debug base configuration, both builds succeeded:
    - The Debug app's `Info.plist` names `AppIconDebug` for iPhone and iPad, and its `Assets.car` holds `AppIconDebug` and `AccentColor`, not `AppIcon`.
    - The Release app names `AppIcon` and holds no `AppIconDebug`.
    - Both `.icon` documents sit in the buildable folder, and each build compiles only the icon it names.
  - **`xcodeproj` paths:** `xcrun xcodeproj group add-file` takes a path relative to the group. Given `Config/BikeComponents-Debug.xcconfig` for the `Config` group, it stored `Config/Config/…`. Debug then resolved no xcconfig at all (`SUPPORTED_PLATFORMS = macosx`), and the tool rewrote the product reference from `BikeComponents.app` to `.app`. With `BikeComponents-Debug.xcconfig`, the project diff was the two expected lines.

## Decision

We will give Debug builds a blueprint copy of the app icon with a DEBUG badge, drawn by `blueprint` and committed. Release builds keep the real icon.

- **`blueprint` is admitted as a tool,** under ADR-0006. It's installed with Homebrew, `brew install mustafanatur/tap/blueprint`, and isn't pinned, because it runs only by hand and its output is reviewed in the diff. It never runs in the build or in CI.
- **`BikeComponents/AppIconDebug.icon` is generated and committed.** `just debug-icon` writes it, running `blueprint BikeComponents/AppIcon.icon --output BikeComponents/AppIconDebug.icon --badge DEBUG --no-open`. Every change to `AppIcon.icon` runs `just debug-icon` and commits both documents together. Nobody edits `AppIconDebug.icon` by hand or in Icon Composer: rerunning the recipe replaces it.
- **`Config/BikeComponents-Debug.xcconfig` is the Debug configuration's base file.** It includes `BikeComponents.xcconfig` and sets only `ASSETCATALOG_COMPILER_APPICON_NAME = AppIconDebug`, and the shared file keeps `AppIcon` for Release. It's in the project's `Config` group, added with `xcrun xcodeproj group add-file BikeComponents-Debug.xcconfig --group Config` (the path is relative to the group), then `xcrun xcodeproj config set BikeComponents-Debug.xcconfig --group Config --target BikeComponents --config Debug` and `xcprojformatter`. Other settings stay in the shared file. A setting that differs between configurations goes in this file, or in a Release file made the same way.
- **The accent color doesn't change.** Debug builds keep ADR-0020's orange accent. Only the icon differs.
- **Upgrades are by hand.** Upgrading `blueprint` with Homebrew is followed by `just debug-icon`. A changed output is reviewed like any other change to the icon.

### Options considered

- **`blueprint`, committed output (chosen).** A tool that already reads Icon Composer documents, a debug icon that's reviewed in diffs, and a build that doesn't depend on the tool.
- **`blueprint` in a build phase.** The debug icon could never go stale, but every build would need the tool installed, CI included, and a run-script phase, which ADR-0013 warns can expose build settings.
- **A debug icon drawn by hand in Icon Composer.** No tool, but it drifts from the real icon unless someone remembers to redraw it.
- **A badge drawn at runtime, or an alternate icon.** The home screen icon comes from the bundle, so runtime drawing can't change it, and alternate icons need a user action and are meant for user choice.
- **No debug icon.** Debug and TestFlight builds stay indistinguishable on a device.
- **A conditional setting in the shared file** (`ASSETCATALOG_COMPILER_APPICON_NAME[config=Debug] = AppIconDebug`). One file, but ADR-0013 chose per-configuration files for settings that differ, so the difference shows in which file sets it.

## Consequences

- **Easier:** a glance at the home screen or app switcher shows whether a Debug build is installed.
- **Harder:**
  - Changing the icon now takes a second step, `just debug-icon`.
  - The debug icon's SVGs are about 470 KB in the repository.
  - `README.md` lists one more tool to install.
  - A `blueprint` upgrade can change the output.
- **ADR-0013:** its per-configuration file now exists. Its other rules stand: the target holds no build settings, and secrets come in through the shared file's last line, `#include? "Secrets.xcconfig"`, which the Debug file includes.
- **ADR-0017:** release builds archive with the Release configuration, so TestFlight builds carry `AppIcon` only. Not checked on an archive yet; the first release checks it.
- **Agents:** `CLAUDE.md` states these rules.
