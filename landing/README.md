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
draws the real screens over a seeded household (en, de, es, fr; light and
dark), skipped unless `SITE_SHOTS=1`. Run it on the build server with the
clock fixed (the harness header says how), then convert:

```bash
node scripts/screens.mjs ../frontend/build/site_shots   # -> public/screens/<lang>/<name>-<theme>.webp
CHROME=/usr/bin/chromium node scripts/social-cards.mjs  # -> public/social/<lang>.png (1200x630)
```

Dutch pages use the English screens until the app speaks Dutch. A moment shows
its before screen and fades to the after screen once, when it scrolls into
view; with reduced motion, or without script, the after screen stays and
"Play again" still works.

Fonts: `scripts/build-fonts.sh` subsets the app's Inter and Space Grotesk into
`public/fonts/*.woff2` (Python fontTools with brotli).

## Launch configuration

- Shared launch facts, URLs, pricing, and contact addresses live in
  `src/data/site.ts`; do not hardcode copies in components.
- `/mobile-beta` collects the required testing-invitation consent and a separate,
  optional launch-updates consent. `/testing` remains available for old links.
- `scripts/capture-screenshots.mjs` opens a phone-sized Chrome on the live web
  app for store screenshots; pass `ipad` as the second argument for a
  13-inch iPad window (2064×2752 at 2×), the size App Store Connect requires.
  `npm run check:official-launch` fails while any `data-launch-placeholder`
  element remains in `HomePage.astro`.
- Localized homepages ship at `/en/`, `/de/`, `/es/`, `/fr/`, and `/nl/`.

## Commands

| Command           | Action                                  |
| :---------------- | :-------------------------------------- |
| `npm install`     | Install dependencies                    |
| `npm run dev`     | Dev server at `localhost:4321`          |
| `npm run build`   | Build to `./dist/`                      |
| `npm run preview` | Preview the production build            |

## Testing signup and feature board

The homepage and footer link to `https://feedback.mitlist.me` as the public
feedback-driven roadmap. The landing site does not fetch board data or need an
intake key.

Tester signups go straight to Cloudflare, not the mitlist API:
`POST https://reqtrack.tropicalthink.com/api/v1/intake/public/apps/mitlist-09ee/testers`
(Staffroom/reqtrack, override with `PUBLIC_TESTING_SIGNUP_URL` at build time).
The app slug is the public identifier there; the team works the list under
Apps → mitlist → Testers. No backend deploy is involved in a signup.

The form submits a Cloudflare Turnstile token in the request body when the
site is built with `PUBLIC_TURNSTILE_SITE_KEY` — the same site key as the web
app, whose widget's hostname list must include the landing host. The matching
secret lives in Staffroom's `TURNSTILE_SECRETS` Wrangler secret, keyed by the
app slug; an app with no entry rejects public signups. Attestation fails
closed, so the site key must be configured before relying on signups.

Before changing the public-beta wording to an official launch, replace every
screenshot marked `data-launch-placeholder` and run `npm run check:official-launch`.
