# 34. Components, installations, wear and service intervals

- Status: Accepted
- Date: 2026-12-08

## Context

#83 adds what the app is for: the components on a rider's bikes, how far each one has been ridden, and when it is due for service. Its open questions were answered by the author on 2026-12-08, recorded on #83.

- **What earlier ADRs settle.** Components, installations and service records are app data in the synced SwiftData store, under CloudKit's schema rules (ADR-0007, ADR-0009, ADR-0024). A component can be on no bike (ADR-0003). Wear is a sum over the cached rides on a bike between dates, computed when shown and never stored, and isn't shown while cached data isn't (`SyncPolicy.showsCachedData`, 48 hours: ADR-0024, ADR-0025). A bike's odometer is separate from wear (ADR-0029). Deleting a bike deletes what hangs on it in one port call and one save (ADR-0031). Reconciliation moves a losing bike's app data to the winner (ADR-0009). Disconnecting leaves components on the unlinked bikes (ADR-0024).
- **What earlier ADRs leave to this one.** Where components are stored, in `BikeRepository` or a port of their own (ADR-0003). How a distance is entered: `Measurement.FormatStyle` has no parse strategy, and a value converted on save drifts, so 1,864 mi typed becomes 2,999.8 km (ADR-0018). How a component added on another device to a bike deleted here is read, and whether a moved component keeps its wear when its old bike is deleted (ADR-0031).
- **The rides.** The Strava cache holds every cycling activity of the last completed full sync, so after a sync it holds the athlete's whole ride history. Each `StravaActivity` has `gearID` (`nil` for an unassigned ride), `start` (an instant), `distance`, `movingTime`, `elapsedTime`, `elevationGain`, `sportType` and `isTrainer`. `VirtualRide` is one of the eight cycling sport types. ADR-0025 kept `sportType` and `isTrainer` for wear rules. Rides are found by the bike's current gear ID: no app data keeps a ride ID or any other Strava value (ADR-0024).
- **Patterns in the code.** `StravaSnapshot`'s mutating methods are the cache's rules; the fake and the cache file apply them, so they are tested once in Core (ADR-0025). A write from a model's stale copy can undo a change made since, so a rename writes the name alone in one store call (ADR-0032). `BikeSaveOutcome` reports a bike that is gone instead of re-creating it (ADR-0031). Status words, colors and symbols come from one view-side mapping per enum (ADR-0019). Dates come from an injected `now`, calendars from an injected `Calendar` (ADR-0010).
- **The schema.** `SchemaV1` holds `BikeRecord` only. ADR-0007 freezes a version once it has reached a TestFlight build. ADR-0017's release workflow isn't written yet.

## Decision

We will track components as app data. Installations are windows of time on a bike. Wear is summed from the cached rides inside those windows. Each component has at most one service interval, which a service record restarts.

### Components

