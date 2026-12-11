# Recipe import corpus (plan 062)

Hand-checked gold for 183 pages from big recipe sites and blogs in en, de, fr, es and nl, fetched once on 2026-12-11 with a desktop browser identity. The saved pages themselves, like the saved captions and video posts, are other people's work and are not in the repo (D-45): they live on the build server in `~/mitlist-build/corpus/recipes/` (`pages/`, `captions/text/`, `posts/`), and `RECIPE_CORPUS_DIR=<that folder>` points the tests at them. Without it `TestRecipeCorpus`, `TestRecipeCaptionCorpus` and `TestVideoSourcesOnSavedAnswers` skip. `own/` holds small pages we wrote ourselves, one per parser tier (`TestRecipeOwnPages`), and `own/captions/` a few captions (`TestRecipeOwnCaptions`); `video_samples/` holds oEmbed and Data API answers we wrote (`recipe_video_sources_test.go`). So every path stays under test without the corpus. `TestRecipeCorpus` (`../../recipe_corpus_test.go`) scores the importer against the gold field by field and holds every score at or above `floors.json`. Raise a floor when the importer gets better; never lower one.

- `corpus.json`: one entry per page: id, site, lang, tags (jsonld, wprm, tasty, nextjs, blog, paywall), url, final_url, file. Entries with `blocked: true` refused the fetch (403 or a bot wall) and have no page.
- `pages/<id>.html.gz` (outside the repo, see above): the page as served, with styles, SVG, comments and inline scripts that mention no recipe word removed. Structured data and app-state scripts are kept.
- `gold/<id>.json`: what a person sees on the page. `images` lists the page's declared pictures (og:image, twitter:image, the JSON-LD recipe's images); the importer's picture must be one of them.
- Pages whose id ends in an even number are the holdout: a rule tuned on the other pages must hold there.

Run on the build server: `RECIPE_CORPUS_DIR=<folder> go test ./internal/services/ -run TestRecipeCorpus -v` prints the scoreboard; `RECIPE_CORPUS_REPORT=<file>` writes every miss. `RECIPE_FETCH_PROBE=<file> go test -run TestRecipeFetchProbe` fetches every corpus URL once, live (run it rarely).

## Gold rules

The gold describes what a person sees on the page, never what a parser outputs. The visible page is the truth; the page's JSON-LD only fills what the visible text did not show (times, yield).

You write the hand-checked truth ("gold") for recipe web pages. A scorer compares our importer's output to your gold, so gold must describe what a person sees on the page, never what any parser would output. Do not run or read the importer code.


Each page has gold/<id>.json, exactly this shape (UTF-8, 2-space indent, keys in this order):

{
  "id": "chefkoch-1",
  "is_recipe": true,
  "title": "Spaghetti Carbonara",
  "servings": 4,
  "yield_text": "4 Portionen",
  "prep_minutes": 15,
  "cook_minutes": 20,
  "total_minutes": 35,
  "ingredients": [
    {"raw": "200 g Spaghetti", "amount": 200, "amount_max": null, "unit": "g", "name": "Spaghetti", "note": "", "section": ""}
  ],
  "steps": ["Bring a large pot of salted water to a boil.", "..."]
}

