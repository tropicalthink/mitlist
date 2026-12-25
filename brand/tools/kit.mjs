// The pieces every mitlist surface is made from, as SVG text. build.mjs writes them into ../mark;
// landing/scripts/brand-icons.mjs renders every icon from them. The contours themselves are in drawing.mjs.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as D from './drawing.mjs';
import * as F from './flat.mjs';
import * as P from './paper.mjs';
const here = dirname(fileURLToPath(import.meta.url));
export const C = D.C;
export const BOX = '0 0 256 256';
const says = ' role="img" aria-label="mitlist"';
export const svg = (box, inner, extra = says) => '<svg xmlns="http://www.w3.org/2000/svg" viewBox="' + box + '"' + extra + '>\n' + inner + '\n</svg>\n';

// ---- the squirrel: acorn in both paws, smiling. The trick (acorn behind its back, an empty paw) is for telling the story, never the mark.
export const mark = () => F.mark();
export const trick = () => F.trick();
// Under 40 px the acorn and the eyes grow.
export const small = () => F.small();
// The trick at that size, for a place that shows both: a logo that hides its acorn while it is pointed at.
export const smallTrick = () => F.smallTrick();
// The small squirrel in pieces, back to front, for a page that changes between the two: tail, hidden, body, then nut and paws, or empty.
export const smallParts = () => F.smallParts();
// One ink, for stamps, engraving, a status bar: every gap has the same width, and what is not ink is clear.
export const oneColour = (ink = C.ink, id = 'one') => F.oneColour(ink, id);

// One ink at 24 px, where the mark's gaps would close: a notification's status bar, a badge. Only what survives there:
// the tail, the body, two eyes and the acorn, cut out. Its box leaves 2 of 24 free on every side, as a status bar asks.
export const GLYPHBOX = '-26 -26 308 308';
export function glyph(ink = C.ink, id = 'glyph', gap = 10) {
  const s = D.small, [ax, ay, , k] = s.acorn, m = [k, 0, 0, k, ax - 214 * k, ay - 167 * k];
  const stroke = ' stroke="#000" stroke-width="' + 2 * gap + '" stroke-linejoin="round"';
  const piece = (...ds) => ds.map(d => '<path fill="#000"' + stroke + ' d="' + d + '"/>').join('') + ds.map(d => '<path fill="#fff" d="' + d + '"/>').join('');
  const cut = d => '<path fill="#000" d="' + d + '"/>';
  return '<mask id="' + id + '" maskUnits="userSpaceOnUse" x="0" y="0" width="256" height="256"><rect width="256" height="256" fill="#000"/>'
    + '<path fill="#fff" d="' + D.one.tail + '"/>' + piece(D.body, s.feet, s.head) + cut(s.rings) + cut(F.moved(D.acorn.nut, m)) + cut(F.moved(D.acorn.cap, m))
    + '</mask><rect width="256" height="256" fill="' + ink + '" mask="url(#' + id + ')"/>';
}

// ---- the acorn alone, where the squirrel itself would be too much: a bullet in a list
export const ACORNBOX = '189 137 50 60';
export const acorn = () => F.path(D.acorn.nut, C.nut) + F.path(D.acorn.cap, C.cap);

// ---- icons: the squirrel on a ground. A square or rounded square has room for it at 80 %; a round mask cuts the corners
// where the tail and the feet are, so there it sits at 75 %; a maskable web icon may lose everything outside a circle of 80 %.
export const SEAT = { square: [25.4, 29.4, .8], round: [32, 36, .75], maskable: [51.2, 54.4, .6] };
const seated = (d, [x, y, s]) => '<g transform="translate(' + x + ' ' + y + ') scale(' + s + ')">' + d + '</g>';
export const icon = ({ ground = C.paper, seat = 'square', art = mark() } = {}) =>
  (ground ? '<rect width="256" height="256" fill="' + ground + '"/>' : '') + seated(art, SEAT[seat]);

