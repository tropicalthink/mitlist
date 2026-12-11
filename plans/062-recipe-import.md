# 062 Recipe import: fetch, process and work with recipe links

Goal (the user's): "how we fetch, process and work on recipe links: i want it to be soooo good no one can compete". Beat Paprika, Mela, Crouton, ReciMe, Pestle, Samsung Food, Mealie and Tandoor.

## Measure

- Corpus: `backend/internal/services/testdata/recipes/` (README there): 193 pages from 59 sites in en, de, fr, es, nl, fetched 2026-12-11. 183 saved (gzipped, 8 MB); 10 refused a normal browser request (budgetbytes, sallysbakingaddiction: 403). Hand-checked gold per page.
- Scorer: `TestRecipeCorpus` (`recipe_corpus_test.go`), per field, per language, tune vs holdout (ids ending in an even number). Floors in `floors.json` only go up.
- Fetch probe: `TestRecipeFetchProbe` (live, opt-in) records time to first result and the failure class per URL.

Live probe from ada (the production server's network, first attempt only, one browser identity), 193 corpus links, 2026-12-11, load average 41: 182 imported, 6 fetched but no recipe found (lecker pages carry no structured data; two are roundups), 5 refused with 403 (smittenkitchen blocks the server's network; budgetbytes once). Time to first result for the 182: median 343 ms, p90 1.07 s (fetch plus parse). The server got through budgetbytes and sallysbakingaddiction, which refused the home connection.

Failure modes seen while building the corpus (desktop browser identity, home connection): allrecipes, seriouseats, simplyrecipes, cookieandkate, ah.nl, budgetbytes, sallysbakingaddiction answer 403; foodnetwork and delicious.com.au serve a JS challenge; kitchenstories, ricardocuisine and kiwilimon render their listings in JS; cookpad and smulweb refused or timed out. Structured data: 152 of 183 pages carry a JSON-LD Recipe, 28 WPRM, 5 Tasty, 25 Next.js app state, 16 none.

## Scoreboard (corpus, all pages)

183 saved pages (163 recipes, 20 non-recipes), five languages. Floors in testdata/recipes/floors.json follow "now".

| metric | baseline (183 pages, ccdec196) | now (47ecba295) |
|---|---|---|
| image | 0.976 | 0.976 |
| ing_amount | 0.896 | 0.935 |
| ing_line_exact | 0.521 | 0.855 |
| ing_line_precision | 0.798 | 0.848 |
| ing_line_recall | 0.934 | 0.940 |
| ing_name | 0.522 | 0.863 |
| ing_name_tokens | 0.767 | 0.906 |
| ing_note | 0.540 | 0.867 |
| ing_note_found | 0.000 | 0.917 |
| ing_range | 0.000 | 1.000 |
| ing_section | 0.562 | 0.913 |
| ing_unit | 0.750 | 0.921 |
| non_recipe_rejected | 0.300 | 1.000 |
| page_imported | 1.000 | 1.000 |
| servings | 0.871 | 0.896 |
| steps_count | 0.491 | 0.834 |
| steps_text | 0.832 | 0.938 |
| time_cook | 0.797 | 0.902 |
| time_prep | 0.865 | 0.969 |
| time_total | 0.172 | 0.877 |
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

## Calls for the user

- Bot walls: the fetcher impersonates Googlebot as its last user agent and can route through FlareSolverr. Impersonating a crawler misstates who is asking; recommended: remove the Googlebot rung, keep FlareSolverr off by default.
- The corpus stores third-party pages in the repo for tests, as recipe-scrapers and Mealie do. Keep it, or move it out of the public mirror.
