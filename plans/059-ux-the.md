# 059: UX of the shared layer (motion, states, controls, entry flows)

Audit, 2026-12-11, at `872fbb48`. Area: navigation and page/sheet transitions, the bottom nav, dialogs, toasts, loading/skeleton/empty/error states, pull to refresh, the haptics policy, the motion tokens, plus sign-in, sign-up, onboarding, invites/joining and You. Plans 051 and 052 (round 2) already reworked how these screens look; this pass is about how they move and answer.

Labels: **code** means read in the source, **test** means shown by a widget test, **inferred** means a judgment.

## Findings, ranked by how often a person hits them and how much they hurt

### 1. Rows 5 to 12 of every list arrive blank, then pop in at 0.6 s (code, test)
`ListEntrance` (Lists, Chores, Money timeline, Recipes, Cookbooks) staggers rows by `staggerOffset` (150 ms) inside one 600 ms window. Row 4 starts at 600 ms, so rows 4 to 11 get `Interval(1.0, 1.0)`: invisible for the whole window, then all at once. The first four fade in over 600 ms. On a phone that shows 10 to 16 rows, most of the screen pops after a visible blank, every time a tab first loads. Rows rebuilt by a `ListView.builder` after scrolling back up replay the entrance.
Fix: each row enters over `listItemEnter` (200 ms), the next `listStagger` (30 ms) later, a row built while the list is scrolled appears at once.

### 2. Reduced motion is ignored by every page push, sheet and dialog (code, test)
Only the auth crossfade checks `disableAnimations`. `mitlistPageTransitions` (all platforms), `showAppDialog` (fade + scale, 300 ms) and `showAppBottomSheet` (300 ms slide) animate regardless. PRODUCT.md claims reduced motion "is already supported in the animation system", which is true for widgets but not for navigation, the most frequent motion in the app.
Fix: the transitions, the dialog and the sheet show their content at once when the person turned animations off. The dialog also leaves faster than it arrives (`easeExit`, `fast`), like the rest of the tokens say exits should.

### 3. AppButton is not a button to a keyboard or a screen reader (code, test)
`AppButton` is a `GestureDetector` over a box. Text buttons carry no button role and no enabled state, so TalkBack/VoiceOver read "Sign in" as plain text and a disabled "Create" sounds the same as an enabled one. It cannot take focus, so on the web build Tab skips every primary button (sign in, sign up, join) and a keyboard user cannot press one. Every screen uses it.
Fix: button semantics with enabled state, focusable, Enter and Space press it, a visible focus ring.

### 4. Skeleton, error and content swap with a hard cut (code)
Home, My households and the other screens switch between skeleton, error and content with a ternary, so the page jumps from grey blocks to content in one frame. Not wrong, but it is the moment a person watches most.
Fix: a shared `LoadSwitcher` (crossfade over `fast`, none with reduced motion), used on Home and My households first.

### 5. Home has a second error design with an orange Retry (code)
When Home cannot load it shows a red `AppAlert` and a solid orange "Retry", while every other tab uses `LoadErrorState` (what failed, why, a quiet Retry). The orange claims the one solid button for a retry.
Fix: Home uses `LoadErrorState`.

### 6. Joining a household fires confetti, a Lottie check and a 700 ms staged reveal (code)
The join success throws three seconds of confetti (also with reduced motion on, it plays before the check), then reveals name, subtitle, members and button in steps over 700 ms before "Open" can be read. PRODUCT.md says calm and no gamification; D-20 took decoration out of the entry flows. Pasting a code buzzes twice (`Haptics.light()` and the success toast's own haptic); the structure test only looks for success/failure haptics.
Fix: no confetti; the check and the household arrive together over `medium`; reduced motion shows them at once; one haptic per paste, and the structure test covers every tier.

### 7. A tab tap plays an impact, not a selection tick (code)
`MitlistBottomNav` calls `Haptics.light()`; `utils/haptics.dart` says a tab change is `selection()`. iOS and Android tab bars give at most a selection tick.
Fix: `Haptics.selection()`.

### 8. Motion numbers live in the screens (code)
`Duration(milliseconds: ...)` and `Curves.*` appear 40 times outside `theme/animations.dart` (join sheet 350/700, invite sheet 600/450/240, reset and verify hold 650 ms where sign-in holds `authSuccessHold` 250 ms, coach mark 250/200, dialog `Curves.easeOut`). The same moment feels different on each screen, and every site repeats `disableAnimations ? Duration.zero : x`.
Fix: `MitlistAnimations.resolve(context, d)` for the reduced-motion rule; the entry-flow sites move to tokens. Sites in other areas are listed for their owners, not changed.

### 9. Smaller notes (code, inferred)
- Pull to refresh gives no haptic at the trigger point, which iOS people expect from the system control. Left: RefreshIndicator has no hook at the threshold, and a haptic on release would come late.
- Toasts use the SnackBar's own entrance; it slides 250 ms even with reduced motion (inferred from Flutter's source; not changed here).
- The settle-up confetti on Money has the same calm question as finding 6 (Money's owner).
- The auth crossfade comment still talks about a cork board (gone since D-20).

## The design system and PRODUCT.md, critiqued
- **The tokens had no list rhythm, only a page rhythm.** `entrance` (600 ms) and `staggerOffset` (150 ms) describe a hero reveal, not a list of 15 groceries. A list should be readable in about a quarter second. Replaced by `listItemEnter` and `listStagger`.
- **Reduced motion was a widget-by-widget habit, not a rule.** Every author had to remember the ternary, and the most common motion (navigation) was missed. `MitlistAnimations.resolve` is the one place; AGENTS.md now says so.
- **PRODUCT.md overstated reduced-motion support.** Corrected.
- **AGENTS.md had no motion or haptics rule at all.** Added: durations and curves only from `theme/animations.dart`, exits faster than entrances, reduced motion through `resolve`, one haptic per moment from `utils/haptics.dart`, no celebrations (confetti) in calm screens.
- **AppButton was a picture of a button.** The design system's own component missed the platform's button contract (role, focus, keys). Material's buttons give that for free; ours must too.

## Done in this pass
See the report in the commit log of branch `ux/059-motion-entry` and the frame strips in `/tmp/claude-1000/s/338431829971/scratchpad/ux-059/motion-entry/`.
