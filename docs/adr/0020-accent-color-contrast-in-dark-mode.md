# 20. Accent color contrast in dark mode

- Status: Accepted
- Date: 2026-11-28

## Context

ADR-0019 says the accent color meets WCAG 2.2 AA in every variant (light and dark, with and without Increase Contrast). It's measured as text against the system background and the grouped backgrounds, and as a `.borderedProminent` fill under its white label, at 4.5:1 each. Picking the accent for the app icon (#43) showed that the dark variants can't meet both.

- **WCAG's contrast ratio** is `(L1 + 0.05) / (L2 + 0.05)`, with `L` the relative luminance of the lighter and darker color.
- **Backgrounds,** read from UIKit on the iOS 27.2 simulator by resolving `systemBackground`, `systemGroupedBackground` and `secondarySystemGroupedBackground` for each trait combination. Elevated is the level of sheets and popovers.

  | Appearance | Base level | Elevated level |
  | --- | --- | --- |
  | Light | `#FFFFFF`, `#F2F2F7` | the same |
  | Light, Increase Contrast | `#FFFFFF`, `#EBEBF0` | the same |
  | Dark | `#000000`, `#1C1C1E` | `#1C1C1E`, `#2C2C2E` |
  | Dark, Increase Contrast | `#000000`, `#242426` | `#242426`, `#363638` |

- **The conflict in dark mode.** At 4.5:1 as text on a dark grouped cell, the accent needs luminance of at least 0.228 (`#1C1C1E`) or 0.289 (elevated `#2C2C2E`). At 4.5:1 under a white label, it needs luminance of at most 0.183. No color meets both. With Increase Contrast, text on elevated cells (`#363638`) needs at least 0.342, which also rules out 3:1 under a white label (at most 0.30). Light mode has no conflict: at most 0.159 meets both.
- **Apple's own tint makes the same trade.** System blue's dark variant (`#0A84FF`) is 4.66:1 on `#1C1C1E` and 3.65:1 under a white label.
- **Checked on the simulator.** A temporary `.borderedProminent` button in `BikeComponentsUI` has a white label in light and dark mode. Its fill matched the asset's variant exactly in all four combinations of appearance and Increase Contrast, sampled from screenshots.

## Decision

We will put text first for the accent's dark variants. This replaces these sentences of ADR-0019, for the accent only. The rest of ADR-0019 stands, including the contrast rule for any other custom color, and ADR-0019's text is left as it was merged:

- In "App icon and accent color": "It meets the contrast rule below as text and as a filled button's background, in every variant."
- In "Contrast": "The accent is measured as text against the system background and the grouped backgrounds, and as a `.borderedProminent` fill against its white label. It's checked with Accessibility Inspector's color contrast calculator."

The rules below take their place.

- **Where it's measured:** as text against `systemBackground`, `systemGroupedBackground` and `secondarySystemGroupedBackground`, at the base and elevated levels, and as a `.borderedProminent` fill under its white label.
- **Light variants:** 4.5:1 as text and 4.5:1 under the white label, as ADR-0019 says.
- **Dark variants:** 4.5:1 as text on every dark background. Under the white label, at least 3:1, WCAG's level for large text and controls, wherever the text rule leaves room. With Increase Contrast it can't: the label gets what remains, recorded below.
- **High-contrast variants give text more contrast** than the normal variant on the same backgrounds. Light aims for 7:1, WCAG's AAA level.
- **How the ratios are checked:** computed with WCAG's formula from the asset's sRGB values, and recorded in the pull request. Whether Accessibility Inspector's calculator gives the same values wasn't checked here. A spot check, such as `#CC3A00` on `#F2F2F7` reading 4.51, would confirm it. When the accent changes, the new ratios are computed and recorded again.
- **The values chosen for #43,** an orange taken from the icon's fill (hue 17°):

  | Variant | Color | Lowest ratio as text | Under the white label |
  | --- | --- | --- | --- |
  | Light | `#CC3A00` | 4.51 (`#F2F2F7`) | 5.03 |
  | Light, Increase Contrast | `#912900` | 7.01 (`#EBEBF0`) | 8.33 |
  | Dark | `#FF5C1B` | 4.51 (`#2C2C2E`) | 3.09 |
  | Dark, Increase Contrast | `#FF753E` | 4.52 (`#363638`) | 2.67 |

### Options considered

- **Text first (chosen).** Tinted text, such as toolbar buttons, links and borderless buttons, appears on every screen. Prominent buttons are few, and their labels stay above 3:1 except in dark mode with Increase Contrast (2.67:1, on any surface).
- **Fill first.** 4.5:1 under the white label and on pure black. But tinted text on dark grouped cells would fall to about 3.8:1, and on elevated cells lower.
- **A dark label on prominent fills in dark mode.** Meets both, but needs a custom button style, which ADR-0019's system-first rule argues against, and it looks unlike the rest of iOS.
- **Measure only the base level.** Increase Contrast could then reach 3:1 under the label. Rejected: sheets are elevated, and ADR-0014 uses sheets for tasks the user starts.

## Consequences

- **Easier:** the accent reads as text on every background, in both appearances and with Increase Contrast.
- **Harder:** in dark mode a `.borderedProminent` button's label is 3.09:1, and 2.67:1 with Increase Contrast, below ADR-0019's 4.5:1. A screen that needs a primary action to stand out in dark mode can use a bordered style or the default instead.
- **ADR-0019:** this ADR amends its accent measurement only. `CLAUDE.md` states the amended rule.
- **Issue #43:**
  - Its criterion of 4.5:1 as a filled button in every variant follows ADR-0019, so it's met as this ADR states it instead.
  - ADR-0019 said the author makes the artwork. For #43, the agent generated the chainring SVG from geometry and the author chose it. The author can refine it in Icon Composer, and any later change keeps the accent's ratios in step.
  - The home-screen check on a device, in the light, dark, tinted and clear looks, is still due before the first TestFlight build. So far only Icon Composer's renders have been checked.
