# 32. Renaming a bike writes its name alone

- Status: Accepted
- Date: 2026-12-04

## Context

#4's step 4.5 adds the bike screen, where the user renames a bike (ADR-0026). The step's plan left the save's shape to be decided there.

- **`BikeRepository.save(_:)` replaces a bike's gear ID and name** from a whole `Bike`. A screen's model holds a copy loaded when the screen appeared (ADR-0008), so saving a rename from that copy can write back a gear ID that has changed since: a link queued behind a sync (ADR-0025), a disconnect's `unlinkAll()`, or another device's link or rename arriving through CloudKit. `LinkStravaBike` has the same window the other way round, narrowed by reading the stored bike first (#4's step 4.2).
- **Every bike save runs ADR-0007's gear ID check.** Between a CloudKit import and the next reconciliation, two bikes can hold one gear ID, so the check can fail a save that doesn't change the gear ID at all. ADR-0009 says Core then reconciles and retries the save once. Reconciliation runs under `SyncModel`'s one-at-a-time guard (ADR-0009, ADR-0025), so a rename that reconciles would have to become `SyncModel` work. ADR-0031 keeps the bike screen's delete out of `SyncModel`.
- **Links don't retry.** Step 4.2 made `LinkStravaBike` throw `gearIDTaken` at once: reconciliation never frees a gear ID, so a retry can't succeed.
- **A save of a bike that is gone inserts nothing and reports it gone** (ADR-0031), and the bike screen shows a bike that no longer exists as such, not as an error (ADR-0014).

## Decision

We will rename a bike through a port method that writes the name alone.

- **The port:** `BikeRepository.rename(_ id: UUID, to name: String?) async throws(RepositoryError) -> BikeSaveOutcome`. In one store call it finds the bike by `UUID` and replaces its name, trimmed, with an empty name stored as `nil` (ADR-0026, through `Bike`'s initializer). It writes no gear ID, so a stale copy can't undo a link, and it runs no gear ID check. A bike that is gone returns `.gone` and nothing is inserted (ADR-0031). `FakeBikeRepository` and the SwiftData store implement it, checked by the shared `BikeRepositoryTests`.
- **Not `SyncModel` work.** The bike screen's model calls the port in its own intent, like ADR-0031's delete. The store's actor orders it against links, merges and `unlinkAll()`.
- **The screen:** a Rename action opens a system alert with a text field, whose prompt is Strava's cached name when one is shown (ADR-0026). The alert and its draft are view `@State`, like a confirmation dialog (ADR-0014). Saving an empty field removes the bike's own name. A failure shows an alert (ADR-0011).

### Options considered

- **A narrow port method (chosen).** No stale copy and no gear ID check to fail. One more port method.
- **Read the stored bike, then save it with the new name.** `LinkStravaBike`'s approach: it narrows the stale-copy window to the gap between two store calls but doesn't close it, and the save's gear ID check can still fail on a duplicate, which needs reconciliation under `SyncModel`'s guard and so makes a rename `SyncModel` work.
- **An inline name field saved on Return.** Rejected for the screen: leaving the screen without Return drops the edit.

## Consequences

- **ADR-0009 (amended):** its reconcile-and-retry of a bike save that fails the gear ID check has no caller. A link throws `gearIDTaken` at once, and a rename has no gear ID check. A later write that changes a gear ID decides whether it retries.
- **ADR-0007's gear ID check** runs on the writes that set a gear ID (`insert(_:)`, `save(_:)`), not on a rename.
- **ADR-0031's "a rename from a stale copy"** goes through `rename(_:to:)`; a bike that is gone is still reported gone and never re-created.
- **`save(_:)` is used only by `LinkStravaBike`.**
- A duplicate renamed before reconciliation keeps its name only if it wins the merge or the winner has no name (ADR-0026's `keptName(in:)`).
