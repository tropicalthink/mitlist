# 065: the website, calm

Decision D-47: rework the site in `landing/` (Astro, Cloudflare Pages, mitlist.me) to the app's principles: calm, delightful, smart, connected.
Branch `feat/065-website` from a2f1d41eb. Built and measured on ada in a capped container (`mitlist-build-web-065`, 2 CPUs, 2 GB).
Screenshots (not in the repo): `/tmp/claude-1000/s/338431829971/scratchpad/web-065/before/` and `.../after/`, desktop 1440 and phone 390, light and dark.

## Audit (base a2f1d41eb)

What the home page says, top to bottom: beta stamp, "One shared place for the life you manage together.", two buttons, a drawn cork board, a black proof ribbon, three phone screenshots on an orange band, six numbered feature boxes, three workflow rows on a black band, a drawn scanner phone, an orange-700 sync band, a pricing board, three trust boxes, a sky-blue roadmap band, five FAQ rows, a black closing band. 703 words; 10,481 px tall at 1440, 12,498 px at 390.

Findings, worst first:

1. **The site shows a different app.** The hero is a hand-drawn cork board (tape, pins, emoji, an uppercase OVERDUE stamp) and the scanner section is a drawn phone. The app keeps cork on the pinwall board only. The six screenshots date from 2026-09, before the calm pass (plans/051): 2px ink borders, offset shadows, boxed rows. A visitor who signs up meets a quieter app than the one advertised.
2. **Loud.** Six full-bleed colour bands (orange twice, ink three times, sky blue), offset shadows on every button, card, phone and grid, 2px ink borders around every group, uppercase in the stamp, the "SAVE 37% YEARLY" badge and the footer headings. Everything competes.
3. **Calls to action compete.** The first desktop view has three buttons, two of them solid orange ("Open mitlist" in the header and in the hero). The page has five solid orange buttons. On a phone the header loses its links and its button and keeps only the language picker.
4. **Smart and connected are told, not shown.** Nothing shows the app working something out (an item finding its aisle, a receipt filling an expense, a chore turn passing on). The links between lists, meals, money and the calendar are three text rows.
5. **The same thing three times.** The proof ribbon repeats the hero note; the screenshot band, the feature boxes and the workflow rows each list the features again.
6. **One typeface for everything.** Space Grotesk sets body text too; the app uses it for titles only and Inter for reading. It ships as a 133 KB TTF, not WOFF2, not subset, pulled from `frontend/assets/fonts` by a relative path.
7. **Social previews do not render.** `og:image` is `social-card.svg`; Facebook, LinkedIn, X, WhatsApp and Slack do not show SVG previews. One English card serves all five languages.
8. **Dead weight.** `Pinwall.astro` (671 lines, the drawn board), `StoreBadges.astro` and `FeatureBoardLink.astro` (imported nowhere) and `ConsoleEgg.astro` (an inline script on every page, legal pages included).
9. **No structured data** for search (no `SoftwareApplication` JSON-LD).

What already works and stays: static output, no client framework, five languages with hreflang and a language cookie, a sitemap, dark mode through `prefers-color-scheme`, reduced motion respected, skip link, 44 px targets, the legal and info pages' content and links.

### Measured (Lighthouse 12, local static server on ada, Cloudflare beacon blocked)

| Page | Mode | Perf | A11y | Best pr. | SEO | LCP | CLS | Weight |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| /en/ | mobile | 95 | 100 | 100 | 100 | 2.6 s | 0 | 355 KiB |
| /en/ | desktop | 99 | 100 | 100 | 100 | 0.6 s | 0.073 | 395 KiB |
| /privacy | mobile | 97 | 100 | 100 | 100 | 2.1 s | 0.004 | 188 KiB |
| /privacy | desktop | 100 | 100 | 100 | 100 | 0.5 s | 0.02 | 188 KiB |

Transfer per home view (Chromium, all images scrolled in): 476 KB, 12 requests, of which images 273 KB and the font 133 KB. Legal pages: 166 to 186 KB, 133 KB of it the font. The rebuild must not lose any of these scores.

### How the leading household and list apps present themselves (fetched 2026-12-11)

