# 27. Spike phase defers public-release work

- Status: Accepted
- Date: 2026-12-02

## Context

ADR-0022 makes the app's audience the public, through the App Store, with TestFlight testers before each release. Several decisions carry work that only a release to other people needs:

- **ADR-0019's accessibility baseline.** Every screen meets Dynamic Type at every size, VoiceOver labels and traits, contrast, Reduce Motion, Reduce Transparency and hit-target rules from its first version. Every pull request that adds or changes a screen runs a six-step checklist on two simulators, with Accessibility Inspector steps only the author can run and screenshots attached by hand. The author runs VoiceOver on a device before each TestFlight build with changed screens.
- **ADR-0020's contrast measurement.** A pull request that changes the accent records its WCAG ratios.
- **ADR-0024's consent screen** links a privacy policy and a support contact. Neither exists yet. The consent sheet shows a draft line in their place.
- **ADR-0022's follow-ups** (the minimum-OS policy for the public, App Store release mechanics, Strava's athlete capacity) already wait for the first App Store submission or the first external TestFlight group.

The project is a spike: it explores what building this app on iOS takes. The author is its only user. Strava keeps a new application in single-player mode, so only the author's account can connect (ADR-0022). The checklist for the first screens (PR #68) was still open after the pull request merged, and it was the slowest part of shipping them.

## Decision

We will treat the project as a spike until the author decides to ship it to anyone else. ADR-0022's public goal stands. Work that serves only a public release is deferred until then.

- **Deferred:**
  - ADR-0019's "Accessibility baseline" and "How it's checked" sections: the accessibility code rules (Dynamic Type layouts, labels and traits, contrast, never color alone, Reduce Motion, Reduce Transparency, hit targets, photos not inverting), review of those rules, the per-pull-request checklist and its screenshots, and VoiceOver on a device.
  - ADR-0020's ratio measurement when the accent changes. The accent's current values stay.
  - The privacy policy and support contact that ADR-0024's consent screen links. The consent screen and its draft text stay.
- **Kept:** ADR-0019's styling rules (system components, Liquid Glass as the system applies it, no design tokens, text styles, semantic colors, default spacing, SF Symbols, one mapping per status, `ContentUnavailableView`, dark mode following the system), its app icon and accent, no previews, and no UI or snapshot tests. Every other ADR, including ADR-0025's device checks, which test whether the Strava integration works.
- **Existing code stays.** Accessibility code already in views is not removed. New code may follow the deferred rules but doesn't have to, and review doesn't check them.
- **Before shipping to anyone else** (an external TestFlight group or the App Store), a new ADR ends the spike. It decides which deferred items come back and runs what they require on the screens that exist then. ADR-0022's follow-ups wait for the same point, as they already do.

### Options considered

- **Defer public-release work during the spike (chosen).** Screens ship at the speed of the code, and the decisions stay written down for when the app ships.
- **Keep the baseline and drop only the manual checks.** The code rules cost little while writing a view. Rejected by the author: the spike defers all of it.
- **Change the audience to the author alone.** Rejected: the public goal stays. Only its timing moves.

## Consequences

- **Easier:** a pull request that adds or changes a screen needs no simulator checklist, Accessibility Inspector run or screenshots, and no step waits for the author.
- **Harder:** screens built during the spike may not work at large text sizes or with VoiceOver. The ADR that ends the spike pays that back across every screen at once, which may mean layout changes.
- **ADR-0012's UI test revisit** names the checklist being skipped and accessibility regressions reaching testers as triggers. Neither applies during the spike.
- **ADR-0018:** accessibility labels, hints and status words are still catalog entries when a view has them.
- **Agents** don't run the checklist, raise accessibility follow-ups or ask for the privacy policy during the spike.
