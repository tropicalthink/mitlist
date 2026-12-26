// Renders every icon the project ships from the squirrel (brand/tools/kit.mjs): the site's favicons and
// touch icon, the app's launcher sources (frontend/assets/icon, which flutter_launcher_icons turns into the
// Android and iPhone icons), the web app's icons, a notification's status-bar icon, the stores' upload
// files (store/icons, not in the repo) and the pictures other places ask for (brand/export).
//
//   cd landing && node scripts/brand-icons.mjs
//   cd ../frontend && dart run flutter_launcher_icons
import sharp from "sharp";
import { mkdir, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import * as K from "../../brand/tools/kit.mjs";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const { C } = K;

// Under 40 px the squirrel is drawn with a bigger acorn and a face of dots.
const art = (size) => (size >= 40 ? K.mark() : K.small());

/**
 * @param {string} inner   what is drawn, in the box
 * @param {number} w       width in px
 * @param {object} o
 * @param {string} o.box    the drawing's box (default 256 x 256)
 * @param {number} o.h      height in px (default: w)
 * @param {boolean} o.opaque no alpha channel: App Store Connect rejects a 1024 px icon that has one,
 *                           even when every pixel is opaque
 * @param {boolean} o.crisp  whole pixels (the drawings placed by hand)
 * @param {boolean} o.grey   greys only
 */
async function png(inner, w, { box = K.BOX, h = w, opaque = false, crisp = false, grey = false } = {}) {
  const svg = K.svg(box, inner, crisp ? ' shape-rendering="crispEdges"' : "").replace("<svg ", `<svg width="${w}" height="${h}" `);
  let img = sharp(Buffer.from(svg)).resize(w, h);
  if (grey) img = img.grayscale().toColourspace("srgb");
  if (opaque) img = img.removeAlpha();
  return img.png().toBuffer();
}

async function write(rel, buf) {
  const file = path.join(root, rel);
  await mkdir(path.dirname(file), { recursive: true });
  await writeFile(file, buf);
  console.log("wrote", rel);
}

// ---- The site ----
// A tab at one pixel per point gets the squirrel placed by hand (16 px); sharper screens the drawing.
await write("landing/public/favicon.svg", K.svg(K.BOX, K.small()));
await write("landing/public/favicon-16.png", await png(K.pixels16(), 16, { box: "0 0 16 16", crisp: true }));
await write("landing/public/favicon-32.png", await png(K.small(), 32));
await write("landing/public/apple-touch-icon.png", await png(K.icon(), 180, { opaque: true }));
// favicon.ico: 16/32/48 PNG-in-ICO
const ico = [await png(K.pixels16(), 16, { box: "0 0 16 16", crisp: true }), await png(K.small(), 32), await png(K.mark(), 48)];
await write("landing/public/favicon.ico", buildIco([16, 32, 48], ico));
// The feedback site: the same three.
await write("feedback/public/favicon.svg", K.svg(K.BOX, K.small()));
await write("feedback/public/favicon.ico", buildIco([16, 32, 48], ico));
await write("feedback/public/apple-touch-icon.png", await png(K.icon(), 180, { opaque: true }));

// ---- The app's launcher sources (flutter_launcher_icons reads these) ----
// On paper, full-bleed: iPhones and old Androids cut their own corners.
await write("frontend/assets/icon/icon.png", await png(K.icon(), 1024, { opaque: true }));
// Android's adaptive icon: the launcher shows the middle of this picture under a mask that may be a circle,
// so the squirrel sits as in a round icon. The themed icon is the same seat in one ink.
await write("frontend/assets/icon/icon_foreground.png", await png(K.icon({ ground: null, seat: "round" }), 1024));
await write("frontend/assets/icon/icon_monochrome.png", await png(K.icon({ ground: null, seat: "round", art: K.oneColour("#000") }), 1024));
// iPhone, dark: no ground, the system puts its own behind. Tinted: greys on black, the system colours them.
await write("frontend/assets/icon/icon_ios_dark.png", await png(K.icon({ ground: null }), 1024));
await write("frontend/assets/icon/icon_ios_tinted.png", await png(K.icon({ ground: "#000" }), 1024, { opaque: true, grey: true }));

// ---- The web app ----
await write("frontend/web/favicon.png", await png(K.pixels16(), 16, { box: "0 0 16 16", crisp: true }));
await write("frontend/web/favicon-32.png", await png(K.small(), 32));
for (const n of [192, 512]) {
  await write(`frontend/web/icons/Icon-${n}.png`, await png(K.icon(), n, { opaque: true }));
  // A maskable icon may be cut to a circle of 80 %.
  await write(`frontend/web/icons/Icon-maskable-${n}.png`, await png(K.icon({ seat: "maskable" }), n, { opaque: true }));
}
// Beside a web notification's text Android shows only the shape, in its own colour.
await write("frontend/web/icons/badge-96.png", await png(K.glyph("#fff"), 96, { box: K.GLYPHBOX }));

// ---- A notification's status-bar icon on Android: 24 dp, shape only ----
for (const [dpi, n] of [["mdpi", 24], ["hdpi", 36], ["xhdpi", 48], ["xxhdpi", 72], ["xxxhdpi", 96]]) {
  await write(`frontend/android/app/src/main/res/drawable-${dpi}/ic_stat_mitlist.png`, await png(K.glyph("#fff"), n, { box: K.GLYPHBOX }));
}

// ---- Store uploads ----
await write("store/icons/app-store-1024.png", await png(K.icon(), 1024, { opaque: true }));
await write("store/icons/google-play-512.png", await png(K.icon(), 512, { opaque: true }));
await write("store/icons/icon.svg", K.svg(K.BOX, K.icon()));

// ---- For other places ----
// An account's picture (GitHub, Forgejo, Docker Hub): they cut it round or square, so the round seat.
await write("brand/export/avatar-512.png", await png(K.icon({ seat: "round" }), 512, { opaque: true }));
// Home Assistant's brands folder: an icon and a logo, each at 1x and 2x, the logo also for dark pages.
await write("brand/export/home-assistant/icon.png", await png(K.mark(), 256));
await write("brand/export/home-assistant/icon@2x.png", await png(K.mark(), 512));
for (const [name, ink] of [["logo", C.ink], ["dark_logo", C.paper]]) {
  await write(`brand/export/home-assistant/${name}.png`, await png(K.lockup(ink), 451, { box: K.LOCKUPBOX, h: 128 }));
  await write(`brand/export/home-assistant/${name}@2x.png`, await png(K.lockup(ink), 902, { box: K.LOCKUPBOX, h: 256 }));
}

function buildIco(sizes, pngs) {
  const header = Buffer.alloc(6);
  header.writeUInt16LE(0, 0); header.writeUInt16LE(1, 2); header.writeUInt16LE(sizes.length, 4);
  const dirs = [];
  let offset = 6 + 16 * sizes.length;
  sizes.forEach((s, i) => {
    const d = Buffer.alloc(16);
    d.writeUInt8(s === 256 ? 0 : s, 0); d.writeUInt8(s === 256 ? 0 : s, 1);
    d.writeUInt8(0, 2); d.writeUInt8(0, 3);
    d.writeUInt16LE(1, 4); d.writeUInt16LE(32, 6);
    d.writeUInt32LE(pngs[i].length, 8); d.writeUInt32LE(offset, 12);
    offset += pngs[i].length;
    dirs.push(d);
  });
  return Buffer.concat([header, ...dirs, ...pngs]);
}
