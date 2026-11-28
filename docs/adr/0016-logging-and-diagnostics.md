# 16. Logging and diagnostics

- Status: Accepted
- Date: 2026-11-28

## Context

The Strava adapter (#3) and the persistence adapter are the first code with failures worth tracing: expired or rotated tokens, rate limits, retries, partial imports, store migrations and the reconciliation of duplicates that arrive through CloudKit. Once a TestFlight build is on a tester's device, a screenshot of an error and the device's logs are all there is to diagnose it from. #20 asks for logging conventions, signposts, a crash-reporting choice and a stance on exporting diagnostics before that code is written, so every adapter is instrumented the same way.

Earlier ADRs already settle part of it:

- **ADR-0003.** Core imports Foundation only and does no I/O. `os` isn't Foundation, so Core can't log.
- **ADR-0006.** A third-party crash reporter or logging package needs an admitting ADR that clears its bar, which rules out binary targets and data collection that isn't the package's job.
- **ADR-0008.** Every file in `BikeComponentsUI`'s `Presentation/` imports Foundation, Observation and `BikeComponentsCore` only, so presentation models can't log.
- **ADR-0010.** The composition root holds no logic. No singletons of our own, and no global or `static` that holds a dependency, but `let` constants of `Sendable` types are allowed.
- **ADR-0011.** Every framework error is mapped to a Core error case inside the adapter. A case's `detail` is built from chosen parts (method and path, status, a `URLError`'s code, a store error's type and `localizedDescription`, a coding path) and never holds tokens, the client secret, authorization codes, headers, bodies or a URL's query. It left to this ADR whether details are logged.
- **ADR-0013.** Build settings and `Info.plist` values, the Strava client ID and secret among them, are never logged.

Forces at play:

- **Audience.** The author and TestFlight testers (ADR-0002). Testers send screenshots and TestFlight feedback, and the author can plug a device into a Mac. There is no backend to receive anything.
- **Personal data.** Strava data names the athlete, their bikes and their rides, and activities carry locations. Identifiers (Strava athlete, gear and activity IDs, domain `UUID`s) aren't secret, but they are about one person.
- **Apple's unified logging, from Apple's documentation (not checked on a device):**
  - `Logger` (the `os` module) takes a subsystem and a category. Interpolated values take a `privacy:` argument: `.public`, `.private`, or `.private(mask: .hash)`, which logs a hash of the value instead of the value, so lines can be matched without showing it. Without the argument, dynamic strings and objects are private, and scalars such as integers and Booleans are public. So a Strava activity ID, an `Int`, is public unless it's annotated.
  - On a device, private values are redacted in the stored log unless a debugger is attached or a logging profile enables private data.
  - Levels are `debug`, `info`, `notice` (the default), `error` and `fault`. `debug` messages are kept in memory only. `info` messages are kept in memory, written to the data store only when a fault (and, optionally, an error) follows, and dropped as the buffer fills. `notice`, `error` and `fault` are written to the data store.
  - `OSSignposter` marks intervals and events for Instruments. It can be built from a `Logger`.
  - Crash reports from TestFlight builds reach the Xcode Organizer and App Store Connect from testers' devices, and TestFlight lets testers send feedback with a screenshot and a comment. Whether a tester's sharing settings can hold a TestFlight crash report back wasn't checked. MetricKit delivers crash, hang and metric payloads to the app itself on a later launch. What the app does with them is up to the app.
- **Checked with Xcode 27.2 on the iOS 27.2 simulator,** in a scratch package outside the repository with ADR-0005's settings:
  - `extension Logger { static let strava = Logger(subsystem: …, category: …) }` in a nonisolated module, a global `let` `Logger` in a main-actor module, and a global `let` `OSSignposter(logger:)` all build in Swift 6 mode with no warnings: `Logger` and `OSSignposter` are `Sendable`.
  - The simulator doesn't redact: `log show` and `OSLogStore` printed default-private strings and `UUID`s, `.private` values and `.private(mask: .hash)` values in plain text. Privacy annotations can't be checked on the simulator.
  - `notice` and `error` messages were in the stored log. `info` messages showed with `log show --info`. `debug` messages showed with neither `--debug` nor `OSLogStore`.
  - `OSLogStore(scope: .currentProcessIdentifier)` read back the process's own `info`, `notice` and `error` entries. A second test run read only its own entries, not the first run's. On iOS there is no wider scope, so an app can't read the log of an earlier run, such as one that crashed.
- **Reference project.** investment-simulator-2026 has no `os.Logger` use, no signposts and no crash reporting. There is no prior art to reuse.

## Decision

We will log with `os.Logger` in the driven adapters only, with explicit privacy on every interpolated value, and rely on Apple's own crash reporting, on the terms below.

### Where logging happens

- **Only the driven adapters log:** `BikeComponentsPersistence` and `BikeComponentsStrava`, and any later driven adapter. They are where the I/O and the framework errors are. They import `os`. Core can't log (ADR-0003), and neither can presentation models (ADR-0008). Views and the composition root don't log: they have nothing to trace that the adapters and the screen don't already show. A failed launch is logged by the adapter that threw it.
- **Core's decisions are logged by the adapter that applies them.** Core does no I/O, so a rule such as ADR-0009's reconciliation is logged when the persistence adapter carries out its result: how many duplicates were merged and deleted, with the `UUID`s hashed.
- **`Logger` only.** No `print`, `debugPrint`, `dump`, `NSLog` or the C `os_log` functions in shipping code.
- **Loggers are `static let` constants, not dependencies.** Each logging module declares its loggers in one internal file, `Logging.swift`, as `extension Logger { static let <area> = Logger(subsystem: "com.pintailconsultingllc.BikeComponents", category: "<Area>") }`. A `Logger` is a `Sendable` `let` constant that nothing reads back and no behavior depends on, so it is one of ADR-0010's allowed constants, not a dependency: it isn't injected, and no test replaces it.
- **One subsystem, categories per area.** The subsystem is the app's bundle identifier, written as a literal: if `PRODUCT_BUNDLE_IDENTIFIER` changes, the literal in each `Logging.swift` is changed by hand. The category names the area in upper camel case. Each module starts with one, `Strava` and `Persistence`, and splits one off (such as `StravaAuth` for the token actor) when a single category gets hard to filter.

### Levels

| Level | For | Examples |
| --- | --- | --- |
| `debug` | Development tracing, never needed after the fact | A decoded page's item count, each upserted record |
| `info` | One line per unit of I/O | Each Strava request (method, endpoint, attempt, status, duration), each store save |
| `notice` | Milestones and state changes | Store opened (schema version), a migration stage ran, a token refreshed, a retry waited, reconciliation merged records, an expected outcome the adapter is about to throw (below) |
| `error` | A failure the adapter is about to throw | Every other mapping of a framework error or status to an error case |
| `fault` | A broken assumption in our own code | A state the adapter's own logic should make impossible |

- **An error is logged once, where it is mapped.** The adapter logs one line just before it throws the Core case, and nothing above it logs the same failure again. The line's level depends on the case. `cancelled` is `info`, because cancelling isn't a failure (ADR-0005). Expected outcomes are `notice`: `rateLimited` (with the reset time), `notConnected`, `offline`, and `gearIDTaken`, which ADR-0009 expects when a duplicate arrives (a second failure after reconciling reaches the UI). Every other case is `error`.
- **An `error` line stands on its own.** `info` lines cost little, but they may not be in the stored log after a failure: only a fault reliably writes them out. So the `error` line carries everything needed to read it alone: the method, endpoint template, attempt, status or `URLError` code, and the case it maps to.

### Privacy

- **Every interpolated value states its privacy,** numbers and Booleans included. The default makes strings private and integers public, so an unannotated Strava ID would be public. With the argument written out, review sees each choice.
- **`.public`:** fixed, non-personal values: the HTTP method, the endpoint as a template (`GET /athlete/activities`, `GET /activities/{id}`, never the request's own path), status codes, attempt numbers, durations, counts, page numbers, a `URLError`'s code by name and number, a store error's type and an `NSError`'s domain and code (such as `NSCocoaErrorDomain 134110`), an error case's name, rate-limit usage values and reset times, schema versions, the store's file name, and a type and coding path that didn't decode.
- **`.private(mask: .hash)`:** identifiers: domain `UUID`s and Strava athlete, gear and activity IDs. Lines about the same record can be matched without showing which one.
- **`.private`:** other personal or free-form text: names, descriptions, and a framework error's `localizedDescription`.
- **Never passed to a logger, even as private:** access and refresh tokens, the client secret, authorization codes, request and response headers and bodies, URLs (whole, or their query), the redirect URL (ADR-0014), `String(describing:)` of an `NSError` or `URLError`, build settings and `Info.plist` values (ADR-0013), coordinates and map polylines. Private values appear in full under a debugger or with a logging profile, so privacy doesn't make these safe to log.
- **Details aren't logged as a whole.** An error line logs the parts a `detail` is built from (ADR-0011), each with its own privacy, so the concrete path with its IDs is logged as a template and hashed IDs.
- **Checked on a device.** The simulator doesn't redact. The first adapter code that logs is checked once on a device, without a debugger, with Console.app: public values show, private ones show as `<private>`, and hashed ones show as hashes. The same check collects the device's stored log with `log collect --device` and finds the lines there. If not, stop and revisit this ADR.

### Signposts

- **None yet.** Instruments' network and Core Data tools already show requests and fetches, and no performance question has come up. When one does, the module adds an `OSSignposter` built from its logger (`OSSignposter(logger: .strava)`), as a `static let` beside it, with intervals named for the operation (such as `Import page`). Its messages follow the privacy rules above.

### Crash reporting

- **Apple's only.** Crashes from TestFlight builds are read in the Xcode Organizer and App Store Connect, and testers send TestFlight feedback with a screenshot, which carries an error's detail (ADR-0011).
- **No third-party crash reporter or analytics SDK.** No MetricKit subscriber yet: its payloads arrive in the app on a later launch, and with no backend they would only be logged on the device they came from. Revisit MetricKit if the Organizer misses crashes or hangs that testers report.

### Diagnostics export

- **No in-app log export.** An app can read only its current process's log, so an export can't hold a run that crashed, and the screen already shows an error's detail. Console.app streams a connected device's log only live, so the author watches it there, filtered by the subsystem, while reproducing a problem. A failure that already happened is read from the device's stored log, collected on the Mac with `log collect --device` and opened in Console.app (not checked yet: the device check below tries it). If a tester's problem can't be reproduced, the author asks them for a sysdiagnose, which carries the stored log with private values redacted. Revisit if that isn't enough.

### Tests

- **Logs aren't tested.** No test reads log output or replaces a logger. Review checks levels and privacy annotations, and the device check above checks redaction once.

### Options considered

Logging API:

- **`os.Logger` (chosen).** Built in, cheap when a level isn't kept, privacy per value, and Console.app and sysdiagnose read it.
- **`print` or `NSLog`.** No levels and no privacy. `NSLog` writes every value in full.
- **A logging package (swift-log, CocoaLumberjack).** A package under ADR-0006 for one app on one platform. swift-log's backend for unified logging would still be `os.Logger`.

Where logging happens:

- **Driven adapters only (chosen).** They do the I/O, and no existing import rule changes.
- **A logging port in Core.** Core could log its rules' decisions, but every use case and test would take another port, and the adapter applying a decision can log it anyway.
- **Allow `os` in `Presentation/`.** Models could log their intents, but that changes ADR-0008's import rule, and an intent's outcome is already display state.

Logger as a dependency:

- **`static let` constants (chosen).** No wiring, and nothing reads them.
- **Injected loggers.** ADR-0010's style for everything else, but every adapter initializer and test would pass one for output no test checks.

Privacy:

- **Explicit on every value (chosen).** The integer default would make Strava IDs public, and review can't see an omitted argument.
- **Rely on the defaults.** Shorter lines, but IDs would be public.
- **Everything private.** Safe, but a tester's sysdiagnose would show only `<private>`.

Crash reporting:

- **Apple's only (chosen).** Nothing to add, and no data leaves the device beyond what testers choose to share.
- **MetricKit.** Payloads arrive in the app, but there is nowhere to send them.
- **Crashlytics or Sentry.** Data collection, a third-party service, a privacy declaration, and ADR-0006's bar, for a handful of testers.

Diagnostics export:

- **None yet (chosen).** The current process's log misses crashed runs, and the author can read a device directly.
- **Export the current process's log through a share sheet.** Useful for a bug that doesn't crash, but it needs a screen, an `OSLogStore` reader and a decision on what goes in it.

### Where this diverges from the reference project

- **New ground.** The reference project has no logging, signposts or crash reporting, so nothing is reused.

## Consequences

- **Easier:** tracing a failed import or a migration from a device's log; filtering the app's lines in Console.app by subsystem and category; seeing each privacy choice in review.
- **Harder:** every interpolation carries a `privacy:` argument. Endpoint templates need the Strava client to know which endpoint a request is for, not just its path. Redaction can't be checked on the simulator, so it needs a device. Without an export, a tester's logs come only from a sysdiagnose.
- **Answered for earlier ADRs.** ADR-0011: details aren't logged as a whole, and an error is logged once where the adapter maps it. ADR-0013: build settings and `Info.plist` values are never passed to a logger.
- **Strava (#3)** adds `Logging.swift` to `BikeComponentsStrava` with its first code, logs each request at `info` with an endpoint template, and logs refreshes, rate limits and retry waits at `notice`. The first build that logs runs the device check.
- **Persistence** adds `Logging.swift` to `BikeComponentsPersistence` with its first code, and logs opening, migration stages, failed saves and reconciliation.
- **Agents.** `CLAUDE.md` summarizes these rules.
