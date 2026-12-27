# mitlist: the brand

<img src="mark/lockup.svg" alt="mitlist" width="420">

**The trick to living together.**

The name, read as German, means "with a trick". A red squirrel buries its acorns for the winter, and when another squirrel is watching it only pretends to, and carries the acorn off behind its back. That is the squirrel here: it holds the household's acorn in both paws and smiles at you. The trick itself (acorn behind its back, an empty paw held out) is for telling the story, never for the mark.

Everything in this folder is made from one drawing, `tools/drawing.mjs`. Change the drawing, run the three scripts at the end of this page, and every icon follows.

## The mark

| | File | Use it |
|---|---|---|
| <img src="mark/squirrel.svg" width="72" alt=""> | `mark/squirrel.svg` | from 40 px up |
| <img src="mark/squirrel-small.svg" width="36" alt=""> | `mark/squirrel-small.svg`, `squirrel-small-trick.svg` | under 40 px: a bigger acorn, a face of dots. The second hides the acorn: the site's logo does it when pointed at |
| <img src="mark/acorn.svg" width="24" alt=""> | `mark/acorn.svg` | the acorn alone. In the app it is something given in thanks: for a chore somebody did, or beside a supporter's name; never a point or a coin, so never a number of them. On a page also a bullet |
| <img src="mark/pixels-16.svg" width="32" alt=""> | `mark/pixels-16.svg`, `pixels-24.svg` | exactly 16 or 24 px on a screen with one pixel per point (a browser tab); placed by hand |
| <img src="mark/squirrel-one-colour.svg" width="72" alt=""> | `mark/squirrel-one-colour.svg` | one ink: a stamp, an engraving, Android's themed icon. From 48 px up |
| <img src="mark/squirrel-glyph.svg" width="36" alt=""> | `mark/squirrel-glyph.svg` | one ink at 24 px: a notification's status bar, a badge |
| <img src="mark/squirrel-paper.svg" width="96" alt=""> | `mark/squirrel-paper.svg`, `mark/stage.html` | cut from paper, for a hero or a poster, from 200 px up; `stage.html` is the one that hides its acorn when you come from the right |
| <img src="mark/spinner.svg" width="48" alt=""> | `mark/spinner.svg`, `spinner-one-colour.svg`, `spinner-still.svg` | something is loading: the tail turns round the acorn. It moves by itself; one ink inside a solid button. From 16 px up |
| <img src="mark/lockup.svg" width="150" alt=""> | `mark/lockup.svg`, `wordmark.svg` (each also `-on-ink`) | the squirrel with the name; the name alone |

**Room.** On a page, leave one acorn's width free on every side. Inside an icon the squirrel fills 80 % of a square or rounded square and 75 % of a circle (`mark/app-icon-*.svg`); a maskable web icon keeps it inside a circle of 80 %.

**Grounds.** Paper `#FFFCF7`, the sheet `#F4ECDC`, or ink `#1A1714`. Never orange: it swallows an orange squirrel.

## The name and the line

- The name is always **mitlist**: lowercase, one word, also at the start of a sentence and in a title (decision D-116). The first dot of the drawn name is the squirrel's orange.
- The line is **The trick to living together.** (decision D-118). It stands under the name or as a headline, with its full stop. "With a trick." only explains the name and is never the line.
- In the other languages the line is written anew, never translated word for word: each plays with its own word the way the name does in German. German "List zum Mitleben.", Spanish "Lista para convivir.", French "Vivre ensemble, avec astuce.", Dutch "De lijst met een list." (decisions D-120 and D-121).

## Colours and type

| | | |
|---|---|---|
| Fur | `#F97316` | the app's one strong orange |
| Inside of the tail | `#D84410` | |
| Light of the tail | `#FF993B` | |
| Belly | `#FFE6BF` | |
| Acorn | `#FFBE52`, cap `#753015` | |
| Ink | `#221B17` on the squirrel, `#1A1714` as a ground | |
| Paper | `#FFFCF7`, sheet `#F4ECDC` | |

Space Grotesk for the name and titles, Inter for everything a person reads. Both are in `frontend/assets/fonts`.

## Motion

Four animations in `motion/` (Lottie, 512 x 512, 60 a second, no ground of their own). With reduced motion, show the first frame.

| File | What it does | Where |
|---|---|---|
| `squirrel-idle.json` | breathes, blinks, looks up, lifts the acorn for a bite; loops | where it keeps someone company |
| `squirrel-trick.json` | caught, hides the acorn, whistles, brings it back; once | the story of the name |
| `squirrel-empty-paw.json` | acorn behind its back, an empty paw; loops | "nothing here", outside the app |
| `squirrel-nibble.json` | holds the acorn at its mouth and bites; loops | a wait that lasts more than a moment |

A wait is told in three steps: nothing for the first moment, then the spinner (`tools/spinner.mjs` holds its whole motion as two functions of time, which the app copies and `motion/spinner.json` checks), and when a wait is long, the squirrel itself, nibbling.

## Never

- Recolour it, outline it, turn it, mirror it, stretch it or cut its tail off.
- Put it on orange, on a photograph or on a busy ground.
- Use the paper squirrel small, or the full drawing under 40 px.
- Let it speak. No speech bubbles, no jokes in its name: the app's voice stays plain.
- Put it in the app's empty or error states. Those are text and one action (decision D-20); the squirrel lives on the welcome screen, in About and in a long wait.
- Write the name any other way, or set "With a trick." as the line.

## Making it again

```sh
node brand/tools/build.mjs      # mark/ from the drawing
node brand/tools/motion.mjs     # motion/
node brand/tools/spinner.mjs    # the spinner's files
node brand/tools/terminal.mjs   # the squirrel that opens selfhost/install.sh and the helper's help
cd landing && node scripts/brand-icons.mjs && cd ../frontend && dart run flutter_launcher_icons
cd landing && node scripts/brand-site.mjs       # what the site and the feedback site draw
cd frontend && dart run tool/gen_brand_drawings.dart   # the app's copies of the drawings
```

The last line renders every icon of the site, the app and the stores (see the note in `frontend/pubspec.yaml` about two files the generator rewrites). `export/` holds what other places ask for: an account picture and Home Assistant's brand files.

Before the one-ink squirrel goes to a printer, a stamp maker or an engraver, print a proof: `cd landing && node scripts/print-proof.mjs` writes `brand/export/print-proof.html`, the marks at their real sizes. The one-ink files use an SVG mask; a tool that wants plain outlines (a plotter, an engraver) needs them flattened first, which nothing here does yet.
