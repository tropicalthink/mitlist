// Writes brand/export/print-proof.html: the one-ink squirrel at real sizes, to print at 100 % on the paper and
// printer it will meet. The marks are pictures at 600 dots an inch, since a printer driver may draw the edge of
// an SVG mask.   cd landing && node scripts/print-proof.mjs
import sharp from "sharp";
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import * as K from "../../brand/tools/kit.mjs";

const out = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..", "brand", "export");
const dots = (mm) => Math.round((mm / 25.4) * 600);
async function picture(inner, mm, box = K.BOX, wide = 1) {
  const w = dots(mm * wide), h = dots(mm);
  const svg = K.svg(box, inner, "").replace("<svg ", `<svg width="${w}" height="${h}" `);
  const png = await sharp(Buffer.from(svg)).png({ compressionLevel: 9 }).toBuffer();
  return `<figure><img src="data:image/png;base64,${png.toString("base64")}" style="width:${mm * wide}mm;height:${mm}mm" alt=""><figcaption>${mm} mm</figcaption></figure>`;
}
const row = async (sizes, draw, box) => (await Promise.all(sizes.map((mm) => picture(draw(), mm, box)))).join("");

const html = `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<title>mitlist: print proof</title>
<style>
@page{size:A4;margin:14mm}
body{margin:0;font:9pt/1.4 Helvetica,Arial,sans-serif;color:#000}
h1{font-size:13pt;margin:0 0 1mm}
h2{font-size:9pt;margin:6mm 0 2mm;border-top:.2mm solid #000;padding-top:2mm}
p{margin:0 0 2mm;max-width:150mm}
.row{display:flex;align-items:flex-end;gap:7mm;flex-wrap:wrap}
.ink{background:#000;padding:5mm;display:inline-flex}.ink figcaption{color:#fff}
figure{margin:0;break-inside:avoid}figcaption{font-size:7pt;margin-top:1mm}img{display:block}
</style>
<h1>mitlist: print proof</h1>
<p>Print at 100 % (no "fit to page") on the paper and printer the mark will meet. Look for gaps that close, the acorn's stem, the eyes, and thin places in the tail. The sizes are real.</p>
<h2>One colour</h2>
<div class="row">${await row([60, 40, 24, 16, 12, 8], () => K.oneColour("#000"))}</div>
<h2>One colour, reversed</h2>
<div class="row ink">${await row([40, 24, 16, 12, 8], () => K.oneColour("#fff"))}</div>
<h2>The small shape: status bars, and stamps under 12 mm</h2>
<div class="row">${await row([12, 8, 6, 4], () => K.glyph("#000"), K.GLYPHBOX)}</div>
<h2>Colour: the orange should stay orange, the belly should not turn grey</h2>
<div class="row">${await row([40, 20, 10], () => K.mark())}${await picture(K.lockup(), 28, K.LOCKUPBOX, 902 / 256)}</div>
</html>
`;
await mkdir(out, { recursive: true });
await writeFile(path.join(out, "print-proof.html"), html);
console.log("wrote brand/export/print-proof.html", Math.round(html.length / 1024) + " KB");