| App | Hero line | First-view actions | Visuals | Proof |
| --- | --- | --- | --- | --- |
| Cozi | "Family Calendar App and Organizer" / "The whole family. Finally in sync." | 2 (button + store badges) | real screens + family photo | 4.8 from 400K ratings, TV and press logos, testimonials, prices on page |
| AnyList | "One app for stress-free shopping, cooking, and meal planning." | store badges | real screens, alternating story then a grid | press quotes |
| Bring! | "The easiest shopping list to share" | 3 (two stores + QR) | real screens | "20 million users", testimonials |
| Splitwise | "Less stress when sharing expenses with anyone." | 4 | phone images | press quotes, testimonials |
| Flatastic | "Make living together a breeze!" | 4 | illustrations and screens | media logos, testimonials |

Every one leads with a plain benefit and real screens; their proof is numbers, ratings and press that mitlist does not have and must not invent. None shows the app thinking for you. mitlist's proof is what it is: open source, self-hostable, the scanner on the phone, offline-first, no ads.

## The new structure

Calm: the app's tokens (`frontend/lib/theme/`): surface `#FFFCF7` / `#1A1714`, text `#1A1714` / `#FFFCF7`, secondary text `#5A5147` / `#DCD6C7`, hairlines `#DCD6C7` / `#453D36`, controls `#766C60` / `#988F80`, accent text `#C2410C` / `#FB923C`, one solid orange `#F97316` button with an ink label and the 2px ink border per view. Space Grotesk for titles, Inter for reading, both WOFF2 and subset. Square containers, no offset shadows, no colour bands, sentence case. Motion from `theme/animations.dart` (200 ms enter, 30 ms stagger, ease-enter `cubic-bezier(.25,1,.5,1)`), off under `prefers-reduced-motion`.

1. **Header**: wordmark, three anchors, language, "Open mitlist" as an outline button (the hero owns the solid one). Phones keep the outline button.
2. **Hero**: the headline the site has, the intro, one solid "Open mitlist", the official Google Play badge and an "iPhone? Join the beta" text link, the availability line. Beside it a real list screen: an item typed in the add line becomes a row under its aisle with its icon, once, when the page settles; a "Play again" button replays it.
3. **It works things out (smart)**: three real before/after moments, each played once in view: an item finds its aisle and icon; a receipt fills an expense and splits it; a ticked chore passes its turn to the next person.
4. **One household (connected)**: the three workflows the site has (meals to the list, the shop to an expense, the week in one calendar) beside the real meal plan, money and calendar screens.
5. **Everything in one place**: the six features as plain rows in one surface.
6. **On your terms (proof)**: scanning on the phone, offline, open source, self-hosting, no ads, each with its link (source, docs, hosting, privacy).
7. **Pricing**: free up to four, Premium for larger households, the same facts and footnote, no badge.
8. **Questions**: the FAQ as plain rows.
9. **Closing**: one line and one solid "Open mitlist".

Screens come from `frontend/test/zz_site_shots/` (SITE_SHOTS=1), rendered by Flutter on ada with seeded data in en, de, es, fr, light and dark; Dutch pages use the English screens because the app has no Dutch yet. Info and legal pages keep their text and links and take the calm styles. Social cards become 1200x630 PNGs, one per language. JSON-LD `SoftwareApplication` with the prices the site states.

Removed: the drawn cork hero, the drawn scanner, the proof ribbon, the colour bands, `StoreBadges`, `FeatureBoardLink`, `ConsoleEgg`.

## Result

Built and measured the same way as the audit (Lighthouse 12, one run each, ada at a load average near 80, so treat a few points of performance and TBT as noise).

| Page | Mode | Perf | A11y | Best pr. | SEO | LCP | CLS | Weight |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| /en/ | mobile | 95 → 98 | 100 | 100 | 100 | 2.6 → 1.9 s | 0 → 0 | 355 → 355 KiB |
| /en/ | desktop | 99 → 100 | 100 | 100 | 100 | 0.6 → 0.4 s | 0.073 → 0 | 395 → 355 KiB |
| /de/ | mobile | (not measured) → 99 | 100 | 100 | 100 | 1.8 s | 0 | 377 KiB |
| /privacy | mobile | 97 → 99 | 100 | 100 | 100 | 2.1 → 1.6 s | 0.004 → 0 | 188 → 90 KiB |
| /privacy | desktop | 100 → 100 | 100 | 100 | 100 | 0.5 → 0.4 s | 0.02 → 0 | 188 → 90 KiB |

