# 19. Design system and accessibility baseline

- Status: Accepted
- Date: 2026-11-28

## Context

The first screens, starting with the root screen and its bikes (#4), come next. Without a shared styling approach, each screen picks its own spacing, colors and button styles, and accessibility is handled unevenly or retrofitted. #19 asks for the styling approach, any design tokens, an accessibility baseline and how it is checked, dark mode and the app icon, before those screens are written. Designs for specific screens are out of scope.

Earlier ADRs already settle part of it:

- **ADR-0002.** Only the latest iOS release is supported, so Liquid Glass and every SwiftUI API in the SDK can be used without fallbacks. The audience is the author and TestFlight testers.
- **ADR-0004.** Views, and UIKit wrappers where SwiftUI has no equivalent, live in `BikeComponentsUI`. App resources (the asset catalog, `Info.plist`) live in `BikeComponents/`.
- **ADR-0008.** Files in `Presentation/` import Foundation, Observation and `BikeComponentsCore` only. Models expose values, not formatted text, and views format with `FormatStyle`.
- **ADR-0011.** Views word errors, with one wording function per Core error enum in `BikeComponentsUI`, outside `Presentation/`. A failed load replaces the content with the error and a retry. A failed action shows an alert.
- **ADR-0012.** No UI tests and no snapshot tests. It left previews to this ADR, and said to revisit UI tests when an accessibility requirement needs a check that model tests can't give.
- **ADR-0013.** App target build settings live in `Config/BikeComponents.xcconfig`.
- **ADR-0014.** With nothing selected, a regular width shows a placeholder detail. It left that placeholder's design to this ADR.
- **ADR-0017.** App Store Connect requires an icon for an upload, so the app needs one before its first TestFlight build.

Forces at play:

- **One author, no designer.** There are no screen designs or brand colors to encode, and nobody to maintain a custom component library.
- **Testers' settings vary.** TestFlight puts the app on devices with larger text, dark mode, Increase Contrast, Reduce Motion or VoiceOver turned on.
- **From Apple's documentation and the Human Interface Guidelines (not checked on a device):**
  - Built with the iOS 26 SDK or later, system bars, toolbars, sheets, menus and standard controls take Liquid Glass with no code. The `UIDesignRequiresCompatibility` `Info.plist` key opts an app out, and Apple described it as temporary. Whether iOS 27.2 still honors it wasn't checked.
  - The guidelines reserve glass for the layer of controls and navigation that floats above content, not for the content itself.
  - System colors, hierarchical styles, materials and glass adapt to dark mode, Increase Contrast and Reduce Transparency. Text styles scale with Dynamic Type through seven standard sizes and five accessibility sizes.
  - The minimum hit target is 44×44 points.
  - VoiceOver doesn't run in the iOS Simulator. Accessibility Inspector inspects and audits apps on the simulator, and has a color contrast calculator.
  - `performAccessibilityAudit()` is an XCUITest API, called on an `XCUIApplication`.
- **WCAG 2.2 AA** asks for a contrast ratio of 4.5:1 for text, and 3:1 for large text and for icons and control boundaries.
- **Checked with Xcode 27.2 on the iOS 27.2 simulator:**
  - In a scratch package outside the repository with ADR-0005's settings and `.defaultIsolation(MainActor.self)`, these all build in Swift 6 mode with no warnings: `glassEffect(_:in:)`, `GlassEffectContainer`, `.buttonStyle(.glass)` and `.buttonStyle(.glassProminent)`; the environment values `accessibilityReduceMotion`, `accessibilityReduceTransparency`, `accessibilityDifferentiateWithoutColor`, `colorSchemeContrast`, `legibilityWeight` and `dynamicTypeSize`; `AnyLayout` switching between `HStackLayout` and `VStackLayout` on `isAccessibilitySize`; and `@ScaledMetric`.
  - In a scratch clone of the repository, an Icon Composer document (`AppIcon.icon`: `icon.json` and one SVG layer, `supported-platforms` set to `"squares": "shared"`) placed in the `BikeComponents/` buildable folder, plus `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` in the `.xcconfig`, built with no project change. `assetutil` listed light, dark and tintable appearances of `AppIcon` in `Assets.car`, and the built `Info.plist` had `CFBundleIcons` and `CFBundleIcons~ipad` with `CFBundleIconName` `AppIcon`. Whether the clear look needs anything more wasn't checked.
  - The `AccentColor` color set from Xcode's template is empty, and no build setting names it, so the built `Info.plist` has no `NSAccentColorName` and the app uses the system tint. With `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor` and a color in the set, the built `Info.plist` had `NSAccentColorName` `AccentColor`. Whether that tint reaches views in `BikeComponentsUI` wasn't checked.
  - `xcrun simctl ui <device>` sets `appearance` (light or dark), `increase_contrast` and `content_size`, including `accessibility-extra-extra-extra-large`. Reduce Motion and Reduce Transparency can be set from a script: after `xcrun simctl spawn <device> defaults write com.apple.Accessibility ReduceMotionEnabled -bool true` and `EnhancedBackgroundContrastEnabled -bool true`, a test run on the simulator read `UIAccessibility.isReduceMotionEnabled` and `isReduceTransparencyEnabled` as `true`. It read `false` before the writes, and again after writing `false`. Only a process launched after the write was checked, not one already running, and SwiftUI's environment values weren't checked.
- **Reference project.** investment-simulator-2026 makes its icon from an Icon Composer `.icon`, compiled by `actool` in its `just bundle` recipe ([ADR-0017](https://github.com/cebartling/investment-simulator-2026/blob/main/docs/adr/0017-app-icon-from-icon-composer-source.md)). It has no styling ADR, little accessibility work, and no previews, because it builds with SwiftPM only (its ADR-0006).

## Decision

We will use SwiftUI's system components and styles, with Liquid Glass as the system applies it, and no design tokens. Every screen meets the accessibility baseline below, checked by hand in each pull request that adds or changes a screen.

### Styling

- **System components first,** such as `NavigationSplitView`, `List`, `Form`, `Section`, `LabeledContent`, toolbars, `Menu`, `Gauge`, `ProgressView`, `ContentUnavailableView`, sheets, confirmation dialogs and the standard form controls (`Toggle`, `Picker`, `TextField`, `DatePicker`, `Stepper`). Buttons use any built-in style: the default, `.bordered`, `.borderedProminent`, `.borderless`, `.plain`, `.glass` and `.glassProminent`. Toolbar items take the toolbar's own styling.
- **Liquid Glass as the system applies it.** Bars, toolbars, sheets, menus and search fields get it without code. Never set `UIDesignRequiresCompatibility`, and don't cover the glass: no custom bar backgrounds and no opaque views behind bars. A custom `glassEffect` goes only on a control that floats above content and has no system equivalent, never on content such as rows, cards or text. Glass elements near each other share a `GlassEffectContainer`.
- **No design tokens.** No named spacing, corner radius, color or font constants, and no theme type. No custom `ButtonStyle`, `LabelStyle` or styling `ViewModifier` up front, with two exceptions, both in `BikeComponentsUI` outside `Presentation/`:
  - A look that no system style gives, with the reason in its doc comment.
  - Styling that appears on a third screen, which moves into one shared view or modifier then, not before. It's built from system styles and values, with no named constants.
- **Typography: text styles only,** `.largeTitle` to `.caption2`, with modifiers such as `.bold()`, `.fontWeight(_:)` and `.monospacedDigit()`. No `.system(size:)`, no `Font.custom` and no custom fonts.
- **Color: semantic only.** Hierarchical foreground styles (`.primary`, `.secondary`, `.tertiary`), `.tint`, the system backgrounds of `List` and `Form`, and system colors (`.red`, `.orange`, `.green`, …) for meaning. No color literals (`Color(red:green:blue:)`, hex values, `UIColor(red:…)`) and no `.opacity(_:)` to dim text. A custom color is an asset catalog color with light, dark and high-contrast variants. The accent color (below) is the only one planned. It works from the app's catalog because it is the global tint. Views in `BikeComponentsUI` can't reach the app's generated asset symbols, so where a second custom color lives (a catalog in `BikeComponentsUI`'s resources, or the app's) is decided with the first one, as for custom symbols.
- **Spacing and size: the defaults.** `.padding()` without a value, stacks' default spacing, and the insets of `List` and `Form`. A number is written only where a default doesn't fit. A size that sits next to text is a `@ScaledMetric`, relative to that text's style. Text never sits in a fixed-height frame.
- **Icons: SF Symbols.** A custom image only where no symbol fits, made as a custom symbol so it scales and takes weights like text. Where it lives is decided with the first one.
- **A domain status is mapped to its look in one place.** When a screen shows a status, such as a component's wear (fine, due, overdue), the model exposes the value (ADR-0008), and one view-side mapping per enum in `BikeComponentsUI`, outside `Presentation/`, gives its system color, SF Symbol and words, as ADR-0011's wording functions do for errors. Models never expose a `Color`, a font or a symbol name.
- **Empty, failed and unselected states use `ContentUnavailableView`:** an empty list, ADR-0011's failed load (with the retry as its action), and ADR-0014's placeholder detail (a symbol and a sentence, such as "Select a bike"). The failed launch already does.
- **Dark mode follows the system.** No `preferredColorScheme(_:)`, no `UIUserInterfaceStyle` key and no appearance setting in the app.

### App icon and accent color

- **The icon is an Icon Composer document, `BikeComponents/AppIcon.icon`:** `icon.json` and SVG layers, committed like other source and edited in Icon Composer. It sits in the buildable folder, and `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` in the `.xcconfig` names it. Xcode compiles its light, dark and tinted looks from that one source. Its `supported-platforms` is `"squares": "shared"`, for iPhone and iPad. There is no bitmap `AppIcon` set. The author makes the artwork, before the first TestFlight build (ADR-0017).
- **The accent is the system tint until the icon exists.** Then the template's `AccentColor` color set in `BikeComponents/Assets.xcassets` gets a color taken from the icon, with variants for light, dark and high contrast in both, and `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor` names it. It meets the contrast rule below as text and as a filled button's background, in every variant. Views use it only as the tint, never as `Color("AccentColor")`. Choosing the values needs no ADR.

### Accessibility baseline

Every screen meets these from its first version:

- **Dynamic Type at every size, up to the largest accessibility size.** Text styles and `@ScaledMetric` only. No `.dynamicTypeSize(_:)` limits. Essential text, such as names and numbers, wraps instead of truncating: no `lineLimit` on it. Text laid out side by side switches to a vertical layout at accessibility sizes (`dynamicTypeSize.isAccessibilitySize` with `AnyLayout`, or `ViewThatFits`), and a screen scrolls when its content doesn't fit.
- **VoiceOver and other assistive input.**
  - Every control has a label that says what it does. An icon-only button is still built with a title, so the title stays its label: `Button(_:systemImage:)`, which a toolbar shows as the icon alone, plus `.labelStyle(.iconOnly)` anywhere else. It is never a `Button` whose label is an `Image(systemName:)` alone.
  - Every action is a `Button` or another system control, never `.onTapGesture`, so VoiceOver, Voice Control, Full Keyboard Access and the pointer can reach it.
  - Decorative images are hidden (`Image(decorative:)` or `.accessibilityHidden(true)`). The parts of a custom row that belong together, such as a name, a value and a status, are combined into one element (`.accessibilityElement(children: .combine)`).
  - A custom indicator, such as a wear bar, is a `Gauge` or a `ProgressView`, or has an `accessibilityValue`. A title outside a `Section` header gets the `.isHeader` trait.
  - A spoken label matches the visible text, so Voice Control users can say what they see. Where it can't, `accessibilityInputLabels(_:)` adds the visible words. Hints are added only when the label doesn't say what happens.
  - Labels, values and hints are view text, worded in the view, while models expose values (ADR-0008). How they're localized is #22's.
- **Contrast.** Text uses the hierarchical styles (`.primary`, `.secondary`, `.tertiary`) or the tint. A system status color, such as green, orange or red, colors a status's symbol or a fill, never the text that carries its meaning, and the status's words stay `.primary` or `.secondary`. Some default system colors fall below 4.5:1 on a white background: green and orange are about 2:1, and red is under 4.5:1 (from published values, not measured here). A custom color (the accent) meets WCAG 2.2 AA in light and dark, with and without Increase Contrast: 4.5:1 for text, 3:1 for large text, symbols and control boundaries. Large text means `.title3` and larger at the default size (WCAG's 18 point, or 14 point bold). The accent is measured as text against the system background and the grouped backgrounds, and as a `.borderedProminent` fill against its white label. It's checked with Accessibility Inspector's color contrast calculator.
- **Never color alone.** A status shown in color also has a symbol and words, or a symbol and an accessibility label, so it reads with Differentiate Without Color, in grayscale and with VoiceOver.
- **Reduce Motion.** System transitions as they come. A custom animation reads `accessibilityReduceMotion` and drops the motion: no animation, or a crossfade. No custom animation starts on its own or loops. System indicators such as `ProgressView` are fine.
- **Reduce Transparency.** Translucency comes only from system materials and glass, which adapt. No hand-made translucency, such as a dimmed background over content.
- **Hit targets of at least 44×44 points.** List rows, toolbar items and bordered buttons at the regular control size have them. A text-only or icon-only button elsewhere, a button at a smaller control size, and any custom tappable area get a frame of at least 44×44 and a `contentShape(_:)`. The audit's hit-area warning is the check.
- **Photos don't invert.** An image that must keep its colors, such as a photo, gets `.accessibilityIgnoresInvertColors()`.

### How it's checked

- **A checklist in each pull request that adds or changes a screen.** It's run on the iOS 27.2 iPhone 18 Pro and iPad Pro 13-inch (M5) simulators, the iPad in a resized window (ADR-0014), and the pull request description includes it, ticked. Commands name the device (`<device>`, its name or UDID), because with both booted `booted` picks one of them arbitrarily:
  1. Accessibility Inspector's audit of each changed screen: no warning left, or each one left explained.
  2. Accessibility Inspector's inspection: every control has a label, the order matches the reading order, and decorative images are skipped.
  3. The smallest and largest sizes (`xcrun simctl ui <device> content_size extra-small`, then `accessibility-extra-extra-extra-large`): nothing truncated or overlapping, everything reachable.
  4. Dark appearance (`xcrun simctl ui <device> appearance dark`), and Increase Contrast (`increase_contrast enabled`) in light and dark.
  5. Reduce Motion and Reduce Transparency on (`xcrun simctl spawn <device> defaults write com.apple.Accessibility ReduceMotionEnabled -bool true`, and `EnhancedBackgroundContrastEnabled` for Reduce Transparency), with the app relaunched afterwards: custom animations drop their motion, and glass and materials stay legible. If the app doesn't follow the settings, use the simulator's Settings app instead. If neither works, stop and revisit this ADR.
  6. Simulator screenshots of each changed screen at the default and largest sizes, in light and dark, attached to the pull request.

  Both simulators' settings are reset afterwards (`content_size large`, `appearance light`, `increase_contrast disabled`, and `ReduceMotionEnabled` and `EnhancedBackgroundContrastEnabled` written as `false`), so the next check starts from the defaults. An agent runs the `simctl` steps and takes the screenshots, saved outside the repository. It then asks the user to run the Accessibility Inspector steps and attach the screenshots, since `gh` can't upload images. Nobody ticks a step they didn't run.
- **VoiceOver on a device.** The simulator has no VoiceOver. Before a TestFlight build whose screens changed since the last one, the author goes through those screens with VoiceOver on a device.
- **Review checks the code rules:** text styles, no color literals, no `.onTapGesture`, labels on icon-only controls, no glass on content, and no status shown by color alone.
- **No automated check yet:** no XCUITest audit, no snapshot tests and no lint rule. When ADR-0017's SwiftLint arrives with CI (#2), these code rules are candidates for custom rules.

### Previews

- **No previews.** Views have no `#Preview` blocks. Screens are checked in the running app on the simulator, where an agent can also take screenshots. `ENABLE_PREVIEWS` stays as Xcode's template set it: it does nothing without previews. Revisit when checking a screen by running the app gets slow. That ADR decides where preview fakes live, which can't be through `BikeComponentsUI` depending on `BikeComponentsTestSupport` (ADR-0012).

### UI and snapshot tests

- **Still none.** ADR-0012's revisit is answered. `performAccessibilityAudit()` would cover only part of the checklist. It needs an XCUITest target, and an app that launches over fakes, which aren't in the product, through a launch-argument branch in the composition root (ADR-0010). There are no custom visuals for snapshot tests to guard, and their reference images would be recorded again at every toolchain move (ADR-0012). Revisit UI tests when there are enough screens that the checklist gets skipped, or when an accessibility regression reaches a tester.

### Options considered

Styling approach:

- **System first, no tokens (chosen).** Liquid Glass, dark mode, Increase Contrast, Reduce Transparency and Dynamic Type come from the system, with the least code to write and review.
- **System first with a small token layer** (a `Style/` folder with named spacing, radii and colors). There's no design for tokens to encode, so they would be guesses, and the system's defaults are already consistent. Shared styling arrives when it repeats instead.
- **A custom design system** (own button styles, palette and type scale). The most code, every custom style has to handle states, Dynamic Type, contrast variants and glass again, and the app would look unlike the OS its testers use.
- **Opt out of Liquid Glass** with `UIDesignRequiresCompatibility`. A temporary switch for apps not yet updated, and this app starts on the current release.

Showing a status:

- **One view-side mapping per enum to a system color, symbol and words (chosen).** One place per status, and colors that already adapt.
- **Models expose colors or symbol names.** Mixes view decisions into `Presentation/` (ADR-0008).
- **Custom asset colors per status.** Each needs its own dark and high-contrast variants, which system colors already have, and contrast checks. The system colors' default variants don't all meet AA as text either, which is why a status's words stay in the text styles.

Accent color:

- **System tint until the icon exists (chosen).** The accent can then match the icon.
- **Choose an accent now.** A color picked before the icon may not match it.

App icon:

- **An Icon Composer `.icon` compiled by Xcode (chosen).** Light, dark and tinted looks from one layered source.
- **A bitmap `AppIcon` set in the asset catalog.** No layered glass, and each appearance is a separate bitmap to keep in step.

Checking accessibility:

- **A manual checklist per pull request, and VoiceOver on a device before TestFlight (chosen).** It covers layout, appearance and settings that no automated check covers fully, and needs no new target.
- **An XCUITest target running `performAccessibilityAudit()` on each screen.** A new target, an app launching over fakes that aren't in the product, a launch-argument branch in the composition root, and slow runs, for part of the checklist.
- **Snapshot tests at several sizes and appearances.** A package to admit (ADR-0006), and reference images recorded again at every toolchain move (ADR-0012).
- **Accessibility later.** Retrofitting every screen costs more than building each one to the baseline.

Previews:

- **None (chosen).** Nothing to wire, and screens are checked in the running app anyway.
- **A preview module outside the product,** depending on `BikeComponentsUI` and `BikeComponentsTestSupport`. A new kind of module (ADR-0004), and whether Xcode renders previews from it isn't known.
- **Previews in `BikeComponentsUI` with their own fakes.** Ships the fakes in the app, and duplicates them (ADR-0010).

### Where this diverges from the reference project

- **App icon.** Same Icon Composer source as its ADR-0017. But here an Xcode project builds the app (ADR-0004), so Xcode's asset compilation replaces the `actool` recipe and its check that the output was written. `CFBundleIconName` comes from the build setting instead of fixed `Info.plist` keys, and the icon is for iPhone and iPad (`shared`) instead of macOS.
- **Previews.** Same outcome, none, for another reason: there they don't render in a SwiftPM-only build. Here they would render, but would need fakes the app can't ship.
- **Styling and accessibility.** New ground. The reference project has neither, so nothing is reused.

## Consequences

- **Easier:** screens look like the OS and get Liquid Glass, dark mode, Increase Contrast and Reduce Transparency without code; there are few style choices to review; accessibility is built into each screen from its first version.
- **Harder:** every pull request that changes a screen runs the checklist and attaches screenshots; layouts have to work at the largest accessibility size, which takes alternate layouts; VoiceOver needs a device; nothing automated catches a regression between checklist runs.
- **Answered for earlier ADRs.** ADR-0012: no previews, and still no UI or snapshot tests. ADR-0014: the placeholder detail is a `ContentUnavailableView`. ADR-0011: a failed load's error and retry use a `ContentUnavailableView`.
- **The icon change** (before the first TestFlight build, ADR-0017): the author makes `BikeComponents/AppIcon.icon` in Icon Composer. The same change sets `ASSETCATALOG_COMPILER_APPICON_NAME`, fills the `AccentColor` color set from the icon, sets `ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME`, checks the accent's contrast, checks that the tint reaches `BikeComponentsUI`'s views, and checks the icon on the home screen in its light, dark, tinted and clear looks.
- **The first screens (#4)** run the checklist first. ADR-0014's simulator checks run at the same time.
- **Agents.** `CLAUDE.md` summarizes these rules and the checklist.
