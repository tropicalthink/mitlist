// Writes what the site draws from the squirrel (brand/tools/kit.mjs) besides its icons (brand-icons.mjs):
// the lockup of the header and footer, the paper squirrel of the hero (a still drawing in the page, and the
// sheets and the script that make it act once the page is up), the squirrel of the page that is not there, the
// tab icons with the acorn hidden, a list's bullet, and the logo search engines are given. Run it after the drawing changes; its files are in git.
//
//   cd landing && node scripts/brand-site.mjs
import sharp from "sharp";
import { writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import * as K from "../../brand/tools/kit.mjs";

const landing = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const write = async (rel, data) => { await writeFile(path.join(landing, rel), data); console.log("wrote", rel); };
const made = "// Made by scripts/brand-site.mjs from brand/tools; change the drawing there, not this file.\n";
const text = (value) => JSON.stringify(value);

// ---- Inline drawings (src/components/Lockup.astro, HeroSquirrel.astro, src/pages/404.astro) ----
// The name takes the page's text colour, so it is ink on paper and paper on ink.
const { defs, sheets, script } = K.stage();
// The small squirrel of a logo hides its acorn while the logo is pointed at: what only one of the two poses has
// is in a group, and the page's styles show one or the other (Lockup.astro).
const piece = K.smallParts(), group = (name, inner) => `<g class="${name}">${inner}</g>`;
const either = piece.tail + group("sq-gone", piece.hidden) + piece.body + group("sq-nut", piece.nut) + group("sq-paws", piece.paws) + group("sq-gone", piece.empty);
await write("src/data/squirrel.ts", made + [
  "/** The squirrel with the name. Under 40 px high: the small squirrel, with both poses in it (sq-nut and sq-paws, or sq-gone). */",
  `export const lockup = { box: ${text(K.LOCKUPBOX)}, small: ${text(K.lockup("currentColor", either))}, full: ${text(K.lockup("currentColor"))} };`,
  "/** The name alone. */",
  `export const wordmark = { box: ${text(K.WORDBOX)}, art: ${text(K.wordmark("currentColor"))} };`,
  "/** Cut from paper: the filters its sheets need, once a page; the squirrel standing still; and the trick (the acorn behind its back, an empty paw held out) for the page that is not there. */",
  `export const paper = { box: ${text(K.PAPERBOX)}, filters: ${text(defs)}, still: ${text(K.paperSheets())}, trick: ${text(K.paperSheets(true))} };`,
].join("\n") + "\n");

// The feature-request site (feedback/) is a project of its own, so it gets the lockup as a file of its own.
await write("../feedback/src/lib/lockup.ts", made + `export const lockup = { box: ${text(K.LOCKUPBOX)}, art: ${text(K.lockup("currentColor", either))} };\n`
  + `/** The squirrel alone: the whole drawing for the front page, small beside a notice, and the trick (the acorn behind its back, an empty paw) for a page that is not there. */\nexport const squirrel = { box: ${text(K.BOX)}, full: ${text(K.mark())}, small: ${text(K.small())}, trick: ${text(K.trick())} };\n`);

// The acting squirrel is brand/tools/stage.js as it is, made a function the page calls when it has time.
const open = "(() => {", close = "})();";
const body = script.trim();
if (!body.startsWith(open) || !body.endsWith(close)) throw new Error("brand/tools/stage.js is no longer one function called at once");
await write("src/scripts/squirrel-stage.js", made + "// @ts-nocheck\n"
  + `/** The sheets of the paper squirrel; they go into the element with id "stage" before act(). */\nexport const sheets = ${text(sheets)};\n`
  + "/** Come from the right and the acorn is gone; come from the left and you catch it. */\nexport function act() {" + body.slice(open.length, -close.length) + "}\n");

// ---- Pictures ----
const png = (inner, size, box = K.BOX, crisp = false) =>
  sharp(Buffer.from(K.svg(box, inner, crisp ? ' shape-rendering="crispEdges"' : "").replace("<svg ", `<svg width="${size}" height="${size}" `))).resize(size, size).png().toBuffer();
// A tab at one pixel per point plays the trick too: watched, the acorn is behind its back (Layout.astro, stage.js).
await write("public/favicon-16-watched.png", await png(K.pixels16(true), 16, "0 0 16 16", true));
// The page that is not there has the trick in its tab at both sizes (src/pages/404.astro).
await write("public/favicon-32-watched.png", await png(K.smallTrick(), 32));
// The bullet of a list (InfoPage.astro): the acorn, at the size a bullet has beside 17 px text.
await write("public/acorn.svg", K.svg(K.ACORNBOX, K.acorn(), ' width="10" height="12" aria-hidden="true"'));
// schema.org's logo: the icon, big enough for a search result.
await write("public/logo.png", await sharp(await png(K.icon(), 512)).removeAlpha().png().toBuffer());