Transfer per home view with every image scrolled in: 476 → 351 KB (fonts 133 → 47 KB, images 273 → 263 KB). Home page height: 10,481 → 7,309 px at 1440, 12,498 → 9,296 px at 390. Legal and info pages: about 90 KB, half of before. No JavaScript file; the moments script is inline and small.

Keyboard (scripted Tab walk on /en/): every link, the language picker, the three "Play again" buttons, the scrollable workflow row and the FAQ items take focus in reading order, each with a 2 px outline. The moments start on the before screen and end on the after screen 1.2 s after they come into view; under reduced motion they stay on the after screen.

## Calls (answered 2026-12-11)

1. **The app first, then a redraw.** Two things were wrong, and they had different causes:
   - The English dates and "€44.16" came from the harness, not the app: it skipped `IntlLocaleScope`, which the app puts in `MaterialApp.builder`. The harness now wraps its screens the same way and sets the phone's locale to the page's language.
   - The app's own number bugs (list prices and amounts, expense prefills, ratings, storage sizes) went to feat/068-languages (Heed T-29). The grocery side (English aisle keys, odd matches like Hafermilch → Perch) went to the lists agent.
   - The screens were redrawn with the fixed harness on 2026-12-11 (`669defabd`): dates and totals now follow each language, and Dutch is included. One more redraw is due once those two fixes are in.
   - Redrawn again on 2026-12-12 from a scratch merge of feat/064-lists (`a694277eb`) and feat/068-languages (`19ce83651`). Fixed: receipt amounts in the reader's format ("18,02"), the stray Dutch suggestions (Verbena, Meatloaf), aisle keys. The harness now loads Noto Color Emoji, as an Android phone draws the new item pictures. Still wrong in the app, handed to their owners: the wide space before € in "you owe" (monospace), German expense rows cutting the category, Dutch "havermelk" giving the German "Hafermilch", yoghurt drawn as an ice cream, and the list title cut once the undo arrow shows ("Boodschap…", "2 vo…").
   - Final redraw on 2026-12-12 with the fixes for those five (languages ce632fe2e, 728b96782; lists b366cf43c, e274f2850, 834abda1c): all five are gone. Held back at the previous screens, still wrong: Spanish and French cherry tomatoes drawn as cherries and Spanish spaghetti with no picture (lists screens), French "Hay Milk" and "Condensed Milk" in English among the suggestions, and French "1 tâches sur 4 en cours sont pour toi" (chores after).
   - Last redraw on 2026-12-12 with lists 3db36de60, bee8b01f0 and languages 42822b85c, 6a6f1ecb3, d6b7e43a8: every screen in all five languages checked by eye, nothing held back; social cards rebuilt.
2. **Dutch:** the app speaks Dutch (`app_nl.arb`). The harness simply had no Dutch household, so it now has one ("havermelk" typed in the list), and Dutch pages use the Dutch screens.
3. **Google Play badge:** the official badge, see below. The iPhone beta stays a text link ("iPhone? Join the beta"). *Replaced 2026-12-24 (user): the ways to get mitlist are one list with the app's checkbox, pen tick and spring (`GetList.astro`); the badge files are gone.*
4. The cork-board hero and the console easter egg stay out.
5. The moment wording is confirmed.
6. The harness stays, gated by `SITE_SHOTS=1`. Its header says how to pin the clock.

## Google Play badge

- **Source:** Google's badge files at `https://play.google.com/intl/en_us/badges/static/images/badges/<lang>_badge_web_generic.png`, for en, de, es, fr and nl, downloaded 2026-12-11. `https://play.google.com/intl/en_us/badges/` now redirects to the Partner Marketing Hub's "Lockups, icons & badges" page (`https://partnermarketinghub.withgoogle.com/brands/google-play/google-play/lockups-icons-badges/#badges`), which carries the rules.
- **Stored as:** `landing/public/badges/google-play/<lang>.png`. The artwork is unchanged; only the English file's transparent margin was trimmed (`magick -trim`), so all five sit at the same height.
- **Rules followed:**
  - The "Get it on Google Play" badge is used to drive downloads, not a lockup.
  - It is in the page's language.
  - It is shown 48px tall (the minimum is 28px).
  - Clear space is a quarter of its height (12px) on every side but the column edge.
  - It sits on a solid background, with no recolouring or rearranging.
  - There is no App Store badge, so size parity does not come up.
  - It links to the store listing (`site.playStoreUrl`).