// ---- placed by hand, pixel by pixel, for screens with one pixel per point (a browser tab, a bookmark)
export const pixels16 = (watched = false) => F.pixelRects(watched ? D.pixels.watched : D.pixels.alone);
export const pixels24 = () => F.pixelRects(D.palm24);
const crisp = says + ' shape-rendering="crispEdges"';
export const pixelFile = (inner, n) => svg('0 0 ' + n + ' ' + n, inner, crisp);
// The same 16 pixels in a terminal: 8 lines of half blocks, two pixels to a character (the upper one its colour, the lower one its
// ground). A pixel left out shows the terminal's own ground, so it stands on light and dark. colours: 'true' (24 bit) or '256'
// (the nearest of xterm's 256, for a terminal that does not say it takes more). Each line ends with its colours set back.
export function terminal(watched = false, colours = 'true') {
  const rows = watched ? D.pixels.watched : D.pixels.alone, E = '\x1b[';
  const rgb = k => D.pixelInk[k].match(/[0-9a-f]{2}/gi).map(h => parseInt(h, 16));
  const steps = [0, 95, 135, 175, 215, 255], step = v => steps.reduce((b, s, i) => (Math.abs(s - v) <= Math.abs(steps[b] - v) ? i : b), 0);
  const far = (a, b) => a.reduce((s, v, i) => s + (v - b[i]) ** 2, 0);
  const of256 = c => {
    const q = c.map(step), cube = q.map(i => steps[i]), g = Math.max(0, Math.min(23, Math.round((c.reduce((s, v) => s + v, 0) / 3 - 8) / 10))), grey = [8 + 10 * g, 8 + 10 * g, 8 + 10 * g];
    return far(c, grey) < far(c, cube) ? 232 + g : 16 + 36 * q[0] + 6 * q[1] + q[2];
  };
  const ink = (k, ground) => (k === '.' ? (ground ? '49' : '39') : (ground ? '48;' : '38;') + (colours === '256' ? '5;' + of256(rgb(k)) : '2;' + rgb(k).join(';')));
  const lines = [];
  for (let y = 0; y < rows.length; y += 2) {
    let line = '', fg = '.', bg = '.';
    const set = (f, b) => { const c = []; if (f !== fg) c.push(ink(fg = f, false)); if (b !== bg) c.push(ink(bg = b, true)); return c.length ? E + c.join(';') + 'm' : ''; };
    [...rows[y]].forEach((t, x) => {
      const b = rows[y + 1][x];
      if (t === '.' && b === '.') line += set(fg, '.') + ' ';
      else if (t === b) line += set(t, '.') + '█';
      else if (b === '.') line += set(t, '.') + '▀';
      else if (t === '.') line += set(b, '.') + '▄';
      else line += set(t, b) + '▀';
    });
    lines.push(line.replace(/( |\x1b\[49m)+$/, '') + E + '0m');
  }
  return lines;
}

// ---- the drawn name: always "mitlist", lowercase, one word. The first dot is the squirrel's orange.
const L = {
  m: 'M2 32H21V40C28 29 48 26 58 41C69 23 103 27 103 56V98H83V60C83 43 63 44 63 61V98H43V60C43 43 22 44 22 61V98H2Z', i: 'M0 32H20V98H0Z',
  t: 'M10 15L30 10V32H47V49H30V72Q30 82 40 81L47 80V97Q42 99 34 99C18 99 10 91 10 75V49H0V32H10Z', l: 'M0 8L20 3V98H0Z',
  s: 'M1 80L19 75C20 82 26 85 33 85C39 85 42 83 42 80C42 69 3 78 3 51C3 38 15 30 31 30C47 30 57 37 60 49L42 54C41 48 36 45 30 45C25 45 22 47 22 50C22 60 61 52 61 78C61 92 49 100 32 100C15 100 4 93 1 80Z',
};
export const WORDBOX = '0 0 380 102', LOCKUPBOX = '0 0 902 256';
const dot = f => '<circle fill="' + f + '" cx="10" cy="13" r="11.5"/>';
export const wordmark = (ink = C.ink) => [[0, 'm'], [115, 'i', C.fur], [144, 't'], [201, 'l'], [234, 'i', ink], [262, 's'], [331, 't']]
  .map(([x, k, d]) => '<g transform="translate(' + x + ' 0)">' + F.path(L[k], ink) + (d ? dot(d) : '') + '</g>').join('');
// Under 40 px high the lockup takes the small squirrel: lockup(ink, small()).
export const lockup = (ink = C.ink, art = mark()) => art + '<g transform="translate(284 80.1) scale(1.62)">' + wordmark(ink) + '</g>';

// ---- cut from paper: for a hero or a poster, from about 200 px up (smaller, its shadows turn to mud)
export const PAPERBOX = '0 0 1000 1000';
export const paper = (hiding = false) => '<defs>' + P.filters() + '</defs>' + paperSheets(hiding);
// The same sheets without their filters, for a page that already holds them (stage().defs): the still drawing a hero shows
// until its script starts, and keeps without script or with reduced motion. It is the acting squirrel's first pose.
export const paperSheets = (hiding = false) => (hiding ? P.paperStill(1) : P.paperStill(0, P.alone));
// The paper squirrel that acts: come from the right and the acorn is gone, come from the left and you catch it.
// defs goes into an <svg width="0" height="0"> once per page, sheets into an element with id "stage", script after both.
export const stage = () => ({
  defs: P.filters(), sheets: P.stage(),
  script: readFileSync(join(here, 'stage.js'), 'utf8').replace('/*HEAD*/0', JSON.stringify(D.head)).replace('/*NEAR*/0', JSON.stringify(D.near))
    .replace('/*FAR*/0', JSON.stringify(D.far)).replace('/*NUTS*/0', JSON.stringify(D.nuts)).replace('/*FUNCS*/', [D.place, D.sample, D.numbers].map(String).join('\n  ')),
});
