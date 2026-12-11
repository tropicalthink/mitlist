# 061 UX pass 2: forms, recipe detail, scanner

Branch `ux/061-forms`. Feedback: the app is overwhelming, worst on first use.
Scope: expense sheet, chore creation, list creation, recipe creation, meal plan
add, recipe detail and cooking mode, the list scanner, receipt and recipe photo.

Screenshots (rendered on ada with the app's fonts; base = ccdec1962, after =
this branch): `/tmp/claude-1000/s/338431829971/scratchpad/ux-061/forms/before/`
and `.../after/`. Each scene has an English 390 wide, a German 360 wide
(`__de360`) and a dark (`__dark`) version.

## Findings, ranked (worst first)

1. **New recipe was a three-step wizard that started on the wrong path.**
   "Import from URL" was preselected, so a newcomer met an empty link field, a
   disabled "Fetch details" and a disabled "Next". Typing a recipe in took
   three pages and asked for notes, times, servings and tags before the first
   ingredient. Grey sample numbers (10, 20, 1) read as values already filled
   in. **Fixed** (2e6a8c460): pick how to start, with nothing preselected. Then
   one page holds the name, ingredients and steps. Notes, times, servings,
   tags and nutrition fold under "More details", with one Create button. A
   household of one has no share switch. The meal plan's link entry still
   opens on the link field (`startWithLink`).
2. **Chore sheet: four Order chips under the names on every new chore**, and
   the German label "Reihenfolge" broke mid-word in its 56dp column (a bug).
   **Fixed** (53a5b6ee6): the order sits behind "Change" under the sentence that
   already states it. Only a chore that rotates offers it. A label wider than
   the column now sits above its chips (measured, not a German special case).
3. **Recipe detail of a typed recipe opened on "Not set / Not set".**
   **Fixed** (b4ccb65ec): prep, cook and servings show only when set.
4. **List scanner promised more than it does and asked before it acted.** A
   store card came first. Then a hint card said it reads "a receipt, list,
   recipe, or chore reminder", but it reads shopping lists only. Its one
   button opened a camera-or-gallery sheet, so the camera was two taps away.
   **Fixed** (c7713711e): one true sentence, with Take a photo and Choose from
   gallery on the screen. The store is still asked on the review screen,
   where it changes the aisle order.
5. **"Custom" list type behaved exactly like To-do.** **Fixed** (1c03bbb73): a
   new list offers Shopping and To-do. A sheet opened with `initialType:
   custom` keeps it, and existing custom lists are untouched.
6. **Recipe editors showed "No ingredients yet" boxes and "0 ingredients"**
   above the empty field. **Fixed** (c7713711e).
7. **Import toast built English plurals by hand** ("5 ingredients, 3 steps"
   inside German text), in `_onScrape`. This is the recipe-import agent's area
   (062). I reported it and they are fixing it with an ICU key.

Walked and left as is:
- Expense sheet: already folded in 059.
- Meal plan add: two taps, the meal and servings chosen for you.
- Cooking mode (mise en place, then steps): one task per screen.
- Receipt flow: the photo goes straight into the expense sheet.
- Scan review: the store dropdown is useful there.

## Counts: what competes on screen, before and after

| Screen | Before | After |
|---|---|---|
| New recipe, first screen | 3 step markers, 3 cards (1 preselected), link field, Fetch, Next: 9 | 3 cards: 3 |
| Typing a recipe in | 3 pages, 14 fields and buttons, 2 Back/Next pairs | 1 page, 6 controls (title, 2 drafts, 2 adds, More details) + Create; 6 more folded |
| Chore sheet, shared household | Who 5 chips + Order 4 chips: 9 | Who 5 chips + Change: 6 |
| New list | 3 type chips | 2 |
| Recipe detail, typed recipe | 3 facts, 2 of them "Not set" | 1 fact (servings) |
| List scanner | store card, hint card, Scan button, then a 2-choice sheet: 2 taps to the camera | 1 sentence, 2 buttons: 1 tap |

## Calls for the user

- **There is no way to edit a recipe after creating it.** Recommendation: add
  "Edit" to the recipe menu and reuse the one-page form, which already takes
  initial values. This is a feature addition, so it is your call.
- **Retire the "custom" list type?** Recommendation: keep reading it, never
  offer it (done here). Folding existing custom lists into To-do needs a
  migration, and I would not do that in a UX pass.
- **The scanner screen exists only for lists.** Receipts start from Money and
  recipes from New recipe. Recommendation: keep it that way. The hint no
  longer suggests otherwise.

## Evidence

Each fix has a widget test that failed on base:
- `test/sheets/chore_creation_order_test.dart`
- `test/sheets/create_list_sheet_types_test.dart`
- `test/screens/recipes/recipe_detail_facts_test.dart`
- `test/screens/recipes/recipe_creation_one_page_test.dart`
- `test/screens/scanner/scanner_screen_test.dart`

Full verify on ada at c7713711e: `dart format` is clean and `flutter
analyze` reports infos only, none in changed files. `flutter test` has 2082
passing, 2 skipped and 2 failing. The 2 failures are the grocery-resolution
evals, which need `intelligence/ml/data/resolution_eval.jsonl`, and the
ada sync leaves `intelligence/` out. That is environmental, not a change
here.