- **Attribution:** the hub page asks for none. Google's earlier badge terms asked for "Google Play and the Google Play logo are trademarks of Google LLC." where possible, so the footer carries that line in each language.
- **Where it appears:** under the hero's button on the home page, and on /mobile-beta in place of the old "Get it on Google Play" button.

## SEO (2026-12-11)

### What people search for
Source: Google Autocomplete (`suggestqueries.google.com/complete/search?client=firefox&hl=<lang>&gl=<country>&q=<seed>`, fetched 2026-12-11, gl us/de/es/fr/nl). Autocomplete shows what people type, not volumes; it is the free, checkable signal. Full answers are in the session scratchpad, not the repo.

| Language | Phrases that complete (seed → completions) |
|---|---|
| en | shared shopping list app (free, android and iphone); split bills app (free); splitwise alternative (free, open source); chore app for roommates (best, free); meal planner app (with recipes and grocery list); family organizer app (free); self hosted shopping list (app, reddit); self hosted family calendar app |
| de | gemeinsame einkaufsliste (app, iphone, online); einkaufsliste app teilen; putzplan app (kostenlos, für paare, wg); wg app (kostenlos, putzplan, haushalt); kosten teilen app (wg kosten teilen app); essensplaner app (familie, mit einkaufsliste); familienplaner app (für mehrere personen); haushalts app (für paare); splitwise alternative (kostenlos, ohne anmeldung) |
| es | lista de la compra compartida (app, iphone); app lista de la compra compartida gratis; app tareas del hogar (compartidas, en familia); reparto de tareas (domésticas, en casa); gastos compartidos app (pareja, gratis); dividir gastos app; planificador de comidas (semanal, app gratis); app piso compartido; alternativa a splitwise |
| fr | liste de courses partagée (en ligne, iphone, gratuite); application liste de courses partagée; partage tâches ménagères application; répartition des tâches ménagères (couple, famille); application dépenses partagées / communes; alternative tricount (libre, open source); alternative splitwise; application colocation; planning repas semaine (famille) |
| nl | gedeelde boodschappenlijst (app, maken, iphone); boodschappenlijst app delen / zonder reclame; schoonmaakrooster (studentenhuis app, huis app); taakverdeling huishouden (schema); kosten delen app; weekmenu app (boodschappenlijst); gezinsplanner app (gratis); huishoud app gezin; splitwise / tricount alternatief |

"Household app" in English completes to appliances; nobody types it. German "WG" and Dutch "studentenhuis" are the flatshare words; "Haushaltsbuch" is budgeting, not us.

### Target phrases per page
The words are used where they describe the page honestly; no lists of keywords, no claims we can't back (no ratings, no user counts, no "best").

| Page | en | de | es | fr | nl |
|---|---|---|---|---|---|
| Home (title) | shared shopping list, chores, bills app | gemeinsame Einkaufsliste, Putzplan, Kosten teilen | lista de la compra compartida, tareas, gastos | liste de courses partagée, tâches, dépenses | gedeelde boodschappenlijst, taken, kosten |
| Home (description, features) | flatmates, couples, families; chore rotation; split bills; meal planner; household calendar | WG, Paare, Familien; Putzplan im Wechsel; Essensplaner; Haushaltskalender | pisos compartidos, parejas, familias; reparto de tareas; gastos compartidos; planificador de comidas | colocation, couple, famille; tâches ménagères en rotation; planning repas | studentenhuis, stel, gezin; schoonmaakrooster; kosten delen; weekmenu |
| Mobile beta | app for Android and iPhone | App für Android und iPhone, Haushalts-App | app para Android y iPhone | application pour Android et iPhone | app voor Android en iPhone, huishoud-app |
| Hosting | hosted or self-hosted household app, Docker Compose, reverse proxy | Haushalts-App selbst hosten, Self-Hosting, Reverse Proxy | app del hogar, self-hosted, autoalojado, proxy inverso | application du foyer, auto-hébergée, reverse proxy | huishoud-app, zelf hosten, reverse proxy |
| Transparency | how free hosting is paid for | wie das kostenlose Hosting bezahlt wird | cómo se paga el alojamiento gratuito | comment l’hébergement gratuit est payé | hoe gratis hosting betaald wordt |
| Security | report a security issue | Sicherheitslücke melden | informar de una vulnerabilidad | signaler une faille de sécurité | een beveiligingsprobleem melden |
| Legal (en/de only) | the page's own name (privacy policy, terms) | Datenschutzerklärung, Impressum, AGB | | | |

