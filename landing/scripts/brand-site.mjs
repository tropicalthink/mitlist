// Writes what the site draws from the squirrel (brand/tools/kit.mjs) besides its icons (brand-icons.mjs):
// the lockup of the header and footer, the paper squirrel of the hero (a still drawing in the page, and the
// sheets and the script that make it act once the page is up), the tab icon with the acorn hidden, and the
// logo search engines are given. Run it after the drawing changes; its files are in git.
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

// ---- Inline drawings (src/components/Lockup.astro, HeroSquirrel.astro) ----
// The name takes the page's text colour, so it is ink on paper and paper on ink.
const { defs, sheets, script } = K.stage();
await write("src/data/squirrel.ts", made + [
  "/** The squirrel with the name. Under 40 px high: the small squirrel. */",
  `export const lockup = { box: ${text(K.LOCKUPBOX)}, small: ${text(K.lockup("currentColor", K.small()))}, full: ${text(K.lockup("currentColor"))} };`,
  "/** The name alone. */",
  `export const wordmark = { box: ${text(K.WORDBOX)}, art: ${text(K.wordmark("currentColor"))} };`,
  "/** Cut from paper: the filters its sheets need, once a page, and the squirrel standing still. */",
  `export const paper = { box: ${text(K.PAPERBOX)}, filters: ${text(defs)}, still: ${text(K.paperSheets())} };`,
].join("\n") + "\n");

// The feature-request site (feedback/) is a project of its own, so it gets the lockup as a file of its own.
await write("../feedback/src/lib/lockup.ts", made + `export const lockup = { box: ${text(K.LOCKUPBOX)}, art: ${text(K.lockup("currentColor", K.small()))} };\n`);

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
// schema.org's logo: the icon, big enough for a search result.
await write("public/logo.png", await sharp(await png(K.icon(), 512)).removeAlpha().png().toBuffer());
