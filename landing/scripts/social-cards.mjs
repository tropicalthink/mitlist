// Renders the 1200x630 link previews, one per language, to
// public/social/<lang>.png: the home page's headline beside the real list
// screen. Run after scripts/screens.mjs. Needs Node 23.6+ (it imports the
// TypeScript copy directly) and playwright-core with a Chromium:
//   CHROME=/usr/bin/chromium node scripts/social-cards.mjs
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { chromium } from "playwright-core";
import { homeCopy } from "../src/data/home.ts";

const here = path.dirname(fileURLToPath(import.meta.url));
const pub = path.join(here, "../public");
const out = path.join(pub, "social");
fs.mkdirSync(out, { recursive: true });
const url = (file) => pathToFileURL(path.join(pub, file)).href;
const appLanguage = (lang) => (["en", "de", "es", "fr"].includes(lang) ? lang : "en");

const card = (lang) => `<!doctype html><html lang="${lang}"><head><meta charset="utf-8"><style>
@font-face { font-family: Grotesk; src: url("${url("fonts/grotesk.woff2")}"); font-weight: 500 700; }
@font-face { font-family: Inter; src: url("${url("fonts/inter.woff2")}"); font-weight: 400 600; }
* { box-sizing: border-box; margin: 0; }
body { width: 1200px; height: 630px; overflow: hidden; background: #fffcf7; color: #1a1714; font-family: Inter; display: grid; grid-template-columns: 1fr 380px; }
.copy { padding: 72px 0 64px 80px; display: flex; flex-direction: column; }
.brand { display: flex; align-items: center; gap: 14px; font: 700 34px Grotesk; letter-spacing: -0.02em; }
.mark { width: 48px; height: 48px; background: #f97316; display: grid; place-items: center; }
.mark svg { width: 28px; height: 28px; fill: none; stroke: #1a1714; stroke-width: 2.4; stroke-linecap: round; stroke-linejoin: round; }
h1 { margin-top: auto; font: 700 60px/1.08 Grotesk; letter-spacing: -0.03em; max-width: 13.5ch; }
p { margin-top: 28px; font-size: 26px; color: #5a5147; }
.phone { margin: 56px 0 0 0; width: 330px; height: 574px; overflow: hidden; padding: 10px 10px 0; border-radius: 44px 44px 0 0; background: #26211d; }
.phone img { width: 100%; border-radius: 34px 34px 0 0; display: block; }
</style></head><body>
<div class="copy">
  <div class="brand"><span class="mark"><svg viewBox="0 0 24 24"><path d="M4 7.5l3 3 6-6.5"/><path d="M4 14.5l3 3 6-6.5"/><line x1="15" y1="6" x2="21" y2="6"/><line x1="15" y1="16" x2="21" y2="16"/></svg></span>mitlist</div>
  <h1>${homeCopy[lang].headline}</h1>
  <p>mitlist.me</p>
</div>
<div class="phone"><img src="${url(`screens/${appLanguage(lang)}/list-after-light.webp`)}" alt=""></div>
</body></html>`;

const browser = await chromium.launch({ executablePath: process.env.CHROME, args: ["--no-sandbox", "--allow-file-access-from-files"] });
const page = await browser.newPage({ viewport: { width: 1200, height: 630 } });
for (const lang of Object.keys(homeCopy)) {
  const html = path.join(out, `.${lang}.html`);
  fs.writeFileSync(html, card(lang));
  await page.goto(pathToFileURL(html).href, { waitUntil: "load" });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(out, `${lang}.png`) });
  fs.rmSync(html);
  console.log(`social/${lang}.png`);
}
await browser.close();