Not targeted on purpose: "splitwise/tricount alternative" (a comparison page would need a fair, checked comparison; a call below).

### What the site does now
- Every page: one title and description (unique, 20–65 / 50–165 characters), one h1, no skipped heading levels, alt text on every image, `html lang`, a canonical to itself.
- URLs end in a slash (`trailingSlash: 'always'`): Cloudflare Pages answers `/hosting` with a 308 to `/hosting/`, so the old canonicals, hreflang and sitemap all pointed at redirects.
- Languages: hreflang for all five plus x-default on home and mobile beta; Terms/AGB and Privacy/Datenschutz are paired; the footer links each language as a plain link (it was a select box crawlers can't follow).
- `/` and `/mobile-beta/` are the x-default pages: English content, canonical to themselves, and a small script sends a visitor whose browser or saved choice is another language to that page. Crawlers get a 200 page with links to every language, not a redirect.
- `sitemap.xml` lists the 21 indexable pages with their alternates; `robots.txt` points to it; unknown paths get a 404 page (noindex, links to each language's home) with status 404 (they returned the home page with 200); `/testing` 301s to `/mobile-beta/`.
- Structured data on the home pages: one `@graph` with Organization, WebSite, SoftwareApplication (free offer, AGPL licence, Play download) and FAQPage from the visible questions. validator.schema.org: 0 errors, 0 warnings (en, de, nl). Google shows neither as a rich result for us: software rich results need ratings or reviews (we have none and won't invent them), and FAQ results are limited to government and health sites since 2023. The data still describes the site to search engines.
- Open Graph and X cards per language: title, description, canonical url, 1200x630 card in the page's language, image alt, og:locale with alternates.
- Internal links: the scanner note links privacy; pricing links hosting and transparency; the self-host row links hosting.
- `_headers` (written by `scripts/headers.mjs` after each build): CSP with the inline scripts by hash plus Cloudflare analytics, Turnstile and the signup endpoint; HSTS (no preload), nosniff, X-Frame-Options DENY, Referrer-Policy, COOP, Permissions-Policy; immutable caching for `/_astro/*`. Checked under `wrangler pages dev`: no CSP violations on any page type, the tester signup posts with its Turnstile token and shows its success line, `/nope` is 404.
- `npm run check:seo` checks all of the above on `dist/` (titles, descriptions, headings, alt, canonicals, reciprocal hreflang, OG/X tags and card sizes, JSON-LD parses, internal links answer 200, sitemap matches the pages).

### Lighthouse before and after
Lighthouse 12 on ada (`mitlist-build-web-065-seo`, 2 CPUs), local static server without compression, mobile emulation unless marked; 23 runs each.

| | Performance | Accessibility | Best practices | SEO | LCP | CLS |
|---|---|---|---|---|---|---|
| Before (e4dd05b3b) | 83–99 (`/` 83, `/fr/` 83) | 100 | 96 | 100 | 1.7–3.0 s | 0, en desktop 0.063 |
| After | 94–100 (`/` 98, `/fr/` 98) | 100 | 96 | 100 | 1.7–2.9 s | 0 everywhere |

Best practices stays 96 only because the analytics beacon refuses a localhost origin. The 404 page is not scored (Lighthouse refuses non-200 pages), which is right. A full-page scroll on a phone viewport measured CLS 0.012 on /en/ with the moments animating, 0 on /de/ and the beta page. Lighthouse SEO was already 100; what it doesn't check (redirecting canonicals, hreflang, the 200 on unknown paths, the sitemap) was the real gap.

### Calls (only the user can do these)
1. **Google Search Console**: https://search.google.com/search-console → Add property → Domain → `mitlist.me` → copy the TXT record → Cloudflare dashboard → mitlist.me → DNS → Add record, type TXT, name `@`, content the copied value → back in Search Console, Verify. Then Sitemaps → enter `sitemap.xml` → Submit. After the redeploy, URL inspection → `https://mitlist.me/de/` → Request indexing (repeat for es, fr, nl).
2. **Bing Webmaster Tools**: https://www.bing.com/webmasters → sign in → Import from Google Search Console (after step 1; brings the site and sitemap), or Add site `https://mitlist.me/` → verify with the DNS CNAME it shows, added in Cloudflare DNS the same way → Sitemaps → `https://mitlist.me/sitemap.xml`. Bing also feeds DuckDuckGo and Ecosia.
3. ~~Google Business Profile~~: answered no.
4. ~~Translate hosting, transparency and security~~: answered yes, done (see below).
5. ~~A "Splitwise / Tricount alternative" page~~: answered "skip for now".

### Info pages in five languages (2026-12-11)
- /{de,es,fr,nl}/{hosting,transparency,security}/, with the same facts in every language. /hosting/, /transparency/ and /security/ stay English and are the x-default pages: like / and /mobile-beta/, they send a browser set to another language to its page.
- Words: the app's, from the 068 glossary (household Haushalt/hogar/foyer/huishouden; receipt Beleg/tique/ticket/bon; phone Handy/teléfono; nl klusjes, registreren, melding; fr appuyer). The sign-in screen's "Choose your server" is quoted as each app says it. Self-hosting words are the ones self-hosters type: Docker Compose, Reverse Proxy, reverse proxy, proxy inverso, self-hosted, auto-hébergé, zelf hosten. Register: D-56 (2026-12-11) has the site address the reader as the app does, du / tu / tú / je, on every de, fr, es and nl page; the German AGB, Datenschutz and Impressum stay formal (Sie) until the user says otherwise, since they are the binding text. The header's Docs link opens docs/SELF_HOSTING.md on the GitHub mirror until docs.mitlist.me exists (D-56).
- English corrected first against docs/SELF_HOSTING.md: the page said a self-host needs S3 storage and that "apps can point directly at your server". It now says what the guide says: Docker Compose, attachments on disk or any S3-compatible store, no quota unless set (root .env.example sets MAX_STORAGE_PER_GROUP_GB=0), prebuilt amd64/arm64 images, open/invite/closed sign-up, HTTPS through Caddy, a reverse proxy or a tunnel, "Choose your server", the opt-in push relay; the button opens docs/SELF_HOSTING.md on GitHub (it opened a README anchor).
- Privacy and terms exist in English and German only; es/fr/nl pages say so next to the link.
- The home page's self-host row linked docs.mitlist.me, which answers 522 (the header's "Docs" link still does; not fixed here). It now opens the hosting page in the reader's language.
- `npm run check:seo`: 36 pages, no problems. Under `wrangler pages dev`: no CSP violations on the new pages, language detection lands on /de/hosting/ etc., /hosting redirects to /hosting/.
- Lighthouse (same setup as above), 12 runs: performance 99–100, accessibility 100, best practices 96 (the analytics beacon on localhost), SEO 100, LCP 1.2–1.7 s mobile, CLS 0.

## One address per page (2026-12-24)
- English pages have no prefix (`/`, `/hosting/`); `/en/…` answers 301. Before, `/` and `/en/` held the same text, each with itself as the canonical, so search engines had to choose.
- `www.mitlist.me` answered 522 (a wildcard DNS record with nothing behind it); a small Worker (`landing/www/`) now sends it to the same address on mitlist.me. `mitlist.pages.dev` says noindex.
- Hosting titles lead with what self-hosters type ("self-hosted shopping list"). Info pages carry a BreadcrumbList. `npm run indexnow` tells Bing and others about a publish.
- The footer no longer links status.mitlist.me (522, no status page exists) and no longer carries Google's trademark line (the badge is gone); the Impressum names the trademark.

## Half the words (2026-12-24)
- "Too much blabla": the home page went from 696 to about 360 words. The FAQ is gone (all five answers stood elsewhere on the page) with its FAQPage data, which gave no rich result anyway; intros that repeated their title are gone; features and terms are one line each.
- Pricing asks "How many of you live together?" (`HouseholdPrice.astro`) instead of showing two price blocks.

## One household, working (2026-12-24)
- "I want it to feel like it was built by a studio": the page showed screenshots of the app in one repeated layout. It now is a household you can use: a list with the app's words and pictures, a receipt split by tapping, a chore wheel that turns, a week that shops for itself. All read one list, so each shows what was done in the others.
- Colour has one meaning: a field is in the ink of the person it is about. The one solid orange field is the end of the page.
- The app's real screens moved from the hero into one rail that carries the feature list. The before/after screens and "Play again" are gone.
- Header: the language is two letters over the system's menu; the line under the header appears once something scrolls beneath it.
