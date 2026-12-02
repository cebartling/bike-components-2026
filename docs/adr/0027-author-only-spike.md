# 27. Author-only spike

- Status: Accepted
- Date: 2026-12-02
- Supersedes ADR-0022

## Context

ADR-0022 makes the app's audience the public, through the App Store, with TestFlight testers before each release. That audience brought work that only a release to other people needs:

- **ADR-0019's accessibility baseline.** Every screen meets Dynamic Type at every size, VoiceOver labels and traits, contrast, Reduce Motion, Reduce Transparency and hit-target rules from its first version. Every pull request that adds or changes a screen runs a six-step checklist on two simulators, with Accessibility Inspector steps only the author can run and screenshots attached by hand. The author runs VoiceOver on a device before each TestFlight build with changed screens.
- **ADR-0020's contrast measurement.** A pull request that changes the accent records its WCAG ratios.
- **ADR-0024's consent screen** links a privacy policy and a support contact. Neither exists yet. The consent sheet shows a draft line in their place.
- **ADR-0022's follow-ups:** the minimum-OS policy for the public, App Store release mechanics in a new ADR amending ADR-0017, and asking Strava to raise the athlete capacity before the first external TestFlight group.

ADR-0022 also decided two things that the code now depends on: no Strava credential of the application ships in the app (the token broker holds it: ADR-0023), and Strava's API Agreement and Policy bind the design (ADR-0024). The Agreement applies to any application using Strava's API, whoever its users are.

The project is a spike: it explores what building this app on iOS takes. The author expects to be its only user and doesn't expect an App Store release. Strava keeps a new application in single-player mode, where only the developer's account can connect, which fits one user. The checklist for the first screens (PR #68) was still open after the pull request merged, and it was the slowest part of shipping them.

## Decision

We will build the app as a spike for the author alone. No App Store release or external testers are planned. Supersedes ADR-0022.

- **Audience: the author,** on the author's own devices, installed from Xcode or through TestFlight's internal testing (ADR-0017). This replaces ADR-0022's audience, which had amended ADR-0002's. The rest of ADR-0002 is unchanged.
- **Kept from ADR-0022:** no Strava credential of the application ships in the app, and Strava's API Agreement and Policy bind the design. The token broker (ADR-0023), the Strava data rules (ADR-0024) and the consent screen stay as built.
- **Dropped:** ADR-0022's follow-ups (the minimum-OS policy for the public, the App Store release ADR, the Strava athlete capacity request) and the privacy policy and support contact links on the consent screen. The consent screen keeps its draft line.
- **Deferred:**
  - ADR-0019's "Accessibility baseline" and "How it's checked" sections: the accessibility code rules (Dynamic Type layouts, labels and traits, contrast, never color alone, Reduce Motion, Reduce Transparency, hit targets, photos not inverting), review of those rules, the per-pull-request checklist and its screenshots, and VoiceOver on a device.
  - ADR-0020's ratio measurement when the accent changes. The accent's current values stay.
- **Kept from ADR-0019:** its styling rules (system components, Liquid Glass as the system applies it, no design tokens, text styles, semantic colors, default spacing, SF Symbols, one mapping per status, `ContentUnavailableView`, dark mode following the system), its app icon and accent, no previews, and no UI or snapshot tests. Every other ADR stays in force, including ADR-0025's device checks, which test whether the Strava integration works.
- **Existing code stays.** Accessibility code already in views is not removed. New code may follow the deferred rules but doesn't have to, and review doesn't check them.
- **Giving the app to anyone else** (an external TestFlight group or the App Store) takes a new ADR first. It sets the new audience, decides which deferred and dropped items come back, and runs what they require on the screens that exist then.

### Options considered

- **An author-only spike (chosen).** It matches how the app is used. Screens ship at the speed of the code, and the deferred rules stay written down in ADR-0019 and ADR-0020.
- **A spike with the public goal kept, public-release work deferred.** Rejected: it keeps a goal the author doesn't expect to reach, and follow-ups that would be carried along with it.
- **Keep the accessibility code rules and drop only the manual checks.** The code rules cost little while writing a view. Rejected by the author: all of it is deferred.

## Consequences

- **Easier:** a pull request that adds or changes a screen needs no simulator checklist, Accessibility Inspector run or screenshots, and no step waits for the author. No privacy policy, App Store work or Strava capacity request is due.
- **Harder:** screens may not work at large text sizes or with VoiceOver. If the app is ever given to others, the ADR that does so pays that back across every screen at once, which may mean layout changes.
- **Neutral:** the token broker stays, though an app with one user could have kept the client secret in its own build. It is built, deployed and works, and removing it would cost more than keeping it.
- **ADR-0012's UI test revisit** names the checklist being skipped and accessibility regressions reaching testers as triggers. Neither applies.
- **ADR-0017:** release stays TestFlight only, for internal testing. Its notes on external builds and Beta App Review apply only if a later ADR adds external testers.
- **ADR-0018:** accessibility labels, hints and status words are still catalog entries when a view has them.
- **Agents** don't run the checklist, raise accessibility follow-ups, or ask for the privacy policy or App Store work.
