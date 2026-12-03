# 29. Odometer is Strava's bike distance

- Status: Accepted
- Date: 2026-12-02

## Context

#4 asks whether a bike's odometer is Strava's lifetime `distance` or the distance of the rides imported into the app. It expected the two to differ when rides predate the import or aren't imported (other sport types).

Later decisions narrow the question:

- **The cache holds the whole history.** A sync is a full refresh that reads every page of `GET /athlete/activities` (ADR-0024, ADR-0025), so the cached rides go back to the athlete's first activity, not to when a bike was linked. "Rides that predate the import" no longer exist.
- **The cache keeps cycling activities only.** `SyncStrava` drops an activity with no `sport_type` or one outside its cycling list, even if it carries the bike's `gear_id`. Strava doesn't document whether such an activity can keep a bike, or how it totals a bike's `distance` (lag after an edit, deleted activities, rounding). Each of these can make Strava's `distance` differ from the sum of the cached rides.
- **Wear doesn't depend on it.** Component wear and mileage come from the cached rides inside each installation's window (ADR-0024), whatever the bike's odometer shows. The odometer is a number on the bike's screens only.
- **Nothing derived is stored** (ADR-0024), and every Strava value is shown only while the last completed sync is under 48 hours old. Both options follow those rules.
- ADR-0026 made a bike's distance one of the fields that stay Strava's, read from the cache, and left the odometer to this question. The Strava screen already shows each cached bike's `distance`.

## Decision

We will show Strava's `distance` from the cached `StravaBike` as a bike's odometer.

- **The value** is the linked bike's `StravaBike.distance` in the cached snapshot, shown under the same rule as ADR-0026's Strava name: while `SyncPolicy.showsCachedData` holds and the gear ID is in the cache. Otherwise the bike has no odometer, as one of the same two cases, unlinked or not synced, which views word.
- **Not stored, not editable.** No app data copies it (ADR-0024), and the app has no odometer of its own and no starting-distance field.
- **No sum of rides as an odometer.** The app computes ride distance only where a rule needs it, such as wear. It doesn't add a second total for the bike.
- **Formatted** with ADR-0018's `DistanceFormat` helper in the environment's locale. Each screen passes its precision.

### Options considered

- **Strava's `distance` (chosen).** Matches the number the user sees in Strava, and needs no new rule. A bike's odometer and the totals of its components may not add up.
- **The sum of the bike's cached cycling rides.** Agrees with wear, since both use the same rides and filter. Rejected: it adds a Core rule to say a number Strava already gives, and it can differ from Strava's with no visible reason.
- **Both.** Rejected: two distances for one bike, where the second helps only to debug a mismatch nobody has seen yet.

## Consequences

- **#4's bike screens** (its step 4) show the odometer beside Strava's name. ADR-0026's Core rule for the name shown (not written yet) finds the bike's cached `StravaBike`, or says why there is none (unlinked or not synced). The name and the odometer both read from that one lookup in Core, so the odometer adds no rule of its own and no model repeats the lookup.
- **#4's acceptance criterion** "imported bikes show Strava's current … distance after a sync" holds as written.
- **A mismatch** between a bike's odometer and the rides the app counts is expected and isn't an error. If it turns out to confuse in use, a new ADR can add the ride total.
- **#4's open question** on the odometer is answered.
