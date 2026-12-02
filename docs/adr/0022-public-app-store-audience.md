# 22. Public App Store audience

- Status: Superseded by ADR-0027
- Date: 2026-11-29

## Context

ADR-0002 sets the audience as the author and a small group of TestFlight testers, with "no plan for an App Store release. Changing that takes a new ADR." It names what an App Store release would need: "a backend for the Strava token exchange (#3), App Review, and a review of Strava's API agreement." The author now wants to give the app to many customers.

Forces at play:

- **The Strava client secret.** Strava's token exchange, refresh and revoke all need the application's `client_secret`, and Strava documents no PKCE (#3). A secret inside an app on many customers' devices can be extracted from the `.ipa`. ADR-0013 left open whether the secret ships in the app.
- **Strava admits athletes slowly.** Every new Strava application starts in single-player mode: only the developer's own account can authorize it. Raising the athlete capacity, and the rate limits, is "at Strava's discretion" with no review-time commitment (API Policy 3.6). Rate limits are per application: by default 100 read requests per 15 minutes and 1,000 per day, shared by every user.
- **Strava's API Policy (in force since June 1, 2026)** limits how Strava data is kept, displayed and deleted, and requires a consent screen and a privacy policy (sections 2, 6 and 7). ADR-0024 applies it.
- **ADR-0002's minimum-OS rule** (latest release only, down to the point release) was argued from "a small, known audience can be asked to keep their devices on the latest OS". The public can't be asked.
- **ADR-0017** makes release TestFlight only, and its Beta App Review note already needs a way to sign in to Strava.

## Decision

We will publish the app on the App Store for the public. TestFlight stays the path to the App Store.

- **This amends ADR-0002's audience** from "the author and TestFlight testers" to "the public, through the App Store, with TestFlight testers before each release". The rest of ADR-0002 is unchanged.
- **No Strava credential of the application ships in the app.** The client secret lives only in a token broker (ADR-0023). The app holds no Strava client ID either: the broker builds the authorize URL.
- **Strava's API Agreement and Policy bind the app's design.** ADR-0024 records how the app keeps, shows and deletes Strava data.
- **The minimum-OS rule stays as ADR-0002 sets it for now.** Whether the public release keeps "latest release only" is decided before the first App Store submission, in a new ADR if it changes.
- **App Store release mechanics** (App Store Connect metadata, privacy nutrition labels, App Review notes and the review account for Strava sign-in, phased release) are decided before the first submission, in a new ADR that amends ADR-0017. Until then, release stays TestFlight only.

### Options considered

- **Public App Store release (chosen).** The author's goal. It costs a backend for the secret, Strava's admission and its Policy's rules, and App Review.
- **Stay with TestFlight testers.** The secret could ship in the app (ADR-0002's small audience). Rejected: the app is meant for many customers.
- **TestFlight with a large external group (up to 10,000 testers) instead of the App Store.** Still puts the app on strangers' devices, so it needs the same broker and Strava admission, with 90-day build expiry on top. Not a substitute.

## Consequences

- **Easier:** none of the earlier decisions has to stay small-audience only. The broker and Strava data rules are designed once, for the public.
- **Harder:** a backend to deploy and run (ADR-0023). Strava's review before more than one athlete can connect. A privacy policy and a consent screen before the first import (ADR-0024). App Review before each release.
- **ADR-0013:** the Strava values it expected in `Config/Secrets.xcconfig` (`STRAVA_CLIENT_ID`, maybe `STRAVA_CLIENT_SECRET`) never enter the app. ADR-0023 names the setting that replaces them.
- **ADR-0017:** unchanged until the App Store release ADR. The release environment holds no Strava secret.
- **Strava capacity.** Before the first external TestFlight group, the author asks Strava to raise the athlete capacity (and, as users grow, the rate limits). Until Strava agrees, only the author's account can connect, so external testing waits for it.
- **Follow-ups before the first App Store submission:** the minimum-OS policy for the public, App Store release mechanics, and the privacy policy's hosting and text.
