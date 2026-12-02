# 26. App-owned bike name

- Status: Accepted
- Date: 2026-12-01

## Context

#4 asks who owns a bike's fields: if the user renames an imported bike in the app, does the next Strava sync overwrite it? Its options were "Strava always wins" (read-only in the app) or an app-only display name kept apart from Strava's.

ADR-0024 settles most of the question:

- A bike's name, brand, model, frame type, distance and primary flag are Strava data. They live only in the per-device cache, are shown only while the last completed sync is under 48 hours old, and are deleted after 7 days. "No app data copies a Strava value": the gear ID is the only Strava value in the synced store.
- So no sync writes a bike's fields into the store, and none can overwrite a value the user typed. #4's "update the Strava-sourced fields of imported bikes" happens by reading the cache.
- An unlinked bike (after a disconnect) shows no Strava details, and neither does a bike on a device that hasn't synced in 48 hours or never connected. ADR-0024 notes the consequence for #4: "an unlinked bike has no name unless the app keeps one of its own."

`Bike` holds `id` and an optional `gearID` so far. The SwiftData store's `SchemaV1` (#4) is written next. Once a version reaches a TestFlight build it is frozen (ADR-0007), and once it is deployed to CloudKit production no attribute can be renamed or deleted (ADR-0009). The name has to be decided before then.

## Decision

We will give each bike an optional name of its own, typed by the user. It is app data. Every other bike field stays Strava's.

- **`Bike.name: String?`** is app data in the synced store: an optional attribute, as CloudKit requires (ADR-0009). Leading and trailing whitespace is trimmed, and an empty name is stored as `nil`, as an empty gear ID is.
- **The user types it.** It is never filled with a Strava value, not even as an editable default: that would copy Strava data into app data (ADR-0024). A name field may show Strava's cached name as its placeholder prompt while that name is shown elsewhere, since a prompt isn't stored.
- **Set when a Strava bike is linked, or later on the bike's screen,** and cleared there. No sync, link, reconnect or disconnect changes it. A disconnect clears the gear ID and keeps the name.
- **The name shown** is a Core rule, a pure function of the bike, the cached snapshot and `now`: the bike's own name if it has one; else Strava's cached name, while ADR-0024 shows cached data and the gear ID is in the cache; else no name, as one of two cases, unlinked (no gear ID) or not synced. Views word those cases and the placeholders (ADR-0018, ADR-0019). Models never fall back to text of their own.
- **Reconciliation** (ADR-0009) keeps the winner's name. If the winner has none, it takes the name of the first loser that has one, in `BikeMerge`'s order (losers sorted by `UUID`), so every device picks the same name.
- **Every other field is Strava's:** brand, model, frame type, distance and primary flag are read from the cache only and aren't editable in the app. Whether the odometer is Strava's distance is a separate question in #4.
- **No uniqueness rule:** two bikes may share a name.

### Options considered

- **An optional app name (chosen).** Fits ADR-0024 as written. Until the user types a name, an unlinked or unsynced bike is nameless, and its components are told apart only by where they hang.
- **A required name, filled from Strava's when the bike is linked.** Every bike always has a name. Rejected: it stores a copy of a Strava value in app data, which ADR-0024 rules out, and Strava may read Policy 6.2 as forbidding it.
- **Strava's name only.** The smallest schema. Rejected: after a disconnect every bike is nameless, and the user can't fix it.
- **Keep the last Strava name seen as a fallback.** Rejected: a copy of Strava data, as above.

## Consequences

- **#4's step 2:** `Bike` gains `name`, and `SchemaV1`'s bike model gets an optional `name` attribute from the start, so no migration is needed for it.
- **`BikeMerge` and `BikeRepository.merge(_:)`** move the name as described above. `FakeBikeRepository` and the SwiftData store follow the same rule, checked by the shared `BikeRepositoryTests`.
- **#4's acceptance criterion** "imported bikes show Strava's current name … after a sync" holds for bikes without a name of their own. A bike the user named shows that name, and Strava's beside it where a screen has room (#4's screens decide).
- **The linking flow (#4's step 4)** offers the name field, empty, with Strava's name as the prompt. The user can skip it.
- **Disconnect** leaves named bikes recognizable. The confirmation may suggest naming bikes first; the screens decide.
- **Experience:** a user who never types a name sees Strava's names while synced and placeholders otherwise, the same as with Strava's name only.
- If Strava confirms that keeping a user-confirmed copy of the name is allowed (ADR-0024's open questions to Strava), a new ADR may fill the field from Strava's name.
