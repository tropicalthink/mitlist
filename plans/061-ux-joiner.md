# 061 UX: joining a lived-in household (second pass)

Branch `ux/061-joiner` from ccdec1962. Lens: someone joining a household that already has months of content, on their first visit to each tab, plus the creator's empty-to-first-item moment. Driving feedback: the app feels overwhelming, worst on first use. Subtract first, then calm motion with the shared tokens.

## Findings, ranked

1. **A newcomer's Needs you showed housemates' chores.** A joiner with nothing assigned saw "Nothing on you yet", then two "Not your turn" rows for chores that belong to someone else, then the list row. The card said "needs you" and then showed things that did not. Fixed: Needs you keeps the person's own rows, and the house's chores stay on the Chores tab. This reverses the plans/048 stage 7 "show the house's turns" idea on Home (see calls). The "Here's what the house is working on" line now shows only when there is a row under it.
2. **Two buzzes for one moment.** Ticking a chore on Chores or in Needs you, confirming a payment in Needs you, and settling up on Money each played a haptic and then a toast that plays its own. `test/structure/one_haptic_per_toast_test.dart` missed these cases because the haptic sat a few lines above the toast, across an await or a dialog. Fixed: the test now follows the block to the toast, it failed on the 4 sites, and those sites now have one haptic each.
3. **Two solid buttons on Home.** On a creator's first list, "Invite someone" (from the quick start, or the solo invite card's Share) was solid next to the solid Quick add. Fixed: once Quick add is on Home, the quick start's step and the invite card are outline (Show code is ghost).
4. **The feed was one colour and said "You / Jo joined".** Every avatar was the same orange circle, so who-did-what could only be read from the names. The person's own join read as a third party's. Fixed: avatars are `MemberBadge`s with the household's member colours (the ones Money uses, kept distinct within the roster), and your own join reads "You joined · today".
5. **The households sheet was loud and slow.** It had a 2px ink rule, 2px orange borders on the initials, and a light orange check that is too faint for text contrast. Its open waited on a haptic. Picking the active household fired a switch anyway. Fixed: a hairline divider, 1px initials, the check in `primaryText`, the sheet opens at once, picking the active household just closes it, and a real switch ticks once (`selection`).
6. **Home that cannot load was alarming.** It showed a red alert box with a solid Retry. Fixed: the shared `LoadErrorState`, "Couldn't load your household" with an outline Retry, in 5 languages. The feed's error no longer says "hub".
7. **Chores opened onto other people's history.** "Done recently" was expanded, so a joiner's first view of Chores ended with 3 rows of what others did. Fixed: it starts folded to its header and count, and a tap opens it.
8. **"All notes" floated mid-row.** The Expanded and Flexible split the header in half, so the link sat at 50% width. Fixed: it sits at the end.
9. **Needs you jumped when a row left.** A chore ticked here, on Chores or by a housemate removed its row and the card snapped shorter. Fixed: the card folds shut (`MitlistAnimations.fast`, `easeMove`).
10. **Reduced motion broke size changes.** An `AnimatedSize` given `Duration.zero` re-dirties its own layout and fails. Opening the quick start's "Other ways to start" with animations off did that, and the odometer and running-low lines used the same pattern. Fixed: `widgets/motion_size.dart` (`MotionSize`) skips the animation when motion is off. It is used by the 4 sites.

## Counts per screen, before and after

| Screen | Before | After |
|---|---|---|
| Home, joiner, first visit (390 wide) | Needs you: title, zero state (2 lines), 3 rows (2 "Not your turn", Groceries), about 12 lines of text. Feed: 5 rows, one avatar colour, "You / Jo joined" | Needs you: title, zero state (2 lines), 1 row, about 6 lines. Feed: 5 rows in 3 member colours, "You joined" |
| Home, creator, first list | 2 solid buttons (Invite someone, Quick add) | 1 solid (Quick add); Invite someone is outline |
| Households sheet | 2px rule, 2px chip borders, faint check, open waits on a haptic | Hairline, 1px borders, readable check, opens at once |
| Home, cannot load | Red alert box, solid Retry | Shared error state, outline Retry |
| Chores, joiner | 4 open chores and 3 "Done recently" rows | 4 open chores and 1 folded "Done recently · 3" row |
| Haptics per moment | 2 at 4 sites | 1 |

Screenshots (not in the repo): `/tmp/claude-1000/s/338431829971/scratchpad/ux-061/joiner/before/` and `.../after/`, with the same file names (`home_1_joiner`, `home_2_joiner_de_360`, `home_3_joiner_dark`, `home_4_creator_first_list`, `home_5_error`, `home_6_switcher`, `chores_1_joiner`).

## What changed (commits)

- `97c6fe3cf` test(haptics): catch a haptic anywhere on the way to a toast that plays one
- `53b656859` fix(haptics): one buzz when a chore is done or a payment is confirmed
- `16d0b2003` test(home): a newcomer's Needs you shows no housemate's chores
- `af379e469` feat(home): a newcomer's Needs you leaves housemates' chores to the Chores tab
- `ee10b3800` test(home): the quick start's button steps back once Quick add is on Home
- `5340e0673` test(home): the solo invite card leaves the solid button to Quick add
- `5ddd8a25a` feat(home): one solid button on Home once the house is in use
- `b3b35daba` test(home): Home that cannot load uses the shared error state
- `18a837ecb` test(home): the feed says You joined and colours people as Money does
- `999a7f29d` test(home): the households sheet opens at once, is calm, and a switch ticks once
- `d22840f80` test(chores): Done recently starts folded
- `dd020b4f1` feat(home): Home that cannot load shows the shared error state
- `625473523` feat(home): the feed shows who did what in the colours Money uses
- `ea3123a79` feat(home): a calm households sheet that opens at once
- `0509f120e` test(home): check the quick start's two states in separate pumps
- `b56d40e83` feat(chores): Done recently starts folded
- `258e032b7` test(home): All notes sits at the end of the notes header
- `54265d8e4` test(home): a Needs you row that is dealt with folds the card shut
- `d11870745` test(home): with reduced motion the quick start's other ways open at once
- `bab813afc` fix(home): All notes sits at the end of the notes header
- `28ec77184` fix(motion): a size change under reduced motion lands at once instead of failing
- `537d38abb` feat(home): Needs you folds shut over a row that is dealt with

## Left, and calls for the user

1. **"Not your turn" on Home (plans/048 stage 7).** Recommendation: keep it removed. A joiner learns the rota on Chores, where "Everyone" shows whose turn each one is; on Home it read as work for them.
2. **Which household a tab belongs to.** Lists, Chores, Money and Calendar don't name the household, so a person in 2 or more households can't tell which one they are looking at. Recommendation: a small household name under the tab title, only for people in 2 or more households.
3. **The joiner's quick start bar** ("Quick start · 1 of 4") stays for one release, per 059, so its use can be measured before it is cut.
4. **Money's Settlements for someone who isn't part of any settlement** was not changed, because another agent is editing the Money screen at the same time.
5. **Pinwall's empty box for a household of one.** Recommendation: leave it. It is the only hint that the pinwall exists.
