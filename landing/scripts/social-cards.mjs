// Renders the 1200x630 link previews, one per language, to
// public/social/<lang>.png: the name, the line and the squirrel cut from paper
// (brand/tools/kit.mjs). Needs Node 23.6+ (it imports the TypeScript copy
// directly) and playwright-core with a Chromium:
//   CHROME=/usr/bin/chromium node scripts/social-cards.mjs
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { chromium } from "playwright-core";
import * as K from "../../brand/tools/kit.mjs";
import { line } from "../src/data/site.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const pub = path.join(here, "../public");
const out = path.join(pub, "social");
fs.mkdirSync(out, { recursive: true });
const url = (file) => pathToFileURL(path.join(pub, file)).href;
const { C } = K;

const card = (lang, address = "mitlist.me", title = line[lang]) => `<!doctype html><html lang="${lang}"><head><meta charset="utf-8"><style>
@font-face { font-family: Grotesk; src: url("${url("fonts/grotesk.woff2")}"); font-weight: 500 700; }
@font-face { font-family: Inter; src: url("${url("fonts/inter.woff2")}"); font-weight: 400 600; }
* { box-sizing: border-box; margin: 0; }
body { width: 1200px; height: 630px; overflow: hidden; background: ${C.paper}; color: ${C.ground}; font-family: Inter; display: grid; grid-template-columns: 1fr 486px; }
.copy { padding: 76px 0 70px 80px; display: flex; flex-direction: column; }
.name { height: 46px; align-self: start; }
h1 { margin-top: auto; font: 700 70px/1.02 Grotesk; letter-spacing: -0.035em; max-width: 590px; text-wrap: balance; }
p { margin-top: 30px; font-size: 26px; color: #5a5147; }
/* The squirrel is cut from paper and lies on the sheet. */
.sheet { background: ${C.sheet}; display: grid; place-items: center; }
.sheet svg { width: 436px; height: 436px; overflow: visible; margin: 6px 12px 0 0; }
</style></head><body>
<div class="copy">
  <svg class="name" viewBox="${K.WORDBOX}">${K.wordmark()}</svg>
  <h1>${title}</h1>
  ${address ? `<p>${address}</p>` : ""}
</div>
<div class="sheet"><svg viewBox="${K.PAPERBOX}">${K.paper()}</svg></div>
</body></html>`;

const browser = await chromium.launch({ executablePath: process.env.CHROME, args: ["--no-sandbox", "--allow-file-access-from-files"] });
const page = await browser.newPage({ viewport: { width: 1200, height: 630 } });
for (const lang of Object.keys(line)) {
  const html = path.join(out, `.${lang}.html`);
  fs.writeFileSync(html, card(lang));
  await page.goto(pathToFileURL(html).href, { waitUntil: "load" });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(out, `${lang}.png`) });
  fs.rmSync(html);
  console.log(`social/${lang}.png`);
}
for (const [file, html_] of [
  // The app's own card, for a link to it pasted in a chat (frontend/web/index.html).
  // It names no address: a self-hosted app shows it too.
  ["frontend/web/icons/link-card.png", card("en", "")],
  // The feedback site asks its own question (feedback/src/layouts/Layout.astro).
  ["feedback/public/link-card.png", card("en", "feedback.mitlist.me", "What should mitlist do next?")],
]) {
  const html = path.join(out, ".other.html");
  fs.writeFileSync(html, html_);
  await page.goto(pathToFileURL(html).href, { waitUntil: "load" });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(here, "../..", file) });
  fs.rmSync(html);
  console.log(file);
}
await browser.close();
