# 31. Deleting a bike

- Status: Accepted
- Date: 2026-12-03

## Context

#4 asks whether the user can delete an imported bike from the app, with its components and history, and whether it can be imported again later.

- **Bikes are the app's records.** Since ADR-0024 a bike is app data in the synced store with an optional Strava gear ID. "Importing" a bike is linking: ADR-0030's link list offers the cached Strava bikes that no bike is linked to yet. A bike's name is its own (ADR-0026). Strava's name, its odometer (ADR-0029) and its rides live only in the per-device cache, read by gear ID.
- **Deletes are permanent and reach every device** (ADR-0009). There is no undo and no independent copy: a restored device backup syncs with iCloud again, so it can't be relied on to bring a deleted bike back. Confirmation dialogs are view `@State`, and a failed action shows an alert (ADR-0014, ADR-0011).
- **What hangs on a bike:** components, installations and service records (ADR-0009, ADR-0024). None is built yet. Wear is a sum over the rides on a bike between dates (ADR-0024); the dates would be an installation's, so an installation without its bike has no wear. ADR-0003 allows a component on no bike. ADR-0009 moves a losing bike's components to the winner, and leaves on no bike a component whose bike was deleted as a duplicate loser.
- **`BikeRepository`** has `bikes()`, `merge(_:)` and `unlinkAll()`, and no way to delete a bike. The store's actor behind it runs one call at a time. A merge skips a winner that is gone and ignores a loser that is gone. A sync doesn't write bikes. Linking runs as `SyncModel` work because a link can fail with `gearIDTaken` and is reconciled and retried (ADR-0009, ADR-0025).
- **Nothing deletes a bike today** except reconciliation's losers. #4 requires that a bike missing from Strava is never deleted automatically.

## Decision

We will let the user delete a bike from its screen, behind a confirmation. The deletion removes everything that hangs on the bike. Linking that Strava bike again later creates a new bike.

- **On the bike's screen.** The bike's screen (the root screen's detail column, ADR-0014) has a Delete action. It opens a confirmation dialog (view `@State`), which says that the bike, its components and their service history are deleted on every device and can't be undone, and that its rides stay in Strava. Until components exist, the dialog names only the bike; the component ADR's change extends the text. The wording comes with the screen (ADR-0018). No other place offers it: no swipe action in the sidebar and no bulk delete.
- **Everything goes with it.** One port call and one save delete the bike and everything that refers to it: the components on it with all their installations and service records, and every installation and service record on this bike, including those of components since moved to another bike. Today only the bike exists. Each record type joins the deletion when its code is written, checked by the shared `BikeRepositoryTests`. The adapter may use a `.cascade` rule or explicit deletes (ADR-0007 rules out `.deny` only).
- **The port:** `BikeRepository.delete(_ id: UUID) async throws(RepositoryError)`. A bike that is already gone, deleted on another device or merged away, succeeds and deletes nothing. It is written with #4's step 4, together with `FakeBikeRepository` and the SwiftData store.
- **A save never re-creates a deleted bike.** ADR-0007's writes upsert by `UUID`, inserting a record they don't find. For bikes, only linking a Strava bike as a new bike inserts one. Saving an existing bike whose `UUID` is gone (a link queued behind a sync, or a rename from a model holding a stale copy) inserts nothing and reports the bike as gone. The shared `BikeRepositoryTests` check it. The bike save method and its gone case are written with #4's step 4.
- **Not `SyncModel` work.** The bike screen's model calls the port in its own `async` intent. Nothing else needs to wait for it: the store's actor orders it against bike saves, merges and `unlinkAll()`, saves and merges tolerate a bike that is gone, and a sync never writes bikes.
- **After the delete,** the intent increments the screen's saved-writes counter. The sidebar reloads, finds the selected bike gone, and clears the selection (ADR-0014). On a compact width this should return to the sidebar: that is one of ADR-0014's checks with the first screens, and if it fails, the delete's exit is redesigned with it. A failure shows an alert with the `RepositoryError` (ADR-0011).
- **Linking again needs no rule.** Deleting the bike frees its gear ID, so ADR-0030's link list offers that Strava bike again while it is cached. Linking it creates a new bike: a new `UUID`, with none of the old bike's name, components or service records. Strava's name, the odometer and the rides come back on their own, because they are read from the cache by gear ID.
- **Nothing is deleted automatically.** Only the user deletes a bike, apart from reconciliation's losers (ADR-0009). A bike that leaves Strava's list stays (ADR-0030).

### Options considered

- **Delete with a confirmation, everything with it (chosen).** The same rule for every kind of record, and nothing is left without its bike. Wear history recorded on the bike is lost for good.
- **No delete, unlink only.** Nothing is ever lost. Rejected: a bike the user no longer owns stays in the sidebar forever.
- **Archive instead of delete.** A stored flag hides the bike and keeps its history. Rejected for now: it adds a schema attribute (frozen once it reaches CloudKit's production schema, ADR-0009), a filter and an archived list, for a single user who can live with a permanent delete.
- **Keep the components as spares.** The bike's components stay on no bike, as ADR-0009 does for merged-away losers. Rejected: their installations on the deleted bike would have to go, so they would keep their records but lose the wear they built up there.
- **Leave the components to the component ADR.** Rejected: the confirmation's text and the port's one-save contract depend on the answer, and #4 asks it now.
- **Never offer a deleted Strava bike again.** A synced list of deleted gear IDs would hide them from the link list. Rejected: a new record type with its own undo and reconciliation, to block something the user may want.

## Consequences

- **#4's step 4** (`1k5.7`) gains the delete: the port method, `FakeBikeRepository`, the SwiftData store and a shared `BikeRepositoryTests` case, the bike screen model's intent with its model tests, and the confirmation and its catalog entries. Its bike save reports a bike that is gone instead of inserting it, with its own shared test.
- **ADR-0007 (amended):** a save of an existing bike doesn't insert it when its `UUID` is gone. Upserts of other records are unchanged until their own ADRs say otherwise.
- **The component ADR** adds components, installations and service records to the deletion and to its shared test. A component moved off this bike earlier loses the installations it had on it, and so the wear it built up here. A new ADR is needed to keep that wear.
- **Concurrent edits** follow the framework (ADR-0009). A component added on another device to a bike this device deleted arrives without its bike. Reading it as a component on no bike (ADR-0003), or skipping it as incomplete (ADR-0009), is decided with components.
- **A mistaken delete can't be undone.** Linking the Strava bike again restores Strava's data and the rides, but not the app's name, components or service records.
- **The open question** in #4 is answered. #4's "never delete it automatically" still holds.
