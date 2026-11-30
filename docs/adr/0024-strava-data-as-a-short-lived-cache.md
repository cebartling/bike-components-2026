# 24. Strava data as a short-lived cache

- Status: Accepted
- Date: 2026-11-29

## Context

ADR-0022 publishes the app, so Strava's API Agreement and API Policy (both in force since June 1, 2026, strava.com/legal/api and /legal/api_policy, read 2026-11-29) bind it. Earlier ADRs were written before they were read:

- ADR-0007 keeps imported bikes and rides in the app's one SwiftData store, and ADR-0009 syncs that store to the user's private CloudKit database and reconciles duplicate bikes and rides.
- #4 makes every bike an import from Strava with a required, permanent gear ID, and ADR-0003 has `Bike` reject an empty one.
- ADR-0011's Strava tests use "scrubbed real-response fixture JSON".
- #3's answer for disconnecting was that imported data stays.

What the Policy says:

- **6.2 Cache and retention.** "You may not retain Strava Data in your cache for longer than seven (7) days. If your Developer Application checks for a resource … and that resource is no longer available from Strava, you must remove it from your cache immediately … Except for such limited caching, you may not store Strava Data."
- **6.3 Reflecting user deletions.** Strava Data the user deleted in Strava must stop being shown "expeditiously but in all cases within forty-eight (48) hours".
- **6.4 Retention limited to purpose.** Data is kept "only so long as necessary for the purpose for which it was originally obtained".
- **7.4 and 2.5 Deletion.** On the user's request, their revocation of the app's access, or the deletion of their Strava account, the app must delete "all Strava Data and all Personal Data derived from Strava Data" about them, within 30 days, and confirm the deletion to the user in writing.
- **2.1 Consent.** Before reading any data, the app discloses what it collects, how, how to withdraw consent, how to request deletion, and that a deletion was completed. 2.2 lets the user see what was collected. 2.4 asks for support contact details and links to the user's Strava account. 7.3 requires a privacy policy meeting the GDPR and UK GDPR.
- **5.3 No AI.** Strava Data may not be used "in connection with the development, training, evaluation, or operation of any AI Application", including "ingestion into a context window".

Other facts:

- **Rate limits are per application,** shared by every user: by default 100 read requests per 15 minutes and 1,000 per day.
- **Costs of a full read.** `GET /athlete` lists the bikes, `GET /gear/{id}` adds each bike's details, and `GET /athlete/activities` pages the rides (`per_page` defaults to 30; the maximum is reported as 200, to verify).
- **Nothing app-owned refers to a ride.** Components, installations and service records refer to a bike. Wear is a sum over the rides on a bike between dates.

The author chose the strict reading of the Policy over keeping the current design and asking Strava first.

## Decision

We will treat everything the app gets from Strava as a cache that is refreshed often, removed when Strava stops returning it, and deleted on disconnect. Data the user enters stays the app's own.

### Two kinds of data

- **Strava data:** everything read from Strava's API. That covers a bike's name, brand, model, frame type, distance and primary flag, and a ride's name, sport type, trainer flag, dates, distance, times and elevation, with their Strava IDs.
- **App data:** what the user enters: bikes as the app's own records, components, installations, service records and notes.

### The cache

- **Strava data lives only in a per-device cache,** never in the SwiftData store and never in CloudKit. The cache is one file in the app's Caches directory, excluded from device backups, owned by `BikeComponentsPersistence` (how Core reaches it: ADR-0025). It holds a format version. A file that doesn't decode, or has another version, is deleted and refilled by the next sync: the cache has no migrations.
- **A sync is a full refresh:** every bike (`GET /athlete`, then `GET /gear/{id}` for each) and every ride (all pages of `GET /athlete/activities`). Each cached item records the start time of the last completed sync that returned it. When a sync completes, every item it didn't return is removed at once (6.2, 6.3). An interrupted sync (a `429`, going offline, cancellation) keeps the pages it saved and resumes from where it stopped (#3). It removes nothing until it completes.
- **Shown for 48 hours, kept for 7 days.** Strava data from a sync that completed more than 48 hours ago isn't shown. Screens show that a sync is needed instead, and wear isn't shown, because a ride deleted in Strava since then could still be counted (6.3). Data older than 7 days is deleted (6.2). The purge runs at launch, when the app becomes active, and before each sync.
- **When a sync runs:** at launch and when the app becomes active, if the last completed sync is older than 24 hours, and whenever the user taps "Sync now". The 24 hours keep a daily user's data visible while spending about one full refresh per user per day. This replaces #3's "launch and foreground with a recent window" answer: a full refresh already re-reads every ride.
- **Nothing derived is stored.** Wear and mileage are computed from cached rides when a screen needs them. No app data copies a Strava value.

### The one Strava value kept in app data

