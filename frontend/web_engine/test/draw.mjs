// Draws every scene of scenes.js with both engines and says how far apart they
// are; --out <folder> keeps a picture of each (CanvasKit, ours, the difference).
//
//   node web_engine/test/draw.mjs [--only words,photos] [--out DIR] [--engine firefox]

import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { arg, open } from './browser.mjs';

// The share of pixels that are far apart (compare.js), in thousandths.
// CanvasKit moves the letters' edges onto whole pixels up and down (FreeType's
// light hinting); a browser asked for exact widths does not.
const MOST = {
  default: 3, words: 11, 'words with lines': 11, icons: 5, 'words in a gradient': 11, 'leaning words': 5,
  'under the magnifier': 6, 'a layer moved by a filter': 5,
};
const only = arg('only')?.split(','), out = arg('out');
const { page, close } = await open();
if (out) mkdirSync(out, { recursive: true });
const names = await page.evaluate(async () => {
  Object.assign(window, await import('/test/scenes.js'), await import('/test/compare.js'));
  for (const CK of Object.values(pair)) {
    CK.effects = {};
    for (const name of ['ink', 'inkflow', 'paper']) {
      const made = await (await fetch('/shaders/' + name + '.frag')).json();
      CK.effects[name] = CK.RuntimeEffect.Make(made.sksl.shader);
    }
  }
  return Object.keys(scenes);
});
let wrong = 0;
for (const name of names.filter((name) => !only || only.some((part) => name.includes(part)))) {
  const { far, mean, sheet, error } = await page.evaluate(async (name) => {
    const W = 480, H = 320, shots = [];
    for (const CK of [pair.real, pair.light]) {
      const canvas = document.createElement('canvas');
      canvas.width = W; canvas.height = H;
      const source = document.createElement('canvas');
      source.width = 80; source.height = 60;
      const s = source.getContext('2d');
      for (let y = 0; y < 60; y += 10) for (let x = 0; x < 80; x += 10) {
        s.fillStyle = `hsl(${x * 4 + y} 70% ${35 + (x + y) % 40}%)`; s.fillRect(x, y, 10, 10);
      }
      const surface = CK.MakeSWCanvasSurface(canvas), recorder = new CK.PictureRecorder();
      const on = recorder.beginRecording(Float32Array.of(0, 0, W, H), true);
      on.scale(2, 2);
      scenes[name](CK, on, helpers(CK, CK.MakeImageFromCanvasImageSource(source)));
      const picture = recorder.finishRecordingAsPicture(), c = surface.getCanvas();
      c.clear(Float32Array.of(1, 1, 1, 1));
      c.drawPicture(picture);
      surface.flush();
      const flat = document.createElement('canvas');
      flat.width = W; flat.height = H;
      const f = flat.getContext('2d', { willReadFrequently: true });
      f.drawImage(canvas, 0, 0);
      shots.push([flat, f.getImageData(0, 0, W, H)]);
    }
    const [[a, A], [b, B]] = shots, { far, mean, shown } = compare(A, B);
    const sheet = document.createElement('canvas');
    sheet.width = 3 * W + 20; sheet.height = H;
    const s = sheet.getContext('2d');
    s.fillStyle = '#888'; s.fillRect(0, 0, sheet.width, H);
    s.drawImage(a, 0, 0); s.drawImage(b, W + 10, 0); s.putImageData(shown, 2 * W + 20, 0);
    return { far, mean, sheet: sheet.toDataURL().split(',')[1] };
  }, name).catch((error) => ({ far: Infinity, mean: Infinity, error, sheet: '' }));
  const ok = far <= (MOST[name] ?? MOST.default);
  if (!ok) wrong++;
  console.log(`${ok ? 'ok   ' : 'APART'} ${name}: ${far.toFixed(2)} in a thousand, ${mean.toFixed(2)} on average${error ? ' ' + String(error).slice(0, 300) : ''}`);
  if (out && sheet) writeFileSync(join(out, name.replace(/\W+/g, '-') + '.png'), Buffer.from(sheet, 'base64'));
}
await close();
process.exitCode = wrong ? 1 : 0;
