# mitlist landing

Marketing site for mitlist, built with [Astro](https://astro.build): static
pages, no client framework, one small script for the moments. It follows the
app's calm direction (plans/051, plans/065): the tokens of
`frontend/lib/theme/` (warm paper, ink, one solid orange button per view with
the 2px ink border, hairlines for everything else), Space Grotesk for titles and
Inter for reading, sentence case, no offset shadows, light and dark through
`prefers-color-scheme`.

## Structure

```
src/
├── layouts/Layout.astro      # head: fonts, meta, hreflang, social card
├── components/
│   ├── HomePage.astro        # the home page in every language
│   ├── Phone.astro           # a real app screen; with `before`, a moment
│   └── Screen.astro          # one screen, light and dark
├── data/
│   ├── home.ts               # home page copy, five languages
│   ├── screens.ts            # which app screens exist, per language
│   └── site.ts               # URLs, prices, contacts
└── styles/global.css         # tokens and base styles
```

## Real app screens

Every phone on the site is the app itself. `frontend/test/zz_site_shots`
draws the real screens over a seeded household (en, de, es, fr, nl; light
and dark), skipped unless `SITE_SHOTS=1`. Run it on the build server with the
clock fixed (the harness header says how), then convert:

```bash
node scripts/screens.mjs ../frontend/build/site_shots   # -> public/screens/<lang>/<name>-<theme>.webp
CHROME=/usr/bin/chromium node scripts/social-cards.mjs  # -> public/social/<lang>.png (1200x630)
```

A moment shows
its before screen and fades to the after screen once, when it scrolls into
view; with reduced motion, or without script, the after screen stays and
"Play again" still works.

Fonts: `scripts/build-fonts.sh` subsets the app's Inter and Space Grotesk into
`public/fonts/*.woff2` (Python fontTools with brotli).

## Launch configuration

- Shared launch facts, URLs, pricing, and contact addresses live in
  `src/data/site.ts`; do not hardcode copies in components.
- The ways to get mitlist (browser, Google Play, TestFlight, self-host) are one
  list, `GetList.astro`, on the home and download pages. Its pen tick and spring
  are the app's, worked out at build time in `src/data/pen.ts`; a phone's own
  line comes first.
- The price is a question, `HouseholdPrice.astro`: eight seats, four free, and the
  split to the cent from the fifth. Amounts come from `site.price` and `home.ts`.
- The home page says a thing once. Before adding a sentence, check that a title,
  a screenshot or another section does not already say it.
- `/mobile-beta` is the download page: Google Play (`playStoreUrl`) and the
  public TestFlight beta (`testFlightUrl`). It has no form and collects nothing.
  `/testing` remains available for old links.
- `scripts/capture-screenshots.mjs` opens a phone-sized Chrome on the live web
  app for store screenshots; pass `ipad` as the second argument for a
  13-inch iPad window (2064×2752 at 2×), the size App Store Connect requires.
  `npm run check:official-launch` fails while any `data-launch-placeholder`
  element remains in `HomePage.astro`.
- English pages have no prefix (`/`, `/hosting/`); the others are under `/de/`,
  `/es/`, `/fr/` and `/nl/`. `/en/…` redirects, so each text has one address.
- `www.mitlist.me` is a small Worker (`www/`) that redirects to `mitlist.me`.
- After a publish, `npm run indexnow` tells Bing and others what changed.

## Commands

| Command           | Action                                  |
| :---------------- | :-------------------------------------- |
| `npm install`     | Install dependencies                    |
| `npm run dev`     | Dev server at `localhost:4321`          |
| `npm run build`   | Build to `./dist/`                      |
| `npm run preview` | Preview the production build            |

## Feature board

The homepage and footer link to `https://feedback.mitlist.me` as the public
feedback-driven roadmap. The landing site does not fetch board data or need an
intake key.

The site takes no tester signups: both apps install from a public link. People
who signed up earlier are still listed in Staffroom under Apps → mitlist →
Testers.

Before changing the public-beta wording to an official launch, replace every
screenshot marked `data-launch-placeholder` and run `npm run check:official-launch`.
