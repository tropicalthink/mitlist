# The website

[mitlist.me](https://mitlist.me), built with [Astro](https://astro.build): static pages in five languages, no client framework.

```bash
npm install
npm run dev          # localhost:4321
npm run build        # into dist/
npm run check:seo    # after a build
npm run indexnow     # after a publish: tells Bing and others what changed
```

## Rules

- **It says a thing once.** Before adding a sentence, check that a title, a screenshot or another section doesn't already say it.
- **It is one household.** The same four people are in the list, on the receipt, round the bins, in the week and in the price, and all parts read one list (`scripts/basket.ts`). A field of colour is always somebody's. A new part joins that household or stays off the page.
- **Each part works without script** and under reduced motion, plays itself at most once and stops when touched.
- **It looks like the app:** the tokens of `frontend/lib/theme/`, light and dark, one solid orange button per view.
- **Facts live in one place:** addresses, prices and contacts in `src/data/site.ts`, the home page's words in `src/data/home.ts`.
- English has no prefix (`/hosting/`); the others are under `/de/`, `/es/`, `/fr/` and `/nl/`. `www.mitlist.me` is a small Worker (`www/`) that redirects.

## Pictures, words and fonts

Every phone on the site shows the real app, drawn by `frontend/test/zz_site_shots` (run with `SITE_SHOTS=1`; its header says how). Then:

```bash
node scripts/screens.mjs ../frontend/build/site_shots   # public/screens/
CHROME=/usr/bin/chromium node scripts/social-cards.mjs  # public/social/
scripts/build-fonts.sh                                  # public/fonts/
```

The squirrel is drawn once, in `brand/tools/`. After a change there, `node scripts/brand-icons.mjs` renders the icons again and `node scripts/brand-site.mjs` writes what the pages draw themselves: the lockup and the still squirrel (`src/data/squirrel.ts`), the acting one (`src/scripts/squirrel-stage.js`), the 404 page's tab icons (the acorn behind its back), the lists' acorn bullet (`public/acorn.svg`) and `public/logo.png`. `node brand/tools/terminal.mjs` writes the terminal's squirrel into `selfhost/install.sh` and `selfhost/mitlist`. `CHROME=/usr/bin/chromium node scripts/store-pictures.mjs` renders the stores' feature graphic and first screenshot into `store/`.

The list finds things in `public/words.txt`, the 640 commonest of the app's names, made by `dart run tool/site_words.dart` in `frontend/`. `scripts/capture-screenshots.mjs` takes store screenshots from the live web app.
