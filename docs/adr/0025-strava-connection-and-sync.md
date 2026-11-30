# 25. Strava connection and sync

- Status: Accepted
- Date: 2026-11-29

## Context

#3 connects a user's Strava account and keeps their bikes and rides current. Accepted ADRs have settled most of how: the token broker and its contract (ADR-0023, with the broker's own ADR-0002), Strava data as a per-device cache refreshed in full (ADR-0024), the HTTP seam, typed errors and retries (ADR-0011), app-wide models and the launch (ADR-0008, ADR-0010), concurrency (ADR-0005) and logging (ADR-0016). They leave these to #3:

- The connection port's name and shape, and what the view hands it from the web authentication session (ADR-0003, ADR-0008).
- The shapes of `BikeSource` and `RideSource`, and how a sync saves as it goes and resumes without fetching again what it already has (ADR-0003, ADR-0005).
- The one-at-a-time guard shared by syncs and reconciliation (ADR-0007, ADR-0009).
- What sync progress reports, so screens reload (ADR-0008), and where per-device sync state lives (ADR-0009, now the cache: ADR-0024).
- Whether a sync waits out a rate limit, and whether it paces requests (ADR-0011).
- What a rejected token does to the stored tokens, and the statuses Strava's token endpoint answers a bad refresh with (ADR-0011).
- How `start_date_local` is read (ADR-0011, ADR-0018), the sport-type filter (#3: all cycling types, keeping `sport_type` and the trainer flag), and which scope `GET /athlete`'s `bikes` needs (ADR-0023).
- The Strava adapter's configuration check and its error (ADR-0013).

Forces at play:

- **Strava's API (developers.strava.com, checked 2026-11-29).**
  - `GET /athlete` returns the athlete with `bikes`, a list of `SummaryGear` (`id`, `primary`, `name`, `distance` in meters). `GET /gear/{id}` adds `brand_name`, `model_name`, `frame_type` (an integer) and `description`. Neither documents a `retired` field.
  - `GET /athlete/activities` takes `before` and `after` (epoch seconds), `page` and `per_page` (default 30). It returns `SummaryActivity` values with `id`, `name`, `sport_type`, `type`, `trainer`, `gear_id` (nullable), `start_date` (UTC), `start_date_local` (local wall time written with a wrong `Z`), `timezone` (for example `"(GMT-08:00) America/Los_Angeles"`), `distance` (meters), `moving_time` and `elapsed_time` (seconds) and `total_elevation_gain` (meters). The maximum `per_page` is widely reported as 200 but not documented. Two more things the cursor below relies on are undocumented and unverified: that a request with only `before` returns activities newest first, and that `before` compares against `start_date` (UTC), not local wall time. If `before` compared local time, an athlete east of UTC could have rides skipped between pages, and then removed when the sync completes.
  - Cycling sport types: `Ride`, `MountainBikeRide`, `GravelRide`, `EBikeRide`, `EMountainBikeRide`, `VirtualRide`, `Velomobile`, `Handcycle`.
  - The authorize redirect carries `code`, `scope` (the scopes the user accepted, which can be fewer than requested) and `state`, or `error=access_denied`.
  - What a refused refresh returns isn't documented; the broker passes Strava's `4xx` through (ADR-0023).
- **Page numbers drift.** A ride saved in Strava during a sync shifts every later page by one, so page `n + 1` repeats one ride and, worse, a ride can slip between pages unseen. A completed sync removes what it didn't see (ADR-0024), so an unseen ride would vanish from the cache until the next sync.
- **The rate limit is shared** by every user of the app: by default 100 reads per 15 minutes and 1,000 a day (ADR-0022). A full sync of 5 bikes and 3,000 rides costs about 22 requests at 200 rides a page (ADR-0024).
- **iOS.** SwiftUI's `webAuthenticationSession` environment value runs `ASWebAuthenticationSession` and returns the callback URL, or throws `ASWebAuthenticationSessionError.canceledLogin` when the user closes the sheet. Only a view can reach it (ADR-0008). The Keychain's `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` items are readable after the first unlock, aren't synchronized and don't move to another device.
- **Reference project.** investment-simulator-2026's `HTTPTransport` has only `get(_:)`. ADR-0011 already widened it to `send(_:)`. Its `KeychainCredentialStore` keeps one string per generic-password item, with update-then-add writes.

## Decision

We will connect through a Core port that the Strava adapter implements over the broker, and sync with one Core use case that pages rides by a `before` cursor into the cache. All syncing and reconciliation runs through one app-wide model that serializes the work.

### Modules

- **`BikeComponentsStrava`** (new): the connection, the token store, the broker client, the Strava API client and the `BikeSource` and `RideSource` implementations.
- **`BikeComponentsPersistence`** (new): ADR-0024's cache file behind the `StravaCache` port. The SwiftData store joins it when the first app data is written (#4).
- Both depend only on Core, and only the composition root imports them (ADR-0004).

### Core ports and types

Every type below is a `Sendable` value type in `BikeComponentsCore`. Distances are `Measurement<UnitLength>` and durations are `Duration` (ADR-0018). Every method is `async`, and every one that can fail throws a typed error (ADR-0011).

- **`SourceConnection`** (the connection port ADR-0003 asks for), implemented by the Strava adapter:
  - `func authorizationRequest() async -> AuthorizationRequest`: a new request each time, with `url` (the broker's `/v1/bike-components/authorize?state=…`), `callbackHost`, `callbackPath` and `state` (32 random bytes, base64url, made by the adapter).
  - `func connect(callback: URL, request: AuthorizationRequest) async throws(SourceError)`: checks that `state` matches, reads `code` and `scope`, exchanges the code through the broker and saves the tokens.
  - `func revoke() async throws(SourceError)`: revokes the authorization through the broker, keeping the tokens (disconnect deletes them last, below). It sends the stored refresh token, which stays valid until it is rotated: Strava revokes an access token with its refresh token and the other way round, while a stale access token would get a `200` that deauthorizes nothing. It reads the Keychain item directly, whether or not it is `rejected`.
  - `func deleteTokens() async throws(SourceError)`: deletes the Keychain item. Deleting a missing item succeeds, so a retried disconnect can run it again.
  - `func status() async -> ConnectionStatus`: `.notConnected`, `.connected` or `.needsReconnect` (the stored tokens were refused).
- **`BikeSource`:** `func bikes() async throws(SourceError) -> [StravaBike]`. It calls `GET /athlete`, then `GET /gear/{id}` for each bike. `StravaBike` holds `gearID`, `name`, `brand`, `model`, `frameTypeCode` (Strava's integer; #4 decides its words), `description`, `distance` and `isPrimary`.
- **`RideSource`:** `func activities(before: Date?, pageSize: Int) async throws(SourceError) -> [StravaActivity]`. One page of every sport type, newest first, strictly before `before` (or from the newest when `nil`). `StravaActivity` holds `id` (Strava's integer as an opaque `String`, like gear IDs), `name`, `sportType` (`String?`), `isTrainer`, `gearID`, `start`, `timeZoneIdentifier`, `distance`, `movingTime`, `elapsedTime` and `elevationGain`.
- **`StravaCache`** (replaces ADR-0003's `RideRepository`, which ADR-0024 made a cache), implemented by `BikeComponentsPersistence`:
  - `load() -> StravaSnapshot`: the cached bikes and rides, each with the start of the last sync that saw it, plus the per-device sync state.
  - `saveBikes(_:seenBy:)`, then `saveRides(_:seenBy:resumeBefore:)`. Each page's rides and its resume point are one write.
  - `completeSync(startedAt:)`: removes everything this sync didn't see, records `startedAt` as the last completed sync, and clears the resume point.
  - `purge(olderThan:)` (ADR-0024's 7 days) and `deleteAll()`.

  Its methods throw `RepositoryError` (ADR-0011).
- **`SyncState`,** kept in the cache (per device: ADR-0024): `lastCompletedSync: Date?`, and `inProgress: (startedAt: Date, resumeBefore: Date?)?`.

### Sync (Core)

- **`SyncStrava`,** a `Sendable` struct over `BikeSource`, `RideSource` and `StravaCache`, with `func run(now: Date, progress: …) async throws(SyncError) -> SyncOutcome`. #4 adds `BikeRepository` to it together with step 2: no port is added before Core needs it (ADR-0003). In order:
  1. Purge data older than 7 days.
  2. Reconcile bikes (ADR-0009). Added by #4, with the persistence store.
  3. Resume the interrupted sync if it started less than 24 hours ago. Otherwise start a new one with `startedAt = now`.
  4. On a new sync, save the bikes with `seenBy: startedAt`.
  5. Page rides from the resume point with `pageSize` 200. After each page, keep the cycling activities (below), save them with the next resume point, and report progress. Then check for cancellation before the next page.
  6. When a page is empty, or holds no activity that starts before the previous page's oldest start, call `completeSync(startedAt:)`. A page shorter than the page size doesn't end the sync: if Strava caps `per_page` below 200, a short page isn't the last one, and completing on it would remove every older ride. This costs one more request at the end.
- **The cursor is `before`, not `page`.** The next `before` is one second after the oldest start on the page. So a ride saved during the sync can't shift a page, and a ride sharing that second is fetched twice, which the upsert by activity ID absorbs. The overlap is why a page holding only the previous page's last second is the end. The cursor and the end test use every activity on the page, before the cycling filter, so a page with no rides still moves the cursor. Both are computed in Core and tested there, including a page with no cycling activity, a capped short page, and an overlap-only last page. A page that isn't sorted newest first, or holds an activity at or after its `before`, stops the sync with `.source(.unreadableResponse(detail:))` before anything is saved, rather than trusting an order Strava doesn't document.
- **Cycling filter:** an activity is a ride when its `sportType` is one of the eight cycling types above. An activity with no `sportType` is not a ride. `sportType` and `isTrainer` are kept for later wear rules (#3: trainer rides wear drivetrains, not tyres). Rides with no `gearID` are kept, shown as unassigned (#3).
- **`SyncError`:** `.source(SourceError)`, `.repository(RepositoryError)` and `.cancelled` (the between-pages check). A `cancelled` from a port is passed on inside `.source`, and models treat both as no error (ADR-0011).
- **`SyncOutcome`:** `.completed(at:)`, or `.paused(SourceError)` when a sync stops with its progress saved and can resume. A paused sync's next run resumes it. Per case:
  - **Paused** (resumable, progress kept): `rateLimited`, `offline` and `unavailable`.
  - **Thrown** as `.source`: `notConnected`, `authorizationRejected` and `unreadableResponse`. The first two need the user; an unreadable page would fail again. `cancelled` is thrown as `.cancelled`, and `RepositoryError` as `.repository`.
  - `invalidCallback` and `missingScopes` come only from `connect`, never from a sync.
- **What is shown, and when.** Cached bikes, rides and wear are shown only while `lastCompletedSync` is less than 48 hours old, whatever each item's `seenBy`. Wear is never computed from a half-refreshed mix (ADR-0024's rule against wear that could still count a ride deleted in Strava). Each item's `seenBy` (the start of the latest sync, completed or still running, that saved it) is used only by `completeSync`, to remove what a sync didn't see, and by `purge`, to drop what no sync has seen for 7 days. This refines ADR-0024's wording, which stamps items with the last *completed* sync: an interrupted sync's pages carry its own start. A Core rule decides it, and it is tested there.
- **Refused tokens:** on `authorizationRejected`, `SyncStrava` deletes this device's cache (`StravaCache.deleteAll()`) before it throws (ADR-0024), so the rule lives and is tested in Core.
- **`SyncPolicy`,** pure functions in Core, holds the timing rules, so `SyncModel` only applies its answers and sleeps (ADR-0012: anything with a rule goes in Core):
  - `decide(trigger:status:state:pausedUntil:now:)` answers `.none`, `.sync`, `.resume` or `.showReset(Date)`. The trigger is `.becameActive` or `.syncNow`. It encodes the trigger rules below: the 24-hour staleness, resuming after a reset, and syncing only when `.connected`.
  - `afterRateLimit(resetsAt:now:)` answers `.wait(until:)` for a reset at most 15 minutes away, else `.pause(resumesAfter:)`.
  - The 24-hour resume window of step 3 is a `SyncPolicy` rule too, used by `SyncStrava`.
- **Progress:** an `async` closure the use case calls after each saved page, with the number of rides saved so far. Strava gives no total, so progress is a count, not a fraction.

### The app-wide sync model

- **`SyncModel`** (`BikeComponentsUI`, built by `start`, kept in `AppModels`, ADR-0010) is the one-at-a-time guard ADR-0007 and ADR-0009 ask for.
  - Syncs, reconciliations (ADR-0009's remote-change model hands them to it) and later bike linking (#4) and disconnecting all run as its work.
  - One piece of work runs at a time, in a task the model keeps (ADR-0008's app-wide exception, with a comment).
  - A request that arrives while work runs is remembered, and requests of the same kind combine into one run after the current work ends.
  - **Pending kinds run in a fixed order:** disconnect, then reconciliation, then bike linking, then sync.
  - **A disconnect jumps the queue.** It cancels a running sync or rate-limit wait, which stops between pages with its progress saved (and is about to be deleted anyway), drops pending syncs, and runs next. A reconciliation or link already running finishes first: each is one short port call and save (ADR-0009). Sync and connect requests that arrive during a disconnect are dropped, because they would run with no tokens or refill the cache being deleted.
  - **Request methods are `async`.** Each returns when the run it was combined into finishes, with that run's outcome, so callers can act on it as ADR-0008 asks. The disconnect sheet shows its confirmation; the remote-change model increments its counter after its reconciliation. A request that was dropped returns that it was dropped.
- **State it exposes:** `activity` (`.idle`, `.syncing(ridesSaved:)`, `.waiting(until:)`, or `.paused(SourceError, resumesAfter: Date?)`, which keeps a paused outcome and a daily limit's reset time), `lastCompletedSync`, `failure` (the last `SyncError`, mapped by its screen, cleared by the next success) and `savedChanges`. `savedChanges` is a counter incremented after every saved page and every completed sync, which screens use with `.task(id:)` (ADR-0008).
- **Triggers** (ADR-0024), decided by `SyncPolicy.decide`:
  - `appBecameActive()` is called by the root view at launch and when `scenePhase` becomes `.active`. It purges, and reconciles bikes whether or not a sync is due (ADR-0009; with #4). Then it syncs when the last completed sync is older than 24 hours, or resumes when a sync is paused or in progress and any `resumesAfter` has passed.
  - `syncNow()` syncs, or resumes a paused sync, at once. The exception is a known reset still ahead: then it shows the reset time without a request.
  - Only `.connected` syncs. `.notConnected` and `.needsReconnect` never do.
- **Rate limits,** decided by `SyncPolicy.afterRateLimit`:
  - On `rateLimited(resetsAt:)` with a reset at most 15 minutes away, the model waits with the injected `sleep` (ADR-0011), in `.waiting(until:)`, then resumes. The wait is cancellable, and cancelled when the app leaves the foreground.
  - A later reset (the daily limit) pauses the sync with its progress saved, in `.paused(_, resumesAfter:)`, and shows when it can resume. The first trigger after the reset resumes it, even when the last completed sync is less than 24 hours old.
  - No pacing ahead of the limit. A `429` already sends a sync into the wait above, so a hit limit costs time, not data. The limit is shared by every user, though: a handful of first backfills at once will hit it. Revisit pacing when Strava raises the limits (ADR-0022), or when usage shows repeated waits (ADR-0024).
- **Refused tokens:** on `authorizationRejected` (the cache already deleted by `SyncStrava`), the model shows the reconnect prompt (ADR-0024).

### Connecting and disconnecting

- **Connect is a sheet** presented by the connection settings screen (ADR-0014). It shows ADR-0024's consent text and a Connect button.
  - The button's action asks the model for an `AuthorizationRequest`. The view runs `webAuthenticationSession.authenticate(using: request.url, callback: .https(host: request.callbackHost, path: request.callbackPath), preferredBrowserSession: .ephemeral, additionalHeaderFields: [:])`.
  - The view hands the model `ConnectResult`: `.callback(URL)`, `.cancelled` (for `canceledLogin`), or `.failed(detail:)` (another error's code by name). `ConnectResult` is a `Presentation/` enum, so the model never sees AuthenticationServices (ADR-0008).
  - The model calls `connect`, and on success asks `SyncModel` to sync.
  - `.ephemeral` shares no cookies with Safari, so every connect asks the user to sign in to Strava on the web page.
- **What `connect` refuses:**
  - A callback whose `state` doesn't match, or that has no `code`: a new `SourceError.invalidCallback`.
  - `error=access_denied`: `cancelled`, which isn't shown as an error (the user chose).
  - A `scope` without `profile:read_all` and `activity:read_all`: a new `SourceError.missingScopes`. Its wording says to connect again and leave both boxes checked. The exchanged tokens are dropped unsaved, not revoked: a revoke invalidates every token the app holds for the athlete (ADR-0023), so it would also disconnect their other devices. The narrower authorization stays in Strava until the user reconnects or removes the app there, which the wording mentions.
  - Strava may skip its prompt on the next connect (`approval_prompt=auto`, already authorized) and grant the same narrower scopes again, so the user can't fix it. Check 6 (below) covers that. If it happens, the broker's `/authorize` gains an optional `prompt=force` query, a backward-compatible `v1` addition, which the app sends after `missingScopes`.
- **Disconnect** runs as `SyncModel` work, through a `DisconnectStrava` use case:
  1. `SourceConnection.revoke()`.
  2. `StravaCache.deleteAll()`.
  3. Clear every bike's gear ID (ADR-0024; the repository method arrives with #4).
  4. `SourceConnection.deleteTokens()`, last.
  5. Report that the data was deleted.

  Every step can be run again. A failure in steps 2 to 4 (a `RepositoryError` or a Keychain error) stops the disconnect with the tokens still stored, so the app stays connected and Disconnect stays available. The user sees that the deletion didn't finish and can try again. No confirmation is shown until every step has succeeded. If the revoke fails (`offline`, `unavailable`), the local deletion still happens, the tokens included. The confirmation then says that Strava couldn't be reached and links to Strava's settings to remove the app there. The user's deletion request is honored on the device either way. Strava answers a revoke `200` even for a token it doesn't know, so a successful revoke isn't proof either: every confirmation links to Strava's settings, and check 5 (below) confirms the revoke on a device.

### The token store

- **One Keychain item** holds the tokens as one JSON value: `accessToken`, `refreshToken`, `expiresAt`, `scopes` and `rejected`. It is a generic password with service `com.pintailconsultingllc.BikeComponents.strava` and account `tokens`. It is `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and not synchronizable (ADR-0009). Writes update the item, or add it when it doesn't exist, so a rotated refresh token and its access token are saved together (#3).
- **The token actor** (`TokenStore`) owns the item through an internal `TokenKeychain` protocol (Security calls in the real one; an in-memory fake in the adapter's tests, ADR-0012). It follows ADR-0011:
  - It refreshes when the token expires within an hour, through the broker's `/refresh`, in a stored task its callers' cancellation doesn't reach. It saves the rotated tokens before any caller gets them.
  - `tokenAfterUnauthorized(_:)` refreshes only if the failed token is still the stored one.
  - **A Keychain write that fails after a successful refresh** would leave only the old refresh token, which Strava has already invalidated. So the actor keeps the new tokens in memory and hands them to every waiting caller, retries the write on each later access until it succeeds, and logs the failure once at `error` with the `OSStatus` name (ADR-0016). If the app quits before a write succeeds, the next refresh is refused, and the user reconnects. Every other Keychain failure (read, add, delete) maps to `unavailable(detail:)` naming the operation and the `OSStatus` (ADR-0011).
- **A refused refresh** (the broker's `provider_rejected` with a `4xx` other than `429` from `/refresh`, or Strava's API answering `401` after a refresh and retry) sets `rejected` in the item and throws `authorizationRejected`. `status()` then answers `.needsReconnect`. The tokens stay, so a disconnect can still try to revoke them. A new connection replaces the item. Other failures leave the item as it was (ADR-0011).
- **Reading the tokens:** no item is `notConnected`. A `rejected` item is `authorizationRejected` without a request, for every request except the revoke, which reads the item itself.

### Requests and mapping

- **Hosts:** API requests go to `https://www.strava.com/api/v3` with the bearer token. Token requests go to `https://<TOKEN_BROKER_HOST>/v1/bike-components/…`. Both go through one `HTTPTransport` and one client (ADR-0011).
- **Endpoint templates** for logs and `detail` (ADR-0016): `GET /athlete`, `GET /gear/{id}`, `GET /athlete/activities`, `POST /v1/bike-components/token`, `POST /v1/bike-components/refresh` and `POST /v1/bike-components/revoke`. Queries are never logged.
- **The broker's answers map by their `error` code, then their status** (the broker's ADR-0002). The broker's own `4xx` share statuses with Strava's passed-through refusals, so the status alone can't tell them apart, and only Strava's refusals may reject tokens. Each row has a test:

  | Broker answer | Case |
  | --- | --- |
  | `provider_rejected` with `429` | `rateLimited(resetsAt:)` at the next quarter hour (no usage headers reach the app: ADR-0011's rule without them) |
  | `provider_rejected` with another `4xx`, from `/refresh` | `authorizationRejected`, which sets `rejected` (below) |
  | `provider_rejected` with another `4xx`, from `/token` | `authorizationRejected`, with nothing saved (Strava refused the code) |
  | `rate_limited` (`429`) | `rateLimited(resetsAt:)` at `now` plus its `Retry-After` |
  | `provider_unavailable` (`502`) | `unavailable(detail:)`, never retried (the broker's routes are `POST`s) |
  | `bad_request`, `not_found`, `method_not_allowed`, `payload_too_large`, `app_not_configured`, or a body with no known `error` | `unavailable(detail:)` naming the status and the code. Never sets `rejected`, so a broker misdeploy or a client bug can't mark every device's tokens refused. |

  Revoke's answers are under "Connecting and disconnecting".
- **Dates:** `start_date` decodes as `Date` (`.iso8601`). `start_date_local` isn't decoded at all. `timezone` is read for the IANA identifier after its closing parenthesis, kept only if `TimeZone(identifier:)` accepts it. A ride's start is shown in its own time zone, falling back to the environment's.
- **Distances and durations:** meters to `Measurement<UnitLength>` (`.meters`), seconds to `Duration.seconds` (ADR-0018).
- **DTOs** follow ADR-0011: explicit `CodingKeys`, optional only where Strava omits or nulls a field. `gear_id`, `timezone`, `brand_name`, `model_name`, `frame_type` and `description` are optional. So is `sport_type`, so a missing one skips the activity instead of failing its page.
- **Fixtures** are built from the sample responses on Strava's reference pages, with invented values (ADR-0024).

### Configuration

- **`StravaConfiguration(brokerHost:)`** is `public` and throws `StravaConfigurationError.brokerHostEmpty` (typed throws, `CustomStringConvertible`) for an empty or whitespace-only host. The composition root reads `TokenBrokerHost` from `Info.plist` (set to `$(TOKEN_BROKER_HOST)`) and passes it on. A failed check fails the launch (ADR-0013), and `README.md` maps the error to the setting.
- **`TOKEN_BROKER_HOST`** stays empty in `Config/BikeComponents.xcconfig` until the broker is deployed. The launch fails with that error until then. CI never launches the app, so it isn't affected. To run the app before then, for example for ADR-0019's checks of the connect sheet and sync status, a developer sets a placeholder in `Config/Secrets.xcconfig`, such as `TOKEN_BROKER_HOST = broker.invalid` (`.invalid` never resolves). The launch then succeeds and Connect fails with `unavailable`. `README.md` says so.

### Checks before the first TestFlight build

The author runs these by hand on a device, against the deployed broker, without an agent reading the data:

1. Connecting with the requested scopes lists the bikes from `GET /athlete`. If it doesn't, the scopes change in the broker and here.
2. `per_page=200` returns 200 activities on a long history.
3. A refused refresh (after revoking access in Strava's settings) shows the reconnect prompt. Note which status the broker passed on.
4. A second device's connection keeps the first device's tokens working (ADR-0009's assumption).
5. After a disconnect, including one made when the access token had expired, the app no longer appears in Strava's authorized apps.
6. After a connection refused for missing scopes, the next connect shows Strava's prompt with the boxes to check.
7. On a history that includes rides recorded in a time zone ahead of UTC, a full sync's cycling ride count matches the count Strava shows. This checks that pages come newest first and that `before` compares `start_date`.

If one fails, this ADR is revisited.

### Options considered

Paging:

- **A `before` cursor (chosen).** Stable while new rides arrive, and the resume point is one date.
- **Page numbers.** Simplest, but rides saved during a sync shift pages, and a ride that slips through would be removed when the sync completes.

The guard:

- **One app-wide main-actor model serializing work (chosen).** Main-actor state needs no locks, and ADR-0008 already puts long-lived work in app-wide models.
- **An actor in Core.** Core has no actors (ADR-0005).
- **A lock inside the persistence adapter.** It would serialize writes, not the read, decide and write sequences that reconciliation and imports need.

Rate limits:

- **Wait out a reset within 15 minutes; pause for a daily one (chosen).** A first backfill that hits the 15-minute limit finishes on its own.
- **Always stop and report.** Simpler, but the user would retry by hand every 15 minutes.
- **Pace requests ahead of the limit.** The limit is shared by every user, so one device can't pace for all of them. The wait already absorbs a hit limit.

`start_date_local`:

- **Not decoded; the ride's `timezone` instead (chosen).** One instant (`start_date`) plus a time zone shows the local time without a second, wrong-`Z` date.
- **Decode it as local date components.** Another value to keep, for what the time zone already gives.

Refused tokens:

- **Mark the item rejected (chosen).** The state survives relaunch, and a disconnect can still try to revoke.
- **Delete the tokens.** Then `notConnected` can't be told from "was connected and refused", and nothing is left to revoke.

## Consequences

- **Easier:** every Strava call, retry and token rule lives in one adapter behind four Core ports. The sync is one Core use case, tested over fakes, including its cursor, filter, resume and removal rules.
- **Harder:** every write that touches bikes, syncs or the cache goes through `SyncModel`, so a feature that skips it can break the one-at-a-time rule. Review checks it.
- **ADR-0003 (amended):** `StravaCache` replaces `RideRepository`. The connection port is `SourceConnection`.
- **ADR-0011:** `SourceError` gains `invalidCallback` and `missingScopes` (adding cases needs no ADR). The broker's statuses map as above.
- **ADR-0014:** connect is a sheet. Its result comes from the web authentication session, not a URL the app opens.
- **ADR-0019:** the connect sheet, the reconnect prompt and the sync status are screens, and get its checklist.
- **#4** builds on this: the persistence store, linking bikes, bike reconciliation, `frameTypeCode`'s words, and the repository method that clears gear IDs.
- **Follow-ups:** background refresh (`BGAppRefreshTask`) once usage is known, and the Strava app hand-off (ADR-0023).
