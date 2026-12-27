# What draws mitlist in a browser

Flutter paints everything itself. In a browser it uses CanvasKit for that, which is
Skia compiled to WebAssembly: 1.5 MB, half of a first visit. A browser has all it takes
to draw this app already. This folder is a small stand-in for CanvasKit, about 25 KB,
that answers Flutter's calls with the browser's own canvas and its own text.

Flutter does not know. It looks for `window.flutterCanvasKit` before it fetches the
real one, and finds this. Phones have nothing to do with any of it.

## How it comes to the page

- `node web_engine/build.mjs` puts `src/` together into `web/engine.js`. Run it after
  every change and commit the file: building mitlist needs no Node.
- `tool/finish_web_build.dart` gives it an address with its hash and writes into the page
  what decides (`_askForFiles`): a browser that lacks something the engine cannot do
  without gets CanvasKit, and so does one where the engine did not come.
- `MITLIST_WEB_ENGINE=canvaskit` on the web server puts everybody back on CanvasKit
  without a new build (docs/release-runbook.md, section 8).
- `flutter run -d chrome` draws with CanvasKit. To see ours, finish a build and serve it
  with `tool/serve_web_build.mjs` (`--engine canvaskit` for the other).

## What is where

| | |
| --- | --- |
| `index.js` | the object Flutter gets, and the few things that are nothing here (memory, font managers) |
| `canvas.js` | the canvas, the recorder that keeps a drawing to draw it again, layers |
| `paint.js`, `filters.js`, `shaders.js`, `shadow.js` | how a shape is filled: colours, mixing, blur, gradients, the shadow under a card |
| `path.js`, `matrix.js` | shapes and where they go; `path.js` also cuts a piece out of a stroke, for ink that draws itself |
| `runtime.js` | the app's three shaders, run on a small WebGL canvas |
| `surface.js`, `animated.js` | canvases, pictures, moving pictures |
| `paragraph.js` | lays out and writes text, and answers what Flutter asks about it: the caret, a selection, the word under a finger |
| `fonts.js` | reads what a font file says of itself (heights, features) and measures letters |
| `breaks.js`, `bidi.js` | where a line may end, and text from right to left |

## Text comes out the same

A line that breaks elsewhere moves everything under it, and Flutter's own tests know only
CanvasKit. So the engine does not take the browser's word for where a text ends: it
measures single letters and pairs at the font's full size, once each, and adds them up as
Skia does, with Skia's rounding. That gives CanvasKit's widths and heights to a fiftieth
of a pixel, in every browser.

## What is not the same

- CanvasKit moves the edges of letters onto whole pixels up and down (FreeType's light
  hinting). A browser asked for exact widths does not: letters look a little softer on a
  screen with large pixels, and nobody can tell on a phone.
- Letters our fonts lack (Greek, Arabic, Chinese, emoji a person types) come from the
  device, as on every other page, instead of from Google's servers.
- The word a double tap picks is the browser's idea of a word. In Firefox and Safari that
  is an e-mail address up to the "@".
- In Safari a space between figures of one width is a quarter of a pixel narrower, and
  letters are not moved together across a space in titles ("s T", about a pixel).
- Not there at all: coloured triangles (`drawVertices`), and shaders that read pictures.
  `calls.txt` lists everything Flutter could ask for and what becomes of it.

## Held by

- `test/web/engine_test.dart` (in every test run): `web/engine.js` belongs to the sources,
  stays small, and a Flutter upgrade calls nothing that `calls.txt` does not know.
- In a browser, against the real CanvasKit; run them after a change here and with a new
  Flutter. They need Chromium and playwright-core, and `--engine firefox` or `webkit`
  tries the others:

  ```
  export CHROMIUM=/usr/bin/chromium PLAYWRIGHT=<path of playwright-core>
  node web_engine/test/calls.mjs      # everything calls.txt says is there
  node web_engine/test/text.mjs       # the app's own words in five languages and made-up ones: every line, height and caret
  node web_engine/test/draw.mjs       # scenes of everything the app draws, by picture
  node tool/lived_in/engines.mjs ...  # whole screens, drawn by both (see its top)
  ```
