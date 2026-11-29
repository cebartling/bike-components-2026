# 18. Localization

- Status: Accepted
- Date: 2026-11-28

## Context

The first screens (#4) and their error wording (ADR-0011) are next, and every one of them has user-facing strings, distances, durations and dates. #22 asks whether strings go into String Catalogs from the first one, how keys, comments and plurals are written, how values such as Strava's distances (in meters) are formatted for the user, and which languages are planned.

Earlier ADRs already settle part of it:

- **ADR-0003.** Core imports Foundation only, does no I/O and never reads the current locale, calendar or time zone.
- **ADR-0008.** Models expose values, not formatted text. Views format with `FormatStyle` through `Text(_:format:)` and similar APIs, which apply the environment's locale. It left user-facing strings and string catalogs to this ADR.
- **ADR-0010.** Models get the current date through `now` and a `Calendar` passed in. Views use the environment.
- **ADR-0011.** Models map errors to display state, and views word them, with one wording function per Core error enum in `BikeComponentsUI`, outside `Presentation/`. Nothing words an error through `localizedDescription` or `LocalizedError`. A case's `detail` and the persistence adapter's opening error are built by adapters for debugging and shown as secondary text. It left the localization of the wording to this ADR.
- **ADR-0012.** Views have no unit tests.
- **ADR-0013.** The app target's settings keep Xcode's template values `SWIFT_EMIT_LOC_STRINGS = YES` and `STRING_CATALOG_GENERATE_SYMBOLS = YES`. The project level keeps `LOCALIZATION_PREFERS_STRING_CATALOGS = YES`, and the project's development region is `en`.
- **ADR-0017.** SwiftLint, arriving with CI (#2), has custom rules at error severity, and a rule that only enforces an accepted ADR needs no new ADR.
- **ADR-0019.** Icon-only buttons are built with a title (`Button(_:systemImage:)`), a displayed status gets its words from one view-side mapping per enum, and accessibility labels, values and hints are view text. It left their localization to this ADR.

Forces at play:

- **Audience.** The author and TestFlight testers (ADR-0002), in English. The author chose English only for now, and to take distance units from the device's region setting rather than from Strava's athlete preference or an in-app setting.
- **Strava sends meters** for distances and elevation, and seconds for durations. Its athlete profile has a `measurement_preference` (`feet` or `meters`), which this decision doesn't use.
- **Agents build with `xcodebuild`.** The author builds in Xcode too, but most builds and every test run are command-line builds.
- **Checked with Xcode 27.2 on the iOS 27.2 simulator,** in a scratch package outside the repository with ADR-0005's settings and `BikeComponentsUI`'s main-actor default isolation:
  - **A package target's catalog needs `defaultLocalization`.** With `defaultLocalization: "en"` in `Package.swift`, a `Resources/Localizable.xcstrings` file in the target is compiled into the target's resource bundle (`<Package>_<Target>.bundle/en.lproj/Localizable.strings` and `.stringsdict`) without a `resources:` entry.
  - **A lookup without the bundle misses the package's catalog, silently.** `String(localized: "greeting")` returned the key, `greeting`, while `String(localized: "greeting", bundle: .module)` and `bundle: #bundle` returned the catalog's value. With an English text as the key, the miss doesn't show, except in plurals: `String(localized: "\(1) rides")` gave "1 rides", and with `bundle: .module` it gave "1 ride". SwiftUI's `Text("…")` and `Label("…", …)` look in the main bundle by default too (SwiftUI's documentation).
  - **`xcodebuild` doesn't extract strings into the catalog.** After a command-line build, a string used only in code (`Text("…", bundle: .module)`, `String(localized: "…", bundle: .module, comment: …)`) was still missing from the `.xcstrings` file, and from the compiled table. Xcode's IDE syncs the catalog when it builds (Apple's documentation; not checked here).
  - **Generated symbols work in a package target.** For an entry added to the catalog by hand (`"extractionState" : "manual"`), the build generates a symbol: `String(localized: .greeting)` and `Text(.greeting)` resolved to the catalog's value with no `bundle:` argument. A plural entry `rideCount` (`%lld ride` / `%lld rides`) became a function, `.rideCount(_:)`, giving "1 ride" and "3 rides". An entry `dueIn` with the value "Due in %@" generated `static func dueIn(_ arg1: String) -> LocalizedStringResource`, and `.dueIn("250 km")` gave "Due in 250 km". `Button` (including `Button(_:systemImage:)` and `Button(_:role:)`), `Label`, `Toggle`, `TextField`, `Picker`, `DatePicker`, `LabeledContent`, `Section`, `ContentUnavailableView(_:systemImage:description:)`, `.navigationTitle`, `.alert`, `.confirmationDialog` and a toolbar button all accepted symbols, and so did `.accessibilityLabel`, `.accessibilityHint` and `.accessibilityInputLabels` given `Text(.key)`. A symbol for a key that isn't in the catalog doesn't compile.
  - **The region decides the unit, and the UK gets miles.** 42,195 m with `.measurement(width: .abbreviated, usage: .road)`: "26 mi" for `en_US` and `en_GB`; "42 km" for `de_DE`, `en_CA`, and for `en_US` or `en_GB` with the measurement system set to metric, as the Measurement System setting does (`Locale.Components.measurementSystem`, or `@measure=metric`). `usage: .general` gave the same units for 42 km, but picks feet for short distances where `.road` picks miles (1,500 m: "0.93 mi" with `.road`, "4,921.3 ft" with `.general`). `usage: .asProvided` kept meters for every locale ("42,195 m").
  - **`.road` rounds.** 42,195 m showed as "26 mi" or "42 km", and 3,000 km as "1,864 mi" with `numberFormatStyle: .number.precision(.fractionLength(0))`. Precision is set through `numberFormatStyle`.
  - **`.road` switches to small units for short distances.** 0 m showed as "0 ft" (`en_US`), "0 yd" (`en_GB`) or "0 m" (`de_DE`), and 300 m as "1,000 ft", "350 yd" or "300 m". Converting to miles (measurement system `.us` or `.uk`) or kilometers (otherwise) first, then formatting with `usage: .asProvided` and `.number.precision(.fractionLength(1))`, gave "0.0 mi", "0.2 mi", "26.2 mi" and "1,864.1 mi", or "0,3 km" and "42,2 km" for `de_DE`. Without a `numberFormatStyle`, `.asProvided` printed six decimals ("0.186411 mi").
  - **No usage fits an elevation.** 1,234 m of climbing showed as "0.77 mi" or "1.2 km" with `.road`, as "4,049 ft" or "1.2 km" with `.general`, as "48,583 in" with `.person` and as "4,048 ft, 6.7 in" with `.personHeight`. There is no `.elevation` usage.
  - **Durations follow the locale.** `Duration.seconds(5025).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))` gave "1 hr, 24 min" for `en_US`, "1 Std., 24 Min." for `de_DE` and "1 hr, 24 mins" for `en_CA`.
  - **The value types are `Sendable`.** A `Sendable`, `Hashable`, `Codable` struct holding a `Measurement<UnitLength>` and a `Duration` compiles in Swift 6 mode and crosses into a `Task`.
- **Checked in this repository,** after the change below: `just test` passes with the new catalog test, `just build` builds the app, the built app holds `BikeComponentsKit_BikeComponentsUI.bundle/en.lproj/Localizable.strings`, its `Info.plist` has `CFBundleDevelopmentRegion` `en`, and the launched app shows "Bike Components" from the catalog.
- **Reference project.** investment-simulator-2026 has no String Catalogs and no localization ADR. Its [ADR-0002](https://github.com/cebartling/investment-simulator-2026/blob/main/docs/adr/0002-money-and-numeric-representation.md) keeps formatting out of Core: presentation formats money with `Decimal.FormatStyle.Currency`, and Core never produces display strings.

## Decision

We will put every user-facing string in a String Catalog from the first one, with keys added by hand and used through the symbols Xcode generates, and format every value with Foundation's `FormatStyle` in the view's locale, on the terms below.

### Languages

- **English only.** The catalog's source language is English, and no other localization is added. A second language is a later decision. Adding it is translating the catalog's entries and adding the language to the project's localizations, not extracting strings.

### Where strings live

- **One catalog, in `BikeComponentsUI`:** `Sources/BikeComponentsUI/Resources/Localizable.xcstrings`, with `defaultLocalization: "en"` in `Package.swift`. Only `BikeComponentsUI` has user-facing strings: its views and ADR-0011's wording functions.
- **Nowhere else.** Core never produces display text (ADR-0003, ADR-0008). Adapters produce only ADR-0011's details and the persistence adapter's opening error, which are English debugging text, shown verbatim and never localized. The app target has no catalog until it has a user-facing string. Strings for `Info.plist` keys would then go in `BikeComponents/InfoPlist.xcstrings`.
- **User data is shown as it is.** Names and descriptions from Strava, and error details, are shown with `Text(verbatim:)` or a `String` value, never looked up in the catalog.

### Keys, symbols, comments and plurals

- **Keys are added to the catalog by hand.** Each entry has `"extractionState" : "manual"`, a key in lower camel case that says what the text is for (`launchFailedTitle`, `rideCount`), an English value and a `comment` that says where the text appears, for a translator. Agents edit the catalog as JSON text, in Xcode's own formatting (keys sorted, `" : "` between key and value, two-space indent), to keep Xcode from rewriting it. Whether a build in Xcode's IDE leaves a catalog of hand-added entries untouched isn't checked yet: the author builds once in Xcode and checks that `git status` shows no change to the catalog. If Xcode rewrites it, the catalog follows Xcode's output from then on.
- **Code uses the generated symbols.** `Text(.appName)`, `Label(.launchFailedTitle, systemImage: …)`, `Button(.retry) { … }`, `.navigationTitle(.bikes)`, and `String(localized: .key)` where an API takes a `String`. A misspelled or deleted key doesn't compile, and a symbol finds the module's catalog by itself.
- **No localizable literals.** In `BikeComponentsUI`, no initializer or modifier that takes a `LocalizedStringKey` gets a string literal: not `Text("…")`, `Label("…", …)`, `Button("…")` and the other controls, nor `.navigationTitle("…")`, `.accessibilityLabel("…")`, `.accessibilityHint("…")`, `.accessibilityValue("…")`, `.alert("…", …)`, `.confirmationDialog("…", …)` or `.help("…")`. No `String(localized: "…")`, `LocalizedStringKey("…")` or `LocalizedStringResource("…")` is written by hand either. All of these look in the main bundle and fail silently. Review checks it until CI (#2) adds SwiftLint, whose custom rule (ADR-0017) then flags a string literal passed to a listed name. A regex rule can only match the names it lists, so the list grows as screens use more APIs, and review still covers the rest. A literal that must not be localized (a symbol name, a format sample) uses `Text(verbatim:)`.
- **Plurals are catalog variations.** An entry whose text depends on a count has `plural` variations (`one`, `other`) with a `%lld` argument, and its symbol is a function: `Text(.rideCount(count))`. No `if count == 1` in code, and no inflection markdown.
- **A value inside a sentence is a `%@` argument.** An entry such as `dueIn` ("Due in %@") generates `static func dueIn(_ arg1: String) -> LocalizedStringResource`, so the view formats the value first, in the environment's locale, and passes the result: `Text(.dueIn(distanceText))`. `%lld` is only for a plural's count. A wording function whose case carries a value, such as ADR-0011's `rateLimited(resetsAt:)`, takes the `Locale`, `Calendar` and `TimeZone` from the view's environment as parameters and formats the value with them.
- **Wording functions return `LocalizedStringResource`.** ADR-0011's function for a Core error enum returns a generated symbol for each case, and the view shows it with `Text(_:)`. A case's detail is shown under it with `Text(verbatim:)`. ADR-0019's status mappings return their words the same way.
- **Accessibility text is catalog text too.** An icon-only button's title (`Button(.addComponent, systemImage: "plus")`), and every accessibility label, hint and input label (`.accessibilityLabel(Text(.key))`), comes from the catalog. A label that repeats visible text uses the same entry.
- **A removed use removes its entry.** Hand-added entries are never marked stale by a build, so the change that stops using a key deletes it from the catalog.

### Formatting values

- **Values travel as values.** A distance is a `Measurement<UnitLength>` from the Strava adapter's mapping onward: in Core, in display state and in the view. A duration is a `Duration`, and an instant is a `Date`. No `Double` of meters or seconds reaches a model. Core compares and adds measurements without caring about their units (ADR-0003).
- **Views format, with the environment's locale.** `Text(_:format:)` and similar APIs take the locale, calendar and time zone from the environment (ADR-0008). A view that calls `formatted(_:)` passes the environment's locale itself.
- **Distances are kilometers or miles, through one helper.** Ride distances, bike and component distances, and service intervals are shown in miles when the locale's measurement system is `.us` or `.uk`, and in kilometers otherwise, never in feet, yards or meters. One helper in `BikeComponentsUI`, outside `Presentation/`, converts the measurement and formats it with `usage: .asProvided` and the precision the screen passes, which it requires (`.asProvided` alone prints six decimals). It is written, with its test, by the first screen that shows a distance. The device's region and its Measurement System setting decide: the UK gets miles unless the setting is metric. There is no unit setting in the app, and Strava's `measurement_preference` isn't used.
- **Elevation is undecided.** No unit usage formats a climb in feet or meters (see Context). The first screen that shows elevation decides how, probably by converting to feet or meters from the locale's measurement system and formatting with `.asProvided`, as the distance helper does. A helper holding that decision lives in `BikeComponentsUI` outside `Presentation/`, with a test.
- **Entering a distance is undecided.** `Measurement.FormatStyle` has no parse strategy, so a field can't bind to a measurement through it, and an interval typed as 1,864 mi is 2,999.8 km. The first screen that takes a distance, such as a service interval, decides the field's unit (probably km or mi from the locale's measurement system, shown beside a number field) and whether the measurement is stored in the unit entered.
- **Durations use `Duration.UnitsFormatStyle`** (`.units(allowed:width:)`) for elapsed and moving times, or `.time(pattern:)` where a clock-style time fits.
- **Dates use `Date.FormatStyle`** in the environment's calendar and time zone. How Strava's `start_date_local` is read stays with #3 (ADR-0011).
- **Numbers use `.number`, `.percent` and their relatives.** No `String(format:)` and no string interpolation of a number in user-facing text.

### Tests

- **One catalog test.** `BikeComponentsUITests` checks that generated symbols resolve to their English text. It passes the symbols as arguments and resolves them in the test body. A lookup that misses the catalog returns the key, so the test fails if the symbols stop resolving through the module's catalog (checked: a wrong expected value fails it). Each new entry doesn't need its own test, and wording isn't tested (ADR-0012).
- **Formatting is Foundation's.** Views have no unit tests. A formatting helper that holds a decision of ours, such as the distance helper or the elevation conversion, is tested in `BikeComponentsUITests`.

### Applied to the existing code

- `Package.swift` sets `defaultLocalization: "en"`. `BikeComponentsUI` gains `Resources/Localizable.xcstrings` with `appName` and `launchFailedTitle`. `RootView` uses them, and shows the launch error with `Text(verbatim:)`. `StringCatalogTests.swift` checks both entries.

### Options considered

String Catalogs:

- **From the first string (chosen).** Little cost while there are two strings, and a second language is translation work only.
- **Plain literals until a second language is planned.** Rejected: every string written in the meantime is extracted, keyed and commented later, across every screen.

Keys:

- **Hand-added keys used through generated symbols (chosen).** A key that doesn't exist doesn't compile, the symbol finds the module's catalog by itself, and `xcodebuild`'s lack of extraction doesn't matter.
- **English text as the key, extracted from code.** The usual Xcode workflow. Rejected: every call in a package needs `bundle: .module` or `#bundle`, and a forgotten one fails silently, showing the English key with wrong plurals. Extraction runs only in Xcode's IDE, so an agent's strings wouldn't reach the catalog until the author builds in Xcode.
- **`Text("…", bundle: #bundle)` everywhere.** Fixes the lookup, but leaves the silent miss for any call that omits it, and the extraction gap.

Units:

- **The device's region setting (chosen by the author).** No setting to build or store, and it follows the Measurement System setting.
- **Strava's `measurement_preference`.** It would have to be imported and kept per device or synced (ADR-0009), and it says nothing for a device that hasn't connected.
- **An in-app setting.** A settings screen and storage, for what the system already offers.

Distance usage:

- **Kilometers or miles from the measurement system, formatted `.asProvided` (chosen).** One unit for every distance on a bike, whatever its size, at the cost of a small helper and its test.
- **`.road`.** The region's unit for road distances, but under about half a mile it switches to feet, yards or meters, so a new component would show "0 ft" or "0 yd".
- **`.general`.** Picks feet for short distances too, and its choice isn't documented as being for distances travelled.

### Where this diverges from the reference project

- **String Catalogs.** The reference project has none. Here every user-facing string is in one from the start.
- **Kept:** Core never produces display text, and views format values with `FormatStyle`, as its ADR-0002 does for money.

## Consequences

- **Easier:** adding a language later; spotting a missing or misspelled key, which doesn't compile; getting plurals right; showing distances in the user's units without a setting.
- **Harder:** every string is a catalog entry with a key and a comment, written by hand, before the code that uses it compiles. Reading a view shows keys, not the English text. The compiler accepts a localizable literal, so review has to catch one until the SwiftLint rule arrives.
- **Answered for earlier ADRs.** ADR-0004: the one string catalog lives in `BikeComponentsUI`'s `Resources/`, and the app target has none until it has a user-facing string. ADR-0008: user-facing strings live in `BikeComponentsUI`'s catalog. ADR-0011: wording functions return generated symbols, and details aren't localized. ADR-0019: titles of icon-only buttons, accessibility labels, hints and input labels, and status words come from the catalog.
- **CI (#2)** adds the SwiftLint custom rule for localizable literals in `BikeComponentsUI`, with the import rules.
- **Strava (#3)** maps meters to `Measurement<UnitLength>` and seconds to `Duration` in the adapter, and decides how `start_date_local` is read.
- **First screens (#4)** add their strings to the catalog, write the distance helper with its test, and choose each distance's precision. The first one that shows elevation decides its format, and the first one that takes a distance decides how it is entered.
- **A second language** brings layout checks for longer text, such as Xcode's pseudolanguages, beside ADR-0019's Dynamic Type checks.
- **Agents.** `CLAUDE.md` states the rules for new user-facing strings and values.