Rules
- is_recipe: false for pages that are not one recipe: roundups/collections ("25 easy dinners"), articles, how-to guides with no ingredient list, error/consent pages. Then write only id, is_recipe, title and a "reason" string; nothing else.
- title: the recipe's name as the page shows it (H1 usually), without site suffixes (" | BBC Good Food", " - Chefkoch", " Recipe" stays only if it's part of the H1).
- servings: the number of servings/portions/pieces the recipe makes, as a number (e.g. "Serves 4-6" -> 4, "12 cookies" -> 12, "1 loaf" -> 1). null when the page gives none. yield_text: the yield as the page writes it ("Serves 4-6", "4 Portionen"); "" when none.
- prep_minutes / cook_minutes / total_minutes: as the page states them, converted to minutes. null for any the page does not state. Never derive one from the others.
- ingredients: every ingredient line in page order, including all sub-recipes. Do NOT include section headers as lines; instead put the header text (e.g. "For the sauce", "Für den Teig", "Pour la pâte") in "section" of each line under it ("" when none).
  - raw: the line as shown, whitespace collapsed, no bullet characters.
  - amount: the number, as a decimal (1/2 -> 0.5, "1 1/2" -> 1.5, "½" -> 0.5, "1,5" -> 1.5). Ranges "1-2" / "1 to 2" / "1 à 2": amount = low, amount_max = high. null when there is no number ("salt to taste", "a pinch of salt" -> amount null... but "1 pinch" -> 1). "a"/"an"/"ein"/"une"/"un"/"een" before a unit counts as 1 ("a pinch of salt" -> amount 1, unit "pinch").
  - unit: a canonical code from this list, whatever the page's language: g, kg, mg, oz, lb, ml, cl, dl, l, tsp, tbsp, cup, fl oz, pint, quart, pinch, dash, drop, splash, clove, piece, slice, can, jar, pack, bunch, sprig, stalk, head, leaf, handful, knob, stick, sheet, fillet, bottle, cube, bag, box, container, glass, cm, inch, ear, bulb, scoop, envelope. Mapping examples: EL/Essl./eetlepel/el/c. à soupe/c.à.s/cs/cuillère à soupe/cucharada/cda -> tbsp; TL/Teel./theelepel/tl/c. à café/c.à.c/cc/cucharadita/cdta -> tsp; Prise/Messerspitze/snufje/mespuntje/pincée/pizca -> pinch; Zehe/teen/teentje/gousse/diente -> clove; Stück/Stk./stuk/pièce/pieza/unidad -> piece; Dose/blik/boîte/lata -> can; Päckchen/Pck./Packung/zakje/pak/sachet/paquet/sobre -> pack; Bund/bos/bosje/botte/manojo -> bunch; Zweig/takje/brin/ramita -> sprig; Scheibe/plak/tranche/rebanada/loncha/rodaja -> slice; Becher -> container; Glas (jar of)/pot/bocal/tarro -> jar; Tasse/kopje/tasse/taza -> cup; Schuss/scheutje/trait/chorrito -> splash; Würfel (Hefe, Brühe)/blokje/cube/cubito/pastilla -> cube; Handvoll/handje/poignée/puñado -> handful; Blatt/blaadje/feuille/hoja -> leaf; verre/vaso/glas (glass of) -> glass. A size like "large"/"groß"/"grande" is NOT a unit. No unit -> "". A unit not in the list: use its plain English singular noun.
  - name: the ingredient as it would go on a shopping list, in the page's language, keeping words that change which product you buy ("red onion", "unsalted butter", "brown sugar", "Schlagsahne", "dried oregano", "fresh parsley", "canned chickpeas"). Strip the amount, the unit, "of"/"de"/"d'"/"van" linking words after a unit, and everything that is preparation or a remark.
  - note: everything that is preparation, size or a remark, joined with ", " in page order: "finely chopped", "large", "at room temperature", "divided", "plus more for serving", "optional", "to taste", "(about 2 cups)", "14 oz". Without parentheses. "" when none. Example: "1 (14 oz) can diced tomatoes, drained" -> amount 1, unit "can", name "diced tomatoes", note "14 oz, drained". Example: "2 große Zwiebeln, fein gewürfelt" -> amount 2, unit "", name "Zwiebeln", note "große, fein gewürfelt". Example: "Salz und Pfeffer" -> amount null, unit "", name "Salz und Pfeffer", note "". Example: "3 cups (375g) all-purpose flour, spooned and leveled" -> amount 3, unit "cup", name "all-purpose flour", note "375g, spooned and leveled".
- steps: the method as the page shows it, one string per step, in order. Strip "Step 1", "1.", "Schritt 1" numbering. Do not include section headers ("For the sauce:") as steps. Do not include tips, notes, nutrition or "watch the video". If the page writes the method as paragraphs without numbering, each paragraph is one step.