- **`Component`** is a Core value type: `id: UUID`, `kind: ComponentKind`, and optional `name`, `brand`, `model`, `notes`, `purchased: Date`, `retired: Date` and `interval: ServiceInterval`. The text fields are trimmed, with an empty value stored as `nil`, like a bike's name (ADR-0026). `purchased` is shown as a date. No rule reads it.
- **Kinds are a fixed list in Core:** chain, cassette, chainring, derailleur, bottom bracket, tyre, wheel, brake pads, rotor, fork, shock, dropper post, headset, pedals and other. The **drivetrain kinds** are chain, cassette, chainring, derailleur, bottom bracket and pedals. The store keeps each kind's raw value. A raw value this version doesn't know makes the record unreadable (ADR-0007's mapping rule). Views give each kind its words and SF Symbol through one mapping (ADR-0019).
- **No positions.** A component is on a bike or on no bike, nothing more. Two tyres on one bike are told apart by their names.

### Installations

- **`Installation`** is a Core value type: `id: UUID`, the component's and the bike's `UUID`s, `start: Date` and an optional `end: Date`. Both are instants: the pickers show a date and a time, defaulting to now. An installation with no end is open.
- **The rules are Core's,** as mutating methods of one value type that holds a component with its installations and service records, tested once in Core like `StravaSnapshot`'s:
  - A component's installations don't overlap, and only its latest can be open.
  - An installation ends after it starts.
  - No start, end or service date is later than `now`.
  - A retired component has no open installation and can't be installed.
  - A component is retired no later than `now` and no earlier than its latest installation's end, and its installations end at or before `retired`.
- **Actions:** install a spare on a bike at a time; move it to another bike at a time, which ends the open installation and opens the next one at that time; remove it to the spares at a time; edit an installation's start or end, or delete an installation, within the rules. Backdating is allowed, and is how a part already on a bike gets its earlier rides.
- A component's **bike** is its open installation's bike. A component with no open installation is a spare, or retired.
- **Stored installations can still break the rules.** The rules check this device's writes only. Edits merged from two devices can store installations that break them (ADR-0009): a component moved on one device and retired on the other, or installed again while its open installation waits for its bike. Reading never fails over it. Core reads a component's installations in start order: each ends no later than the next one's start, and an open one on a retired component ends at `retired`. A rule method checks only the change it makes, against that reading. Editing or deleting installations is how the user repairs them.

### Wear

- **Wear** is the distance and moving time of the rides counted for a component, added up. A cached ride is counted once if it starts inside one of the component's installations (`start <= ride.start < end`, an open one running to `now`) and its `gearID` is that installation's bike's current gear ID. Elapsed time and elevation aren't used.
- **Trainer rides,** those with `isTrainer` or the `VirtualRide` sport type, count for drivetrain kinds only.
- **No starting wear.** Wear from rides that aren't in Strava isn't counted. A part already ridden is installed with its real date, and its earlier rides count.
- **Two totals:** the lifetime wear, over every installation, and the wear since the interval's start (below). Neither is stored (ADR-0024).
- **When a total is known.** A Core function of the component, its installations, the bikes, the cached snapshot and `now` computes each total, or says why it can't. It looks only at the installations that overlap that total's time: every installation for the lifetime total, and those after the interval's start for the other.
  - With no such installation, the total is zero and known, whether or not anything is synced. A component never installed has no wear.
  - `unlinked`: one of those installations is on a bike with no gear ID. Its rides can't be found, and counting nothing for it would make the total too low, which could show an overdue part as fine. This reason comes first, as in `BikeDetails`.
  - `notSynced`: cached data isn't shown (ADR-0024).
  - Otherwise the total is known. A bike whose gear ID isn't in Strava's bike list still counts its rides (ADR-0030).

### Service intervals and status

- **`ServiceInterval`** has an optional `distance: Measurement<UnitLength>`, an optional `rideTime: Duration` and an optional number of `months`, at least one of them, each a whole number greater than zero as entered (km or mi, hours, months). A field left empty is no measure. A component has one interval or none. A component with none isn't tracked.
- **The interval starts** at the latest service record's date, or else at the component's earliest installation. Distance and ride time count the wear since then. Months count calendar time since then, with the `Calendar` passed in (ADR-0010), whether or not the component is on a bike. A component never installed or serviced hasn't started its interval, and is fine.
- **Each measure** is due from 90% of its interval and overdue past 100%. For months, the share is of the time from the start to the start plus that many months.
- **`ServiceStatus`** is `fine`, `due`, `overdue`, or `unknown` with the reason the wear since the interval's start isn't known, when a distance or ride-time measure needs it. A component's status is its most urgent measure, in the order overdue, unknown, due, fine: an overdue calendar measure shows even when wear isn't known, and unknown wear hides a measure that is only due. Retired components and components without an interval have no status. Views word and color it through one mapping (ADR-0019), and the component's screen shows each measure's progress.

### Service records and replacement

- **`ServiceRecord`** is a Core value type: `id: UUID`, the component's `UUID`, `date: Date` (a date and time, defaulting to now) and optional `notes`. It belongs to its component, not to a bike. The latest one restarts every measure of the component's interval. Records can be edited and deleted.
- **Replacing a worn part** means retiring the old component and adding a new one. The old one keeps its history. A component isn't a slot that holds a series of parts.

### Retirement and deletion

- **Retiring** a component at a time (default now) ends its open installation at that time and sets `retired`. It keeps its wear and service records, has no status, and can't be installed, moved or removed again. Its installations can still be edited or deleted, and its service records added, edited or deleted, within the rules.
- **Deleting** a component, behind a confirmation (view `@State`, ADR-0014), deletes it with its installations and service records in one port call and one save. It is for mistakes. A worn-out part is retired instead.

### Storage and ports

- **The store** gains component, installation and service-record models in `SchemaV1`, which stays open while no build has reached TestFlight (ADR-0007). `BikeRecord` gains the inverse of the installation's bike. Every attribute is optional, every relationship optional with an inverse, and there are no unique constraints and no `.deny` rules (ADR-0009). Records keep their domain `UUID`. An interval's distance is kept as a value and a unit, so it stays in the unit typed.
- **`ComponentRepository`** is a new Core port, implemented by `AppDataStore`, the same actor and context as `BikeRepository`. Each user action is one port call and one save. The adapter reads the component's records, applies Core's rule method and writes the result in that call, so a model's stale copy can't break a rule (ADR-0032's reasoning). A rule's refusal, a component that is gone and a bike that is gone (installing, moving, or adding a component on a bike) are outcomes of the call, like `BikeSaveOutcome`, not `RepositoryError`s. A call that finds its component or bike gone writes nothing. Store failures throw `RepositoryError`. The methods' names and shapes come with the code (ADR-0003).
- **Two fakes, one state.** `FakeBikeRepository` and `FakeComponentRepository`, one per port as ADR-0012 names them, share one in-memory state. So the shared repository tests check bike deletion and merges against components too, with the fakes and the SwiftData store.
- **Deleting a bike** (ADR-0031) deletes the components on it (those with an open installation there), with their installations and service records, and every other installation on that bike: those of spares, retired components and components moved elsewhere. Those components keep their service records.
- **The bike-to-installation delete rule is `.nullify`,** and deleting a bike deletes its installations explicitly in the same call. A merge deletes its losers after moving their installations, but another device can receive the deletion first. With `.cascade` it would delete the installations there before their move arrived. With `.nullify` they are left without a bike, skipped as incomplete (below) until the move arrives.
- **Merging bikes** (ADR-0009) moves the losers' installations to the winner in the same call and save. Service records follow their components and don't move.
- **Records that arrive before their parents** (ADR-0009): an installation whose component or bike hasn't arrived is skipped, and so is a service record whose component hasn't arrived. A component with no readable installation reads as a spare. That answers ADR-0031's question: a component added on another device to a bike deleted here shows as a spare.
- **A bike linked to a different Strava bike** after a disconnect: its earlier installations count the new Strava bike's rides, because rides are found by the current gear ID. The user can edit the installations. No Strava value joins the installations (ADR-0024).

### Screens

- **The bike's screen** lists the components on the bike with their status. It adds a component through a sheet (kind, fields, interval), installed on that bike at a time defaulting to now. A sheet whose bike is gone by the time it saves says so and adds nothing.
- **A sidebar entry, Spares & retired,** sits below the bikes (a new selection case, ADR-0014). Its detail lists spare and retired components in two sections and adds a spare.
- **The component's screen** is pushed in the detail column as `.component(UUID)` from either list. It is the first pushed screen, so it brings the root screen model's `path` and its `navigationDestination` (ADR-0014). It shows the fields, the wear or why it's unknown, each measure's progress, the installations and the service records. Its actions are edit, install, move, remove, retire, log a service, edit or delete an installation, edit or delete a service record, and delete. Sheets follow ADR-0014. A component that is gone shows that it no longer exists.
- **No component write changes the sidebar,** which shows bikes' names and a fixed entry, so ADR-0014's open question about a pushed screen refreshing the sidebar doesn't come up. The detail column's root screen reloads when the pushed screen is popped (ADR-0014's check).
- **The bike's delete confirmation** names the bike, the components on it and their service history (ADR-0031).

### Entering values

- **A distance** is a whole-number field (`TextField(value:format: .number)`, as investment-simulator's sheets bind theirs) with km or mi beside it, chosen by `DistanceFormat`'s rule: mi when the locale's measurement system is `.us` or `.uk`, else km. It is stored as a `Measurement<UnitLength>` in the unit typed, so 3,000 km stays 3,000 km, and shown through `DistanceFormat`, converted where the locale's unit differs. The field shows a stored distance in the locale's unit, and a save that leaves the number as shown keeps the stored measurement.
- **Ride time** is entered in whole hours and **calendar time** in whole months.

### Options considered

- **Kind as a fixed list (chosen)** lets the trainer rule depend on the kind. **Free text** would leave every rule per component.
- **No positions (chosen).** Wear is per component either way. **Front and rear for paired kinds** and **a fixed layout per bike** add structure that only the display uses.
- **Installations as a date and time (chosen).** **A date only** needs a rule for rides on the day of a swap and a calendar for every window.
- **Distance and moving time (chosen).** **Distance only** leaves suspension, serviced by hours, without a measure. **Adding elevation** would have to decide elevation's format (ADR-0018) for a measure no interval uses. Elapsed time counts stops.
- **Trainer rides for drivetrain kinds only (chosen).** **Every ride counting** wears tyres and brakes on a trainer. **No trainer ride counting** misses real drivetrain wear.
- **No starting wear (chosen).** The cached history covers backdated parts. **An optional starting wear** covers parts ridden away from Strava, at the cost of a field nothing else needs.
- **One interval per component (chosen).** **Named tasks per component** (a fork's lower-leg and full service) fit suspension better, and are harder to add later than to build now. **Defaults per kind** put service numbers in Core.
- **Due at 90% (chosen).** **Fine or overdue only** gives no warning. **A warning set per interval** is one more value to enter.
- **A new component for a replaced part (chosen)** keeps each part's history. **A component as a slot** mixes the wear of several parts.
- **Retiring (chosen)** keeps a worn part's history. **Deleting only** loses it.
- **A Spares & retired sidebar entry (chosen).** **An entry for all components** repeats the bike screens. **Retired components under their last bike** splits them across screens.
- **A distance stored in the unit typed (chosen).** **Stored in meters** drifts when converted. **A unit picker per field** asks a question the locale answers.
- **Months (chosen)** match how calendar services are given. **Days** need no calendar but make a year 365 days.
- **A separate port on the same actor (chosen).** **More methods on `BikeRepository`** would mix two kinds of record in one port.
- **A component without its bike as a spare (chosen).** **Skipping it** hides a component that exists.
- **Accepting a relinked bike's miscount (chosen).** **Keeping the gear ID on each installation** would add a Strava value to app data (ADR-0024).
- **Unknown wear for an unlinked installation (chosen).** **Counting nothing for it** shows wear that is too low.

## Consequences

- **ADR-0018 (amended):** entering a distance is decided. Elevation's format stays undecided.
- **ADR-0031 (amended):** service records belong to components. Deleting a bike deletes the service records of the components on it, not those of components moved elsewhere, which keep theirs and lose only their installations on the deleted bike. Spares and retired components with installations on it lose those installations too, and the wear they counted. Of ADR-0031's "`.cascade` or explicit deletes", installations take explicit deletes under a `.nullify` rule. ADR-0009's two-device checks before the first TestFlight build include a merge, checking its moved installations survive on the other device.
- **ADR-0007 (amended):** component writes never insert a component, installation or service record whose `UUID` is gone. Only the actions that create one insert it: ADR-0031's rule for bikes, extended.
- **ADR-0007's mapping rule** applies to each record alone. Installations that break this ADR's rules together are read as above, never thrown as unreadable.
- **ADR-0003:** components get their own port, `ComponentRepository`.
- **ADR-0014:** the component's screen brings `path`, and the sidebar gains its second fixed entry.
- **The schema** grows inside `SchemaV1`. If a build reaches TestFlight before the models are written, they go in a `SchemaV2` with a lightweight stage and its migration test instead. The author initializes the CloudKit development schema again with `-InitializeCloudKitSchema`, and deploys it to production before the first TestFlight build (ADR-0009).
- **The privacy policy** (`docs/privacy-policy.md`) changes with the first code that stores components (ADR-0033).
- **#83's step plan** follows this ADR: Core's types and rules, the port with the fake and the store, then the screens.
- **Harder:** after a disconnect, a total is unknown until a sync completes and every bike its installations are on is linked again. A kind added later makes a record unreadable on a device that hasn't updated. A mistaken retirement can't be undone. Wear from rides outside Strava is never counted.
- **Not decided here:** named service tasks, defaults per kind, positions, a starting wear and undoing a retirement. Each would need its own ADR.
