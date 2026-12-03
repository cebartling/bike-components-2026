# 30. Retired bikes are listed Strava bikes

- Status: Accepted
- Date: 2026-12-02

## Context

#4 asks whether `GET /athlete` includes retired bikes, and whether they can be imported for history. #3 asks the same question.

- **Strava's API reference (checked 2026-12-02)** doesn't say. Its `SummaryGear` (`id`, `resource_state`, `primary`, `name`, `distance`) and `DetailedGear` (adding `brand_name`, `model_name`, `frame_type`, `description`) have no `retired` field, and neither `GET /athlete` nor `GET /gear/{id}` mentions retirement. Third-party reports suggested `GET /athlete` leaves retired bikes out (StatsHunters tells its users to un-retire gear before logging in again), and some client libraries model an undocumented `retired` flag.
- **Observed (2026-12-02):** the author's account has a retired bike, and it appears on the app's Strava screen after a sync. That screen shows the bikes `GET /athlete` returned, so `GET /athlete` lists retired bikes. This is one account on one day, against undocumented behavior. No agent read the data (ADR-0024).
- **Rides keep their bike.** A sync caches every cycling activity with its `gear_id`, whether or not the bike list holds that gear (ADR-0025). Wear is computed from cached rides (ADR-0024).
- **A completed sync removes the bikes it didn't see** (ADR-0024). A linked bike that leaves the list, for example because it was deleted in Strava, drops out of the cache at the next sync. ADR-0026's name shown then falls back to "not synced", which is wrong for a device that synced an hour ago, and ADR-0029's odometer has nothing to show.

## Decision

We will treat a retired bike like any other bike in `GET /athlete`, with no rule of its own. We will add one case for a linked bike that isn't in Strava's bike list.

- **Retired bikes are cached bikes.** They are cached, shown and linkable like the athlete's other bikes. The app doesn't read or show whether a bike is retired: no `retired` field is documented, and agents can't look at a real response to learn its name.
- **The link list** (#4's step 4) offers the cached bikes not linked yet, and nothing else. A gear ID found only on rides isn't offered.
- **A third no-name case.** ADR-0026's name shown, and ADR-0029's odometer through the same lookup, gain a case beside unlinked and not synced. If the cache's data is shown (`SyncPolicy.showsCachedData`) but the gear ID isn't among the cached bikes, the bike is **not in Strava's bike list**. "Not synced" keeps its meaning: no cached data is shown. Views word the new case. Such a bike has no odometer, and its wear still comes from any cached rides that carry its gear ID.
- **Nothing else changes:** `BikeSource`, the sync's requests and order, the cache's format and the store's schema stay as they are.

### Options considered

- **Retired bikes are ordinary listed bikes (chosen).** Needs no rule, since Strava lists them. Rests on an observation, not on documentation.
- **Also link gear IDs found only on rides.** Offer a gear ID that rides carry but the bike list lacks, with the user typing its name. It needs no extra requests, and it would survive Strava ceasing to list retired bikes. Rejected: with retired bikes listed, it only covers gear missing for some other reason, such as a deleted bike whose rides kept its gear ID, which nobody has seen. It would add a Core rule and a second kind of link entry for that.
- **Request `GET /gear/{id}` for each gear ID missing from the list.** Rejected: one more request per such bike on every sync against the shared rate limit (ADR-0025), on undocumented behavior, for the same unseen case.

## Consequences

- **#4's step 4** (`1k5.7`) links retired bikes the same way as active ones. The user tells them apart by name: neither the app nor the link list marks a bike retired.
- **Core:** ADR-0026's lookup (not written yet) gains the "not in Strava's bike list" case. ADR-0029's odometer follows through it. It is tested in Core against a snapshot, and the catalog gains its wording (ADR-0018).
- **#4's requirement** "if an imported bike no longer appears in `GET /athlete`, flag it as not found in Strava; never delete it" holds: the bike stays, and its screen says it isn't in Strava's bike list.
- **If Strava stops listing retired bikes,** a retired bike that is linked shows as not in Strava's bike list and keeps the wear from its rides. A retired bike that isn't linked yet can't be linked. A new ADR then decides whether to link gear IDs found on rides, the option rejected above.
- **The open question** in #4 and #3 is answered.
