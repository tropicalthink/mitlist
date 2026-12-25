// The spinners: what is left of the mark when the squirrel steps out. Its tail turns round the acorn it guards.
// Every number of the motion is here, as plain functions of time, so the app (Dart) and a browser (CSS made from
// samples of them) move alike.   node brand/tools/spinner.mjs writes ../mark/spinner*.svg and ../motion/spinner.json
import * as D from './drawing.mjs';
const { C } = D;
const n = x => +x.toFixed(2);

export const SPINBOX = '0 0 64 64';
/** The middle the tail curls round, in the drawing, and how far its tip reaches from there. */
export const MID = [136, 136], REACH = 146;
const K = 32 / REACH;
/** One turn, in milliseconds. */
export const TURN = 1250;
/** How much faster and slower than even the tail goes within a turn: it lingers where the mark has it, then whips round. */
export const SWISH = .62;
/** Degrees the tail has turned at t (0 to 1, one turn). */
export const tailAt = t => 360 * (t - SWISH * Math.sin(2 * Math.PI * t) / (2 * Math.PI));
/** Degrees the acorn leans at t: jostled a little by the tail as it passes, a beat late. */
export const NOD = 7, LATE = .2;
export const acornAt = t => NOD * Math.sin(2 * Math.PI * (t - LATE));
/** The acorn's size in the middle, against the drawing's. */
export const NUT = 1.5;

const seat = inner => '<g transform="translate(32 32) scale(' + n(K) + ') translate(' + -MID[0] + ' ' + -MID[1] + ')">' + inner + '</g>';
const p = (d, f) => '<path fill="' + f + '" d="' + d + '"/>';
/** The tail, its middle at the box's middle. One ink: a single shape. */
export const tailArt = ink => seat(ink ? p(D.tail.hollow + D.tail.rim, ink) : p(D.tail.hollow, C.back) + p(D.tail.rim, C.fur) + p(D.tail.light, C.light));
/** The acorn in the middle. One ink: one shape. */
export const acornArt = ink => '<g transform="translate(32 32.6) scale(' + n(K * NUT) + ') translate(-214 -167)">'
  + (ink ? p(D.acorn.nut + D.acorn.cap, ink) : p(D.acorn.nut, C.nut) + p(D.acorn.cap, C.cap)) + '</g>';
/** One moment, as a still drawing. */
export const frame = (t, ink) => '<g transform="rotate(' + n(tailAt(t)) + ' 32 32)">' + tailArt(ink) + '</g><g transform="rotate(' + n(acornAt(t)) + ' 32 32.6)">' + acornArt(ink) + '</g>';

/** A spinner that moves by itself: an SVG with its own keyframes, for a page, a mail-free web surface or an <img>.
 *  With reduced motion it stands as the mark has it and only breathes. */
export function spinner({ ink = '', id = 'sq', steps = 30, label = '' } = {}) {
  const frames = f => Array.from({ length: steps + 1 }, (_, i) => n(100 * i / steps) + '%{transform:rotate(' + n(f(i / steps)) + 'deg)}').join('');
  const css = '.' + id + '-t,.' + id + '-a{transform-box:view-box;transform-origin:32px 32px;animation:' + id + '-t ' + TURN + 'ms linear infinite}'
    + '.' + id + '-a{transform-origin:32px 32.6px;animation-name:' + id + '-a}'
    + '@keyframes ' + id + '-t{' + frames(tailAt) + '}@keyframes ' + id + '-a{' + frames(acornAt) + '}'
    + '@keyframes ' + id + '-b{50%{opacity:.45}}'
    + '@media (prefers-reduced-motion:reduce){.' + id + '-t,.' + id + '-a{animation:none}.' + id + '{animation:' + id + '-b 1800ms ease-in-out infinite}}';
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="' + SPINBOX + '"' + (label ? ' role="img" aria-label="' + label + '"' : ' aria-hidden="true"') + '><style>' + css + '</style>'
    + '<g class="' + id + '"><g class="' + id + '-t">' + tailArt(ink) + '</g><g class="' + id + '-a">' + acornArt(ink) + '</g></g></svg>';
}
/** What the app's copy is checked against: the numbers, and the motion sampled every 50th of a turn. */
export const numbers = () => ({ box: 64, mid: MID, reach: REACH, turnMs: TURN, swish: SWISH, nod: NOD, late: LATE, nut: NUT,
  tail: Array.from({ length: 51 }, (_, i) => n(tailAt(i / 50))), acorn: Array.from({ length: 51 }, (_, i) => n(acornAt(i / 50))) });

// Run by itself, it writes its files.
if (process.argv[1] && import.meta.url.endsWith(process.argv[1].split('/').pop())) {
  const { writeFileSync } = await import('node:fs');
  const out = new URL('../', import.meta.url);
  writeFileSync(new URL('mark/spinner.svg', out), spinner({ label: 'Loading' }) + '\n');
  writeFileSync(new URL('mark/spinner-one-colour.svg', out), spinner({ ink: C.ink, id: 'sq1', label: 'Loading' }) + '\n');
  writeFileSync(new URL('mark/spinner-still.svg', out), '<svg xmlns="http://www.w3.org/2000/svg" viewBox="' + SPINBOX + '">' + frame(0) + '</svg>\n');
  writeFileSync(new URL('motion/spinner.json', out), JSON.stringify(numbers()) + '\n');
  console.log('wrote mark/spinner.svg, spinner-one-colour.svg, spinner-still.svg and motion/spinner.json');
}
