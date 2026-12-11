# 062 Recipe import: fetch, process and work with recipe links

Goal (the user's): "how we fetch, process and work on recipe links: i want it to be soooo good no one can compete". Beat Paprika, Mela, Crouton, ReciMe, Pestle, Samsung Food, Mealie and Tandoor.

## Measure

- Corpus: `backend/internal/services/testdata/recipes/` (README there): 193 pages from 59 sites in en, de, fr, es, nl, fetched 2026-12-11. 183 saved (gzipped, 8 MB); 10 refused a normal browser request (budgetbytes, sallysbakingaddiction: 403). Hand-checked gold per page.
- Scorer: `TestRecipeCorpus` (`recipe_corpus_test.go`), per field, per language, tune vs holdout (ids ending in an even number). Floors in `floors.json` only go up.
- Fetch probe: `TestRecipeFetchProbe` (live, opt-in) records time to first result and the failure class per URL.

Live probe from ada (the production server's network, first attempt only, one browser identity), 193 corpus links, 2026-12-11, load average 41: 182 imported, 6 fetched but no recipe found (lecker pages carry no structured data; two are roundups), 5 refused with 403 (smittenkitchen blocks the server's network; budgetbytes once). Time to first result for the 182: median 343 ms, p90 1.07 s (fetch plus parse). The server got through budgetbytes and sallysbakingaddiction, which refused the home connection.

Failure modes seen while building the corpus (desktop browser identity, home connection): allrecipes, seriouseats, simplyrecipes, cookieandkate, ah.nl, budgetbytes, sallysbakingaddiction answer 403; foodnetwork and delicious.com.au serve a JS challenge; kitchenstories, ricardocuisine and kiwilimon render their listings in JS; cookpad and smulweb refused or timed out. Structured data: 152 of 183 pages carry a JSON-LD Recipe, 28 WPRM, 5 Tasty, 25 Next.js app state, 16 none.

## Scoreboard (corpus, all pages)

Baseline at df12d1115 (169 pages with gold, 151 recipes):

| metric | baseline |
|---|---|
| image | 0.974 |
| ing_amount | 0.900 |
| ing_line_exact | 0.531 |
| ing_line_precision | 0.818 |
| ing_line_recall | 0.941 |
| ing_name | 0.532 |
| ing_name_tokens | 0.774 |
| ing_note | 0.554 |
| ing_note_found | 0.000 |
| ing_range | 0.000 |
| ing_section | 0.563 |
| ing_unit | 0.754 |
| non_recipe_rejected | 0.278 |
| page_imported | 1.000 |
| servings | 0.881 |
| steps_count | 0.497 |
| steps_text | 0.832 |
| time_cook | 0.808 |
| time_prep | 0.881 |
| time_total | 0.179 |
| title | 0.702 |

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
