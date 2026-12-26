// Renders what the stores show before anyone opens the app, from one template: Google Play's feature
// graphic (1024x500) and the first screenshot of both stores, each in five languages, into store/fastlane/
// (not in git). The squirrel, the name and the grounds come from brand/tools/kit.mjs, the line from
// src/data/site.ts, the phone's screen from the app itself (frontend/test/zz_site_shots; without those
// pictures, the site's smaller copies). Needs Node 23.6+ and playwright-core with a Chromium:
//   CHROME=/usr/bin/chromium node scripts/store-pictures.mjs [path/to/site_shots]
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { chromium } from "playwright-core";
import * as K from "../../brand/tools/kit.mjs";
import { line } from "../src/data/site.ts";
import { homeCopy } from "../src/data/home.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const pub = path.join(here, "../public");
const store = path.join(here, "../../store/fastlane");
const shots = path.resolve(process.argv[2] ?? path.join(here, "../../frontend/build/site_shots"));
const url = (file) => pathToFileURL(file).href;
const { C } = K;
const locale = { en: "en-US", de: "de-DE", es: "es-ES", fr: "fr-FR", nl: "nl-NL" };

const screen = (lang) => {
  const own = path.join(shots, lang, "list-after-light.png");
  return fs.existsSync(own) ? own : path.join(pub, "screens", lang, "list-after-light.webp");
};

// One page for both: [kind] is "graphic" or "screenshot", and every length is a share of the width.
const picture = (kind, lang, w, h) => `<!doctype html><html lang="${lang}"><head><meta charset="utf-8"><style>
@font-face { font-family: Grotesk; src: url("${url(path.join(pub, "fonts/grotesk.woff2"))}"); font-weight: 500 700; }
@font-face { font-family: Inter; src: url("${url(path.join(pub, "fonts/inter.woff2"))}"); font-weight: 400 600; }
* { box-sizing: border-box; margin: 0; }
body { --u: ${w / (kind === "graphic" ? 1024 : 1320)}px; width: ${w}px; height: ${h}px; overflow: hidden; color: ${C.ground}; font-family: Inter; }
h1 { font-family: Grotesk; font-weight: 700; letter-spacing: -0.035em; text-wrap: balance; }
.squirrel { overflow: visible; aspect-ratio: 1; }

/* Google Play's feature graphic: the name and the line on paper, the squirrel on the sheet. */
.graphic { background: ${C.paper}; display: grid; grid-template-columns: 1fr calc(400 * var(--u)); height: 100%; }
.graphic .copy { padding: calc(70 * var(--u)) 0 calc(72 * var(--u)) calc(76 * var(--u)); display: flex; flex-direction: column; }
.graphic .name { height: calc(42 * var(--u)); align-self: start; }
.graphic h1 { margin-top: auto; font-size: calc(62 * var(--u)); line-height: 1.02; max-width: calc(500 * var(--u)); }
.graphic .sheet { background: ${C.sheet}; display: grid; place-items: center; }
.graphic .squirrel { width: calc(350 * var(--u)); margin: calc(4 * var(--u)) calc(10 * var(--u)) 0 0; }

/* The first screenshot: the line, what the app is, and the squirrel sitting on the phone with the real list. */
.screenshot { background: ${C.sheet}; height: 100%; display: flex; flex-direction: column; padding: calc(150 * var(--u)) calc(96 * var(--u)) 0; }
.screenshot .name { height: calc(66 * var(--u)); align-self: start; }
.screenshot h1 { margin-top: calc(64 * var(--u)); font-size: calc(134 * var(--u)); line-height: 1; }
.screenshot .says { display: grid; grid-template-columns: 1fr calc(450 * var(--u)); align-items: start; margin-top: calc(44 * var(--u)); }
.screenshot p { font-size: calc(50 * var(--u)); line-height: 1.32; color: #5a5147; max-width: calc(610 * var(--u)); text-wrap: balance; }
/* Its feet are 91 % down its square: that line is the phone's top edge. */
.screenshot .squirrel { width: calc(450 * var(--u)); margin: calc(-36 * var(--u)) 0 calc(-0.09 * 450 * var(--u)) calc(10 * var(--u)); position: relative; z-index: 1; }
.screenshot .phone { flex: 1; min-height: 0; margin: 0 calc(54 * var(--u)); padding: calc(22 * var(--u)) calc(22 * var(--u)) 0; border-radius: calc(118 * var(--u)) calc(118 * var(--u)) 0 0; background: #26211d; overflow: hidden; }
.screenshot .phone img { display: block; width: 100%; border-radius: calc(98 * var(--u)) calc(98 * var(--u)) 0 0; }
</style></head><body>${kind === "graphic" ? `
<div class="graphic">
  <div class="copy"><svg class="name" viewBox="${K.WORDBOX}">${K.wordmark()}</svg><h1>${line[lang]}</h1></div>
  <div class="sheet"><svg class="squirrel" viewBox="${K.PAPERBOX}">${K.paper()}</svg></div>
</div>` : `
<div class="screenshot">
  <svg class="name" viewBox="${K.WORDBOX}">${K.wordmark()}</svg>
  <h1>${line[lang]}</h1>
  <div class="says"><p>${homeCopy[lang].intro}</p><svg class="squirrel" viewBox="${K.PAPERBOX}">${K.paper()}</svg></div>
  <div class="phone"><img src="${url(screen(lang))}" alt=""></div>
</div>`}</body></html>`;

// Where fastlane looks: supply under metadata/android/<locale>/images, deliver under screenshots/<locale>.
const pictures = (lang) => [
  ["graphic", 1024, 500, `metadata/android/${locale[lang]}/images/featureGraphic.png`],
  ["screenshot", 1080, 1920, `metadata/android/${locale[lang]}/images/phoneScreenshots/01-the-trick.png`],
  ["screenshot", 1320, 2868, `screenshots/${locale[lang]}/01-the-trick-6.9.png`],
  ["screenshot", 1242, 2688, `screenshots/${locale[lang]}/01-the-trick-6.5.png`],
];

const browser = await chromium.launch({ executablePath: process.env.CHROME, args: ["--no-sandbox", "--allow-file-access-from-files"] });
for (const lang of Object.keys(line)) {
  for (const [kind, w, h, file] of pictures(lang)) {
    const target = path.join(store, file), html = path.join(store, `.${lang}-${w}.html`);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(html, picture(kind, lang, w, h));
    const page = await browser.newPage({ viewport: { width: w, height: h } });
    await page.goto(pathToFileURL(html).href, { waitUntil: "load" });
    await page.evaluate(() => document.fonts.ready);
    // The stores take no transparency.
    await page.screenshot({ path: target, omitBackground: false });
    await page.close();
    fs.rmSync(html);
    console.log(path.relative(path.join(store, ".."), target));
  }
}
await browser.close();
