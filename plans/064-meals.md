# 064 Meals loop: plan a week in a minute, one tap to a right list, cook with messy hands

Goal (the user's): make mitlist the best household recipe manager and meal planner, by outcomes, not by copying anyone. Deepen what exists (recipes, cookbooks, meal plan, cook mode, plan to list); new feature areas are the user's call. Includes delight (small well-made moments, calm direction D-20) and the app working things out itself (on-device, explainable, easy to correct).

Branch `feat/064-meals` from a2f1d41eb. Build on 062 (recipe import), do not redo it.

## Teardown (2026-12-11)

Sources: app store listings, help docs, release notes, review sites (Reddit was not reachable from the research agent, so complaint counts lean on reviews and help docs). Competitors are named here only to compare outcomes.

| Job | Best today elsewhere | mitlist today (code walk) | Gap |
|---|---|---|---|
| Plan a week | Auto-fill a week from your own saved dinners; an AI planner that learns dislikes and time per day. Users complain of repetition ("same bowl 4 weeks running"). | Rolling 7 days, breakfast/lunch/dinner slots, 2 taps per dinner, picker in cache order with no suggestions; `cookUserId` exists but is never set. | No suggestions, no rotation, no use of history, purchases or who's home. |
| Plan to list | Merge by title + unit + category; plan edits update the list. Merging fails when units differ. | On the phone (D-33): merges by canonical id then name, converts mass/volume/count. But an amount-less ingredient becomes "2x salt", every tap makes a new English-named list, nothing checks the open list, skipped recipes are hidden, past days are included. | Wrong lines and duplicate lists. |
| Pantry | Receipt-scan or loyalty-card pantry; expiry tracking. People don't keep pantries up by hand. | Nothing. Purchase history (`PurchaseHistoryTable`, canonical id + time) and receipt purchases exist. | Infer "probably have it" from what was bought, no manual pantry. |
| Leftovers | "Plan as leftover", frozen-meal tracking; a "use up leftovers" search. | Nothing; `meal_plans.recipe_id NOT NULL`. | Schema call (see Calls). |
| Cook mode | Time detection with tap-to-start timers, timers visible everywhere, multiple recipes at once, voice next-step. Complaints: screen dims, ads over timers, paywalled cook mode. | Wakelock on, step timers in 5 languages, ingredients per step, mise en place. Bugs: matched steps drawn with `RichText` ignore system text size; timers silent outside the app; "(unscaled)" English; raw durations instead of motion tokens. | Text size, alarms outside the app, finish moment records nothing. |
| Scaling and units | Scale by servings, metric/imperial toggle; "scaling is not perfect" disclaimers. | Recipe page has no stepper and ignores planned servings; 1/3 shows "0.33", "0.5" in German, 1.5 eggs, 4 1/2 tsp never 1 1/2 tbsp. | Correct, readable amounts everywhere. |
| Library | Keywords, deep search, search by ingredient, ratings, duplicates are a top complaint. | Search filters only loaded pages (server `q` unused), no ingredient search, no household favourites or cook history, no duplicate check. | Search that finds everything; cooked history. |
| Household | Shared library across logins; nobody assigns who cooks. | private/household visibility, share links, household cookbooks; who cooks unused. | Who cooks, who's home. |
| Calendar | iCal feed out; nobody reads the household calendar back in. | Meals show on the calendar; tapping opens today's window not the tapped week; raw slot "dinner" untranslated; no add from a day; who's around unused by meals. | Calendar is a dead end for meals. |

Top complaints across the category (sources counted): paywalls and price rises (10), import fails (5), plan does not feed the list or duplicates don't merge (5), sync/data loss/offline (5), repetitive suggestions (5), rigid lists (5), screen dims or ads in cook mode (4), one platform only (4), lock-in on shutdown (3), missing unit conversion (3).

## Unfair advantages (what single-purpose apps cannot do)

1. Who is home tonight: the shared calendar's availability sets servings and marks nights for leftovers or easy meals.
2. What is already in the house without a pantry to maintain: list check-offs and receipt purchases record what was bought, linked to grocery items on device.
3. Merge by what an item is, not its text: canonical grocery ids, into the household's own offline list.
4. Free, offline-first, self-hostable, no paywall on cook mode or scaling, no lock-in.
5. Later: cooking as a chore (who cooks from the rotation), a meal's cost from receipt prices.

## Targets and baselines

| Target | How measured | Baseline | Now |
|---|---|---|---|
| Plan to list: wrong lines on a realistic week (7 dinners, open list has milk and onions, olive oil bought yesterday) | `test/meals/week_list_eval_test.dart` | 11 wrong, 2 duplicates | 0 wrong, 0 duplicates, 0 missing |
| Plan to list: new lists created per generate when a shopping list is open | same | 1 per tap | 0 (adds into the open list after a review) |
| Scaled amounts read right (gold set, 105 cases en/de) | `test/utils/recipe_quantity_gold_test.dart` | 49/105 (46.7%) | 105/105 (rules written by the same agent as the gold: held-out cases from someone else would make it mean more) |
| Recipe page shows planned servings | `recipe_detail_planned_servings_test.dart` | no | yes, with a stepper (44 dp, tooltips, fits German 360) |
| Ways to plan a recipe | code walk | 1 (meal plan picker) | 3 (picker, recipe page "Plan for dinner", calendar day "Plan a meal") |
| Taps to set a week's dinner servings right, 2 evenings someone away | `meal_plan_home_test.dart` | 9 | 1 |
| Meal type inferred on import (holdout precision / coverage) | `recipe_inference_gold_test.dart` | none | 98.5% / 88.9% |
| Tags a person types or removes per import (163 imports) | same | 1.30 | 0.10 |
| Search finds a recipe not yet loaded, by title or ingredient | `recipes_kitchen_header_test.dart` | no | yes |
| Taps to plan 7 empty dinners on the meal plan | `meal_plan_taps_test.dart` | 14 | 1 (Fill empty dinners, Undo in the toast) |
| Suggested recipe is the one picked, weeks 5-12 of a synthetic 12-week history (52 dinners) | `meal_suggestions_eval_test.dart` | top-3 6/52, mean rank 19.9 (cache order) | top-3 35/52, mean rank 4.2 (synthetic fixture, read as "rules work") |
| Cook mode step text follows system text size | `cook_mode_screen_test.dart` | no on matched steps | yes |

## Delight candidates, by how often a person meets them

1. Ingredient and list item icons (every list and recipe view): reuse the lists agent's item icon system when it lands (Heed).
2. Picking tonight's meal: suggestions with a short reason ("Not had in 3 weeks", "Uses the spinach from Tuesday").
3. Plan to list arrives merged: one toast "12 added to Groceries, 4 already there", no new list.
4. Servings follow who is home ("4 home tonight").
5. A week filling in: days enter with `ListEntrance`, reduced motion respected.
6. The cook-mode timer finishing: one haptic, the step's chip turns done, a notification when the app is in the background.
7. Amounts that read like a cook writes them (1/3 cup, 1 1/2 tbsp, 2 eggs).

## Worked out by the app (on device, explainable, correctable)

| Today the person... | The app will | Measure |
|---|---|---|
| Picks a recipe from an unordered list | Rank by household history (rotation, favourites), what was bought recently, time since last cooked; show the reason | top-3 hit rate on a history fixture |
| Sets servings per meal | Default from who is home that evening (calendar) and usual servings | taps saved |
| Removes salt, oil, what they bought yesterday from the list | Leave recently bought items and amount-less staples out, listed under "Probably have" with one tap to add back | wrong lines on the eval week |
| Tags recipes by hand | Meal type, cuisine and total time inferred on import (gold set from the 062 corpus titles) | accuracy on gold set |
| Chooses the slot | Infer the slot from the recipe's meal type | taps saved |

## Findable without poking around (newcomer walk, from code)

| Job | Way in today | Steps for a newcomer | Verdict |
|---|---|---|---|
| Cook mode | Recipe page, labelled "Cook" button at the bottom | 2 (recipe, Cook) | findable |
| Scaling | Only inside cook mode and the add-to-list sheet; the recipe page has no stepper | not findable on the recipe page | fix: stepper on the recipe page (A) |
| Shopping list from the plan | Icon-only cart in the meal plan app bar | found only by guessing the icon | fix: labelled "Shop for this week" in the week (A) |
| Plan a recipe from its page | None; only from the meal plan picker | not possible | fix: "Plan" from the recipe page (B, after A lands) |
| Import from a link or photo | Recipes tab, "Add recipe", then the choice of how to start | 2 | findable |
| Share a recipe | Share glyph in the recipe app bar, with tooltip | 2, glyph only | acceptable (platform glyph) |
| Cookbooks | Recipes tab tile once there are recipes; add a recipe via the overflow menu | add: overflow menu only | low frequency; leave |
| Meal plan | Recipes tab tile, Home "tonight", calendar meal tap | 2 | findable; calendar tap opened the wrong week (B) |

## Build order

A. Correctness the household hits weekly: plan to list (amount-less lines, count rounding, add to the open list, skip past days, localized name, skipped recipes shown, "probably have"); recipe page servings stepper with planned servings and readable amounts; cook mode text size, l10n, motion tokens.
B. Planning in a minute: ranked picker with reasons, "fill the week" from suggestions, servings from who's home, calendar opens the tapped week and adds a meal from a day.
C. Library: server search, ingredient search, cooked history.
D. Inference on import: meal type, cuisine, time.

## Scoreboard

- A2 amounts and cook mode: landed (3ba5153b6..07a53b564). `formatAmount` in `utils/recipe_quantity.dart`; finished timer chip turns done with one haptic per tick. Left: the add-to-list sheet still calls the old formatter through a one-line delegation; the full-screen timer flash is not calm.
- A1 plan to list: landed. `planList` in `utils/grocery_merge.dart`, review sheet `sheets/list_plan_review_sheet.dart`, labelled "Shop for this week" replaces the icon-only cart (2 taps to items, 1 was a blind write).
- B planner: landed. `utils/meal_suggestions.dart`, Suggested section with reasons, Fill empty dinners, calendar meal tap opens its week, localized slot fallback, Plan a meal from a calendar day.
- ItemIcon taken unchanged from feat/064-lists (c3f06d381); on merge, take the lists branch copy if they differ.
- Combined branch at 0bcb3c1f8 verified on ada: format clean, analyze no issues, 451 meals tests pass, gen-l10n identical.
- E2 servings from who is home: landed. `utils/meal_servings.dart` (`mealHome`, `newMealServings`), day lines "3 of 4 home · Jonas away", one-tap "Make it 3". Taps to set a week's dinner servings right with 2 evenings away: 9 before, 1 after. Lead change (22bcdfa23): a new meal keeps the household's usual servings and never plans for more than are home; "Make it N" only when a meal is planned for more than are home.
- E1 recipe page and cook polish: landed. ItemIcon on the recipe page, cook mode gather list and ingredients sheet, the add-to-list and week review sheets; "Plan for dinner" from the recipe page (`sheets/plan_recipe_sheet.dart`); add-to-list sheet scales from the recipe's own servings (root fix) and uses `formatAmount`; `formatScaledQuantity` deleted; timer finish is one haptic, a done chip and one toast naming the step (flash removed); five unused l10n keys removed; AGENTS.md meals notes.
- Combined branch at d8c87bc8d verified on ada: format clean, analyze no issues, 497 meals tests pass.
- ItemIcon misses 21 of 129 common recipe ingredients (sugar, olive oil, ginger, cumin...); sent to the lists agent on Heed T-24.
- D library: landed. `utils/recipe_inference.dart` infers meal type, cuisine and "quick" on device, each guess with the words behind it; on import they arrive as removable suggested chips in the household's tag spelling. Gold set `test/fixtures/recipe_inference_gold.json` (163 corpus recipes, 5 languages): meal type holdout precision 98.5% at 88.9% coverage, cuisine 100% (9 recipes), quick 100%; before: coverage 0. Tags typed or removed per import: 1.30 before, 0.10 after. Search: server `q` also matches ingredient names, tags and the link (same parameter; older apps and servers unaffected); the screen asks the server once typing rests; offline search reads saved ingredients. Duplicate line on import or save, by link or by name with 3 in 5 ingredients shared.
- Learning: a staple added anyway is remembered per household (`services/household_staples.dart`, SharedPreferences `staples_bought:<groupId>`) and starts ticked next time; unticking removes the lesson. On this device only.
- Lead fixes: recipe search took % and _ as wildcards (pre-existing, Go test first, 52636f76e); a 40-member house with a former member's calendar (D-55) checked in `meal_servings_test.dart`.
- Screenshots: before and after in /tmp/claude-1000/s/338431829971/scratchpad/ux-064-meals/{before,after}/ (harness uncommitted in .../harness/). Polish from them landed: today's heading in `primaryText`, "Make it N" on its own line (menus aligned: 285 vs 306 dp before, equal after), German 360 at 1.3x shows "Mahlzeit hinzufügen" in full, "Shop for this week" beside "Fill empty dinners" above the fold, cook mode's running chip tonal and rounded with a 1px edge, timer-done toast in the success tone. After shots re-rendered from the final tree.

## Final verification (ada, feat/064-meals at the commit after this one's parent)

- Flutter: `dart format --set-exit-if-changed lib test` 0 changed (824 files), `flutter analyze` no issues, `flutter test` 2378 passed, 2 skipped, 0 failed, gen-l10n output identical to the committed files.
- Go: gofmt clean, `go build`, `go vet` and `go test -p 1 ./...` with Postgres pass in every package.
- Not done: background timer alarms, leftovers, cooked history (see Calls); lessons from "Probably have" stay on one device.

## Calls for the user

- Leftovers and free-text meals ("eating out", "leftovers") need `meal_plans.recipe_id` nullable plus a note column. Recommendation: yes, plain SQL migration, older apps skip rows without a recipe.
- Cook-mode timers that alarm with the app in the background need a local notifications package and Android/iOS permission wiring. Recommendation: yes.
- Who cooks tonight from the chore rotation (cooking as a chore). Recommendation: later, after the planner lands.

## Wave 2 (D-57: the user approved the calls as recommended)

On new-main-fr 72e8abbf8. Migrations: 000112 `recipe_cooks`, 000113 meal plan entries (000107 to 000111 are other branches'; checked with `git ls-tree` on feat/064-chores, perf/064-scale, feat/067-daily-loop and fix/060-real-bugs before committing).

| Target | Before | After | How measured |
|---|---|---|---|
| Wrong lines on the week's list when the week has leftovers and a night out | 5 (leftovers read as the recipe again) | 0 | `test/meals/week_list_eval_test.dart`, leftovers + out week |
| Taps to plan eating out on Friday | not possible | 2 | widget test |
| Suggestions: meal cooked that night in the top 3 (household with 16 planned-but-not-cooked dinners) | 28/52 reading plans | 35/52 reading cooks (mean rank 7.52 → 4.23) | `test/utils/meal_suggestions_eval_test.dart`, `household_12w_cooks.json` |
| Cook timer heard with the phone locked or another app open | never | an alarm per running timer (inexact on Android 12+) | `test/screens/recipes/cook_mode_alarms_test.dart` (10) |
| Held-out amounts (130, written without seeing the rules) | 117/130 (ranges 0/8) | 127/130 | `recipe_quantity_heldout_test.dart` |
| Held-out amounts, sealed half (65, never looked at while fixing) | 57/65 | 62/65 | same, sealed rows |
| Held-out meal type, sealed half (precision / coverage) | 85.4% / 72.9% | 87.8% / 75.0% | `recipe_inference_heldout_test.dart` |
| Held-out cuisine, sealed half | 83.3% / 76.9% | 84.6% / 84.6% | same |

Notes on the numbers: the held-out sets are small (one recipe moves a sealed figure about 2 points); three sealed range lines were seen by accident during the fix, so "ranges 3/3" on the sealed half is not fully blind.

Bugs met on the way, each with a failing test first: deleting a recipe took the leftovers nights that reused it (now they stay, unnamed); leftovers and eating out offered "Cooked" after the entries and cooks branches met; a pending recipe edit dropped the total time.

Found, not fixed:
- An older app planning into a slot that holds a hidden leftovers or eating-out entry gets a 409 (the slot is taken); passes once the app updates.
- A cook recorded for a meal planned offline is sent before the meal, so the server keeps it unlinked from the meal (it still counts).
- German "gr." / "kl." are read as grams and teaspoons ("2 gr. Zwiebeln" is two big onions); English "T"/"t" cannot be told apart.
- A recipe imported offline shows one amount instead of a range until it syncs; the server's old meal-plan list generate (not used by the app, D-33) takes the low end.
- Meal type misses left on the seen half: vegetable sides, "mini croque", pannenkoeken, "croissant met roerei", hummus.

Later (user): shared Probably have, cook from the chore rotation. Rounding stays as is.
