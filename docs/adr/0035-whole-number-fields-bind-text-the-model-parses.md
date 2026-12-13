# 35. Whole-number fields bind text the model parses

- Status: Accepted
- Date: 2026-12-12

## Context

ADR-0034 decided how a component's service interval is entered: a distance is a whole-number field, `TextField(value:format: .number)` as investment-simulator's macOS sheets bind theirs, with km or mi beside it; ride time is in whole hours and calendar time in whole months. #83's step 5 built the add-component sheet that way, and its self-review raised two problems with that binding on iOS:

- **When the value arrives.** A text field bound to a non-string value is reported to write it only when the edit is committed: Return, or focus leaving the field. Not checked on a device. The fields use the number pad, which has no Return key, and tapping the sheet's Add button in the toolbar doesn't end editing. A number typed just before Add could be missing from the model, and the component saved without that measure, with nothing on screen saying so.
- **What it reads.** The integer format style's parse reads "3.5" as 3 and "12abc" as 12 (checked with Foundation). The number pad can't type either, but an iPad's hardware keyboard or a paste can, and the stored interval would then differ from what was typed.

ADR-0001 keeps an accepted decision's text as it is, so changing ADR-0034's field needs this ADR.

## Decision

We will bind each whole-number field to its text (`TextField(text:)` with the number pad), held by the presentation model, which parses it:

- Empty, or only spaces, is no value.
- Digits, with spaces around them, are a whole number.
- Anything else is invalid: a sign, a decimal or grouping separator, a letter, or a number too large for an `Int`. The sheet can't save while a field is invalid.

The parse lives in the model, so it is tested with the model's other rules (ADR-0008, ADR-0012). It applies to every whole-number field: the interval's distance, ride hours and months, and any added later. A field that shows a stored value, such as the component screen's edit, fills it with the number's plain digits, which the parse reads back.

This amends ADR-0034's "Entering values": the binding changes, and nothing else does. A distance is still a whole number in km or mi by `DistanceFormat`'s rule, stored in the unit typed.

### Options considered

- **Text the model parses (chosen).** Each keystroke reaches the model, and the parse is the project's own, under test.
- **`TextField(value:format:)` (ADR-0034's).** The platform parses, but the value may arrive only on commit, and the parse reads the number a text starts with.
- **Ending editing before saving.** A `@FocusState` cleared in the Add action keeps ADR-0034's field, but depends on the focus change committing the value before the save reads it, which no unit test can show.

## Consequences

- **ADR-0034 (amended):** whole-number fields bind text the model parses.
- A number typed with grouping separators ("3,000") or a decimal is refused, not read. The interval section's footer says each measure is a whole number; Add stays disabled until it is.
- Only ASCII digits parse. The app is English only (ADR-0018); another language with its own digits would revisit this.
- Whether `TextField(value:format:)` commits on iOS as reported stays unchecked: this decision doesn't depend on it.
