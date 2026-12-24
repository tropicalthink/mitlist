// Converts the app screens rendered by frontend/test/zz_site_shots
// (SITE_SHOTS=1 flutter test test/zz_site_shots, output in
// frontend/build/site_shots/<lang>/<name>-<light|dark>.png) into the site's
// public/screens/<lang>/<name>-<light|dark>.webp, 680 px wide (two pixels
// per CSS pixel at the largest size the site shows them).
//   node scripts/screens.mjs [path/to/site_shots]
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import sharp from "sharp";

const here = path.dirname(fileURLToPath(import.meta.url));
const input = path.resolve(process.argv[2] ?? path.join(here, "../../frontend/build/site_shots"));
const output = path.join(here, "../public/screens");

// Drawn by the harness, but the page does these moments live.
const unused = /^(list-before|chores-before|money-receipt)-/;

let total = 0;
for (const lang of fs.readdirSync(input)) {
  const dir = path.join(input, lang);
  if (!fs.statSync(dir).isDirectory()) continue;
  fs.mkdirSync(path.join(output, lang), { recursive: true });
  for (const file of fs.readdirSync(dir).filter((name) => name.endsWith(".png") && !unused.test(name))) {
    const target = path.join(output, lang, file.replace(/\.png$/, ".webp"));
    const info = await sharp(path.join(dir, file))
      .resize({ width: 680 })
      .webp({ quality: 80, effort: 6, smartSubsample: true })
      .toFile(target);
    total += info.size;
    console.log(`${lang}/${path.basename(target)} ${info.width}x${info.height} ${(info.size / 1024).toFixed(1)} KB`);
  }
}
console.log(`total ${(total / 1024).toFixed(0)} KB`);