- **An app bike keeps its Strava gear ID** in the synced store, as the link that its components and service records hang on. This is our reading of 6.4: the ID is kept only while that link is needed, and deleted on disconnect (below). Strava may read 6.2 more strictly. If it says so, the bike's identity changes in a new ADR.
- **A bike's gear ID is optional.** A bike with no gear ID is unlinked: it keeps its components and service records but shows no Strava details. A bike whose gear ID isn't in the cache, because this device hasn't synced or Strava no longer returns that bike, shows as not synced (#4's "not found in Strava" flag). It is never deleted automatically. Gear IDs stay unique among the bikes that have one (Core enforces it, ADR-0003).
- **No ride ID is kept** outside the cache.

### Disconnect and refused tokens

- **Disconnecting** revokes the authorization through the broker (ADR-0023), deletes this device's tokens and its cache, clears the gear ID of every bike (in the synced store, so every device unlinks), and then shows the user that their Strava data was deleted. Components, service records and notes stay on the unlinked bikes. This replaces #3's "data stays" answer: the app data stays, the Strava data goes. Reconnecting lets the user link each unlinked bike to a Strava bike again (#4 designs it).
- **Refused tokens** (`authorizationRejected`, ADR-0011) delete this device's cache at once and show a reconnect prompt that also offers to disconnect. Gear IDs stay. A device can't tell a revocation in Strava's settings from a refresh token another device rotated (ADR-0009), and clearing gear IDs would unlink bikes for every device.
- **Known gap.** If the user revokes access in Strava's settings and never opens the app again, nothing is deleted from that device, and gear IDs remain in their iCloud data, past 7.4's 30 days. Closing it needs deauthorization pushed to devices (ADR-0023's follow-up) or Strava's reading of 7.4 for data held on the user's own devices.

### Consent and the user's rights

- **Before the first connection,** a consent screen says which data is read (bikes and rides, the fields above), how (from Strava's API, kept on this device for at most 7 days), how to withdraw consent (disconnect in the app, or in Strava's settings) and how to have it deleted (disconnect), and links the privacy policy and support contact. It is shown again after a disconnect.
- **The app shows everything it collects** (2.2): bikes and rides have their screens. A link to the user's Strava account is in the connection settings (2.4).
- **A privacy policy** (7.3), hosted outside the app, exists before the first external TestFlight group (ADR-0022's follow-up). Its text says Strava may collect usage data about the app's API use (6.5).

### Agents and test data

- **Agents never read real Strava data** (5.3): not the author's API responses, not Strava's MCP connector, not real values pasted into an issue or a prompt. This amends ADR-0011's fixtures: they are built from the sample responses in Strava's API reference and invented values, never from real responses.

### Options considered

- **The strict reading (chosen).** Clear of 6.2 and 6.3 except for the gear ID link. It costs full refreshes against a shared rate limit, no Strava data on a device that hasn't connected, and wear hidden after 48 hours without a sync.
- **Keep ADR-0007 and ADR-0009 as accepted, and record the conflict as a risk.** Least work and the best offline experience. Rejected: Strava can revoke the application's API token for violations (API Agreement).
- **Ask Strava first.** Not chosen as the starting point, but the gear ID reading and the known gap are the questions to put to Strava.
- **Keep the cache in a second SwiftData store.** Queries and partial writes for free, but a schema and migrations for data that can always be fetched again. A file the next sync rewrites is simpler.
- **Store derived wear in app data.** It would survive the 7-day purge, but it is "Personal Data derived from Strava Data" that 7.4 makes us delete, and it would go stale when a ride changes in Strava.

## Consequences

- **ADR-0007 (amended):** the store holds app data only. No ride model, and the bike model has no Strava fields besides an optional gear ID. The one-import-at-a-time guard covers syncs, which now write the cache. Nothing is written yet, so no migration is affected.
- **ADR-0009 (amended):** CloudKit syncs app data only. Rides aren't reconciled (they aren't in the store). Bikes are still reconciled by gear ID. A device that never connects to Strava sees bikes without names and components without mileage. Each device that wants Strava data connects and syncs itself, which ADR-0009's per-device tokens already need.
- **ADR-0003 (amended):** `Bike`'s gear ID is optional, not "rejected when empty"; uniqueness holds among the bikes that have one. `RideRepository` is the cache of rides, not a store of imported rides. ADR-0025 names the ports.
- **#4:** bikes are still created only by linking a Strava bike, but a link can be cleared (disconnect) and made again (reconnect). Its field-ownership question gets one more case: an unlinked bike has no name unless the app keeps one of its own.
- **Rate limits.** A full refresh costs about `2 + bikes + ceil(rides / 200)` requests: about 20 for 5 bikes and 3,000 rides. At one a day per user, the default 1,000 daily reads serve about 50 daily users. Strava has to raise the limits before a public release (ADR-0022). Background refresh, and pacing syncs across the 15-minute window, are follow-ups once usage is known.
- **Experience:** offline for more than 48 hours, or not opened for a week, the app shows bikes and components but no rides or wear until a sync completes. Screens need a "sync needed" state.
- **ADR-0011 (amended):** fixtures come from Strava's documented samples and invented values. Each fixture test still asserts the optional fields it contains are read.
- **For Strava:** ask whether keeping a gear ID as a link is allowed under 6.2 and 6.4, and how 7.4 applies to data on a user's own devices and iCloud after a revocation made in Strava. An answer that differs from this ADR's reading gets a new ADR.
