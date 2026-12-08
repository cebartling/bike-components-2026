# 33. Privacy policy, support contact and Strava account link

- Status: Accepted
- Date: 2026-12-07

## Context

Strava's API Policy (effective June 1, 2026, read 2026-12-07) binds the app whoever its users are (ADR-0027 kept that from ADR-0022). Two of its sections ask for links the app doesn't have:

- **§2.4:** "Your Developer Application must provide easily accessible contact information for end-user support" and "clear links for users to navigate to their Strava accounts".
- **§7.3:** "You must provide a lawful privacy policy for your Developer Application that meets the requirements of the GDPR and the UK GDPR", "accessible through reasonably prominent hyperlinks", "that do not modify, conflict with, or supersede the Strava Privacy Policy".

The Policy has no exemption for a personal-use or single-player application. Its only small-app wording, "generally intended for hobbyists, side projects, and early development" (§3.3(a)), describes a tier, not an exemption.

The app falls short in three places:

- **ADR-0024** says the connection settings link the user's Strava account. The Strava screen has no such link. The only link to Strava is "Open Strava's Settings" (the authorized apps page) in the alert after a disconnect.
- **ADR-0024** says the consent screen links a privacy policy and a support contact, and that the privacy policy exists before the first external TestFlight group.
- **ADR-0027** dropped both links because the author is the only user. The consent sheet shows a draft line in their place.

The repository is public (ADR-0013), and its issues are open.

## Decision

We will publish a privacy policy and a support contact from this repository, and link them, with the user's Strava account, from the app. This amends ADR-0027: the privacy policy and support contact links it dropped come back. ADR-0027's audience and everything else it decided are unchanged.

- **Privacy policy:** [`docs/privacy-policy.md`](../privacy-policy.md) in this repository, linked as `https://github.com/cebartling/bike-components-2026/blob/main/docs/privacy-policy.md`. It changes through pull requests, so the repository's history is its version history, and a change that alters what the app reads, keeps or sends updates it in the same pull request. It covers what ADR-0024 reads and keeps, the app data in iCloud (ADR-0009), the token broker (ADR-0023), what the app doesn't collect, Strava's own collection of usage data (§6.5), retention, the user's rights and how to exercise them, and the contact. It defers to Strava's privacy policy for Strava's own processing. An agent may draft it. Whether it meets the GDPR and the UK GDPR is the author's decision, made by merging.
- **Support contact:** the repository's issues page, `https://github.com/cebartling/bike-components-2026/issues`. No email address is published.
- **Strava account link:** `https://www.strava.com/settings/profile`, the signed-in user's Strava profile settings. The app doesn't keep the athlete ID, so it can't link to the athlete's public profile page, and keeping the ID would change the cache format (ADR-0024) for one link.
- **Where the links appear:**
  - The consent sheet: the privacy policy and support links replace the draft line, below the consent text.
  - The Strava screen: the account link is in the Connection section while the status isn't `.notConnected`. A last section, Privacy and Support, holds the privacy policy and support links and is always shown, so both stay reachable after connecting.
- **The URLs are constants in `BikeComponentsUI`,** outside `Presentation/`, beside the views that open them (like the Strava settings link). They aren't build settings: they don't vary by developer and aren't secret (ADR-0013). Views open them with `Link`, which joins `no_localizable_literals`' list (ADR-0018).
- **No model changes.** Which links show follows the status the Strava screen's model already exposes. Views have no unit tests (ADR-0012), so only the string catalog test covers the new text.
- **Strava's brand guidelines:** their "View on Strava" text is for links back to Strava data shown in the app, which these links aren't. The account link names Strava in plain text no larger than the text around it (ADR-0028).

### Options considered

- **Publish from the repository (chosen).** It costs a Markdown file and five links, and the hosting already exists.
- **Record the gap in an ADR and stay non-compliant** while Strava keeps the app in single-player mode. Rejected by the author: the Policy has no exemption, and complying costs little.
- **Build only the account link and leave the rest open.** Rejected: it defers a decision that is cheap to make now.
- **A hosted page and an email address** (for example, on the broker's domain). Rejected for now: it adds hosting and publishes an address. Any ADR that gives the app to others (ADR-0027) can revisit it.

## Consequences

- **Easier:** the app meets §2.4 and §7.3 as written. ADR-0024's consent screen is complete, and the consent sheet loses its draft line.
- **Harder:** the privacy policy has to keep matching the app. A change that alters what the app reads from Strava, what it keeps or where it sends data updates the policy in the same pull request, and review checks it.
- **The repository must stay public,** with its issues open, or the links break. Moving the policy or the contact changes the constants and the policy's own text.
- **Opening an issue needs a GitHub account,** which the author has. An ADR that gives the app to others decides whether that is still "easily accessible".
- **ADR-0024 (amended):** the privacy policy exists now, not before the first external TestFlight group, and the account link is in the Strava screen's Connection section.
- **ADR-0027 (amended):** the privacy policy and support contact links are no longer dropped. Agents keep both up to date, but still don't raise App Store work or the deferred accessibility items.
