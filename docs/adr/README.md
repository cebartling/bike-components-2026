# Architecture Decision Records

This directory holds the Architecture Decision Records (ADRs) for the project. [ADR-0001](0001-record-architecture-decisions.md) explains why we keep them and the conventions they follow.

## Index

| Number | Title | Status | Date |
| --- | --- | --- | --- |
| [0001](0001-record-architecture-decisions.md) | Record architecture decisions | Accepted | 2026-11-26 |
| [0002](0002-target-platforms-and-minimum-os-versions.md) | Target platforms and minimum OS versions | Accepted | 2026-11-26 |
| [0003](0003-hexagonal-architecture.md) | Hexagonal architecture (ports and adapters) | Accepted | 2026-11-26 |
| [0004](0004-project-structure-and-module-boundaries.md) | Project structure and module boundaries | Accepted | 2026-11-26 |
| [0005](0005-concurrency-model.md) | Concurrency model | Accepted | 2026-11-26 |
| [0006](0006-third-party-dependency-policy.md) | Third-party dependency policy | Accepted | 2026-11-27 |
| [0007](0007-persistence-with-swiftdata.md) | Persistence with SwiftData | Accepted | 2026-11-27 |
| [0008](0008-state-management-with-observable-presentation-models.md) | State management with `@Observable` presentation models | Accepted | 2026-11-27 |
| [0009](0009-sync-and-backup-with-cloudkit.md) | Sync and backup with CloudKit | Accepted | 2026-11-27 |
| [0010](0010-dependency-injection-through-initializers.md) | Dependency injection through initializers | Accepted | 2026-11-27 |
| [0011](0011-networking-and-error-model.md) | Networking and error model | Accepted | 2026-11-27 |
| [0012](0012-testing-strategy.md) | Testing strategy | Accepted | 2026-11-27 |
| [0013](0013-build-configuration-and-secrets.md) | Build configuration and secrets | Accepted | 2026-11-27 |
| [0014](0014-navigation-and-scene-structure.md) | Navigation and scene structure | Accepted | 2026-11-27 |
| [0015](0015-project-file-changes-with-xcodeproj.md) | Project file changes with Apple's `xcodeproj` tool | Accepted | 2026-11-27 |
| [0016](0016-logging-and-diagnostics.md) | Logging and diagnostics | Accepted | 2026-11-28 |
| [0017](0017-ci-signing-and-testflight-release.md) | CI scope, signing and TestFlight release | Accepted | 2026-11-28 |
| [0018](0018-localization.md) | Localization | Accepted | 2026-11-28 |
| [0019](0019-design-system-and-accessibility-baseline.md) | Design system and accessibility baseline | Accepted | 2026-11-28 |
| [0020](0020-accent-color-contrast-in-dark-mode.md) | Accent color contrast in dark mode | Accepted | 2026-11-28 |
| [0021](0021-debug-app-icon-with-blueprint.md) | Debug app icon with blueprint | Accepted | 2026-11-29 |
| [0022](0022-public-app-store-audience.md) | Public App Store audience | Superseded by ADR-0027 | 2026-11-29 |
| [0023](0023-oauth-token-broker-on-cloudflare-workers.md) | OAuth token broker on Cloudflare Workers | Accepted | 2026-11-29 |
| [0024](0024-strava-data-as-a-short-lived-cache.md) | Strava data as a short-lived cache | Accepted | 2026-11-29 |
| [0025](0025-strava-connection-and-sync.md) | Strava connection and sync | Accepted | 2026-11-29 |
| [0026](0026-app-owned-bike-name.md) | App-owned bike name | Accepted | 2026-12-01 |
| [0027](0027-author-only-spike.md) | Author-only spike | Accepted | 2026-12-02 |
| [0028](0028-strava-connect-button-asset.md) | Strava's connect button asset | Accepted | 2026-12-02 |
| [0029](0029-odometer-is-stravas-bike-distance.md) | Odometer is Strava's bike distance | Accepted | 2026-12-02 |
| [0030](0030-retired-bikes-are-listed-strava-bikes.md) | Retired bikes are listed Strava bikes | Accepted | 2026-12-02 |
| [0031](0031-deleting-a-bike.md) | Deleting a bike | Accepted | 2026-12-03 |
| [0032](0032-renaming-a-bike-writes-its-name-alone.md) | Renaming a bike writes its name alone | Accepted | 2026-12-04 |
| [0033](0033-privacy-policy-support-contact-and-strava-account-link.md) | Privacy policy, support contact and Strava account link | Accepted | 2026-12-07 |
| [0034](0034-components-installations-wear-and-service-intervals.md) | Components, installations, wear and service intervals | Accepted | 2026-12-08 |
| [0035](0035-whole-number-fields-bind-text-the-model-parses.md) | Whole-number fields bind text the model parses | Accepted | 2026-12-12 |

## Adding an ADR

1. Copy [`template.md`](template.md) to `NNNN-kebab-case-title.md`, using the next unused number.
2. Fill in the title, date, Context, Decision and Consequences. Set the status to `Accepted`.
3. Add a row to the index above.
4. Open a pull request. Merging it is the agreement: the ADR takes effect, and becomes immutable, when the pull request merges. Until then, review changes go into the ADR in the same pull request. Use `Proposed` only for an ADR merged before it is agreed, for example to discuss it on `main`, and set it to `Accepted` in a later pull request.
5. If the ADR replaces an earlier one, add `Supersedes ADR-NNNN` to the new ADR, and set the earlier ADR's status to `Superseded by ADR-NNNN` in both places.
6. If the decision settles something listed under "Open decisions" in [`CLAUDE.md`](../../CLAUDE.md), or changes requirements or build steps in the top-level [`README.md`](../../README.md), update those files in the same pull request.
