# 062 Recipe import: fetch, process and work with recipe links

Goal (the user's): "how we fetch, process and work on recipe links: i want it to be soooo good no one can compete". Beat Paprika, Mela, Crouton, ReciMe, Pestle, Samsung Food, Mealie and Tandoor.

## Measure

- Corpus: `backend/internal/services/testdata/recipes/` (README there): 193 pages from 59 sites in en, de, fr, es, nl, fetched 2026-12-11. 183 saved (gzipped, 8 MB; kept on the build server in ~/mitlist-build/corpus/recipes, not in the repo); 10 refused a normal browser request (budgetbytes, sallysbakingaddiction: 403). Hand-checked gold per page.
- Scorer: `TestRecipeCorpus` (`recipe_corpus_test.go`), per field, per language, tune vs holdout (ids ending in an even number). Floors in `floors.json` only go up.
- Fetch probe: `TestRecipeFetchProbe` (live, opt-in) records time to first result and the failure class per URL.

Live probe from ada (the production server's network, first attempt only, one browser identity), 193 corpus links, 2026-12-11, load average 41: 182 imported, 6 fetched but no recipe found (lecker pages carry no structured data; two are roundups), 5 refused with 403 (smittenkitchen blocks the server's network; budgetbytes once). Time to first result for the 182: median 343 ms, p90 1.07 s (fetch plus parse). The server got through budgetbytes and sallysbakingaddiction, which refused the home connection.

Failure modes seen while building the corpus (desktop browser identity, home connection): allrecipes, seriouseats, simplyrecipes, cookieandkate, ah.nl, budgetbytes, sallysbakingaddiction answer 403; foodnetwork and delicious.com.au serve a JS challenge; kitchenstories, ricardocuisine and kiwilimon render their listings in JS; cookpad and smulweb refused or timed out. Structured data: 152 of 183 pages carry a JSON-LD Recipe, 28 WPRM, 5 Tasty, 25 Next.js app state, 16 none.

## Scoreboard (corpus, all pages)

183 saved pages (163 recipes, 20 non-recipes), five languages. Floors in testdata/recipes/floors.json follow "now". Final: the backend is unchanged since 1937348e0, so "now" is the branch's final score.

| metric | baseline (154ad9694) | now (1937348e0) |
|---|---|---|
| image | 0.976 | 0.976 |
| ing_amount | 0.902 | 0.973 |
| ing_line_exact | 0.527 | 0.889 |
| ing_line_precision | 0.803 | 0.980 |
| ing_line_recall | 0.940 | 0.982 |
| ing_name | 0.527 | 0.902 |
| ing_name_tokens | 0.770 | 0.947 |
| ing_note | 0.546 | 0.907 |
| ing_note_found | 0.000 | 0.925 |
| ing_range | 0.000 | 1.000 |
| ing_section | 0.565 | 0.954 |
| ing_unit | 0.756 | 0.963 |
| non_recipe_rejected | 0.300 | 1.000 |
| page_imported | 1.000 | 1.000 |
| servings | 0.871 | 0.926 |
| steps_count | 0.491 | 0.834 |
| steps_text | 0.831 | 0.938 |
| time_cook | 0.797 | 0.908 |
| time_prep | 0.865 | 0.976 |
| time_total | 0.172 | 0.883 |
| title | 0.687 | 0.945 |

Time to first result from the server (live probe, 182 of 193 links): median 343 ms, p90 1.07 s; parse alone median about 70 ms. A repeat import of a link is answered from the server's cache without a fetch.

## Plan, in order of measured gain

1. Ingredient lines (ing_line_exact 0.53): a tokenizing parser over one unit lexicon for five languages (amount, range, unit code, name, note).
2. Steps (steps_count 0.50): structured data is split into sentences by the merge picking the heuristic tier's text; keep the structured steps, drop junk.
3. Titles (0.70): site suffixes and "von <user>" / "Recette" decorations.
4. Non-recipe pages (0.28 rejected): roundups and indexes import as a recipe.
5. Times: no invented prep/cook split from the total; total kept.
6. Getting links in (app): share from Android, import from a link route, offline queue, several links at once.
7. Grocery link: resolve each ingredient to the household's canonical items on the device for add-to-list merging.

## Final verification (ada, 2cb8db8f7 plus formatting)

- Go: build, vet and `go test ./...` pass in every package.
- Flutter: gen-l10n clean, format clean, analyze 17 info notes (all older), `flutter test` 2147 passed, 14 skipped, 0 failed (with `intelligence/ml/data` synced, so the grocery tests run).
- Screenshots of the import flow, detail and cook mode (en/de, light/dark): `RECIPE_SHOTS=1` screenshot test.
- Seen in the screenshots, not fixed here: English ingredient names stay lowercase on the detail screen while German ones are capitalised; German "Zur Liste hinzufügen" wraps to two lines.

## Calls for the user

- Bot walls (decided, D-44): the Googlebot rung is removed; the fetcher asks as a desktop and then a phone browser, and a page that opens only for crawlers does not import. FlareSolverr stays opt-in and off by default.
- The corpus stores third-party pages in the repo for tests, as recipe-scrapers and Mealie do. Keep it, or move it out of the public mirror.
- iOS share extension: needs an App ID `me.mitlist.share` in App Group `group.me.mitlist`, its provisioning profiles in CI signing, a Share Extension target, and a choice of how it hands text to the app. Android share is built.
- `YOUTUBE_API_KEY` (optional): without it a YouTube link is read from its page, which YouTube refuses most servers, and then saves only title and picture. TikTok captions are read from the video's page (its public API returns none); Instagram and Facebook need a Meta app token and are not built.
- Migration 000106 may collide with another branch's migration at merge; renumber then.
