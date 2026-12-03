# 28. Strava's connect button asset

- Status: Accepted
- Date: 2026-12-02

## Context

The connect sheet (ADR-0024, ADR-0025) starts Strava's sign-in with a system text button labeled "Connect with Strava", in the app's orange accent. In dark mode the accent (`#FF5C1B`) is close to Strava's orange (`#FC5200`).

Strava's [brand guidelines](https://developers.strava.com/guidelines/), which its API Agreement makes binding, say:

- "All apps that choose to use the Connect with Strava button for OAuth must link to `https://www.strava.com/oauth/authorize` or `https://www.strava.com/oauth/mobile/authorize`." The button comes in "2 color options: orange and white", as EPS, SVG and PNG, with a "button height: 48px @1x, 96px @2x."
- Strava's marks are never modified, altered or animated. An app must not imitate Strava's look or brand identity (API Policy §5.2).
- "The font size of the Strava name should not be larger than the surrounding font."

The guidelines don't say whether a text button with the same words counts as the Connect with Strava button.

ADR-0019 makes icons SF Symbols, and a custom image a custom symbol, with "where it lives" decided with the first one. Strava's button is a fixed brand image, not a symbol: it can't take weights or tints without being modified. `BikeComponentsUI` has no asset catalog yet. ADR-0027 defers ADR-0019's accessibility rules.

## Decision

We will use Strava's official "Connect with Strava" button, unmodified, as the connect sheet's button.

- **The asset:** the orange 1x SVG from Strava's [button download](https://developers.strava.com/downloads/1.1-Connect-with-Strava-Buttons.zip) (`btn_strava_connect_with_orange.svg`, 237×48), committed as downloaded. It sits in a new asset catalog in `BikeComponentsUI`, `Sources/BikeComponentsUI/Resources/Media.xcassets`, as the image set `ConnectWithStrava`, with its vector representation kept. Views use its generated symbol, `Image(.connectWithStrava)`.
- **One variant in light and dark.** The orange button reads on both backgrounds, so there is no white variant.
- **How it's shown:** the button's label is the image alone, scaled to fit a height of 48 points, with the plain button style so the system adds no tint or background, and no row background behind it. The system may still dim the button briefly while it's pressed, or while it's disabled during a connect. That is interaction feedback, not a change to the mark. Its accessibility label is the catalog entry `connectWithStravaButton` ("Connect with Strava"), even though ADR-0027 defers the accessibility rules, because it costs one line and the image has no text a screen reader can read.
- **The link rule holds through the broker.** The button opens the broker's `/authorize` (ADR-0023), which redirects to `https://www.strava.com/oauth/mobile/authorize`.
- **The exception to ADR-0019:** a third-party brand image that its owner requires unmodified is an image set in `BikeComponentsUI`'s `Media.xcassets`, not a custom symbol. Any other custom image is still a custom symbol, and where those live is still decided with the first one.
- **The Strava name stays the size of the text around it.** The Strava screen's title, "Strava", is shown inline in the navigation bar instead of as a large title. We read the rule as the name against the words beside it: in a heading such as "No Bikes in Strava", the name is the same size as the rest of the heading, so headings that mention Strava stay. The guidelines' next sentence, that the name shouldn't be more prominent than the app's name, was weighed for the Strava screen, which stands in for the root screen until #4's bike screens (ADR-0014). The app's name isn't on that screen, and the screen is named after the service it manages, a factual reference the guidelines allow.

### Options considered

- **The official asset (chosen).** It is unambiguously the button the guidelines describe, and it removes the near-match between the app's accent and Strava's orange on a Strava control.
- **A system button with other words,** such as "Sign In to Strava". It needs no asset and no ADR, but whether a text button falls outside the button rule is a judgment call.
- **Keep the text button.** It treats the redirect as meeting the link rule and the text button as acceptable, with no change. It leaves the same judgment call, and an orange Strava-worded button that isn't Strava's.

## Consequences

- **Easier:** the connect button follows Strava's guidelines without interpretation.
- **Harder:** the button doesn't scale with Dynamic Type and has no dark variant. Its text is in the image, not the string catalog. A change to Strava's assets means downloading and committing the file again.
- **Neutral:** `BikeComponentsUI` gets an asset catalog, which later images can share.
- **Licensing:** Strava's marks are used under its API Agreement and brand guidelines. The repository is public, so the SVG is published with the source. It is Strava's trademark, not covered by the repository's MIT license.
