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
2. **Dutch:** the app speaks Dutch (`app_nl.arb`). The harness simply had no Dutch household, so it now has one ("havermelk" typed in the list), and Dutch pages use the Dutch screens.
3. **Google Play badge:** the official badge, see below. The iPhone beta stays a text link ("iPhone? Join the beta").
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
