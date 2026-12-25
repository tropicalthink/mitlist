// The paper squirrel of the page: one sheet per layer, each its own small SVG, moved by the script.
import * as D from './drawing.mjs';
import { path } from './flat.mjs';
const { C } = D;
export const S = 3.6, X0 = 39, Y0 = 45; // drawing units to the stage's 1000 x 1000
const r = (x, k = 2) => +x.toFixed(k);

// Paper: a slightly uneven cut edge, grain, a lit rim, and a shadow as deep as the sheet stands high.
// soft evens out the pixel steps the uneven edge would otherwise show.
export function paperFilter(id, { seed = 5, grain = 36, a = .235, blur = 9, dx = 3.5, dy = 9.5, near = .34, soft = 1.5, region = 'x="-20%" y="-20%" width="140%" height="150%"' } = {}) {
  const sh = (al, n) => '<feColorMatrix in="s" type="matrix" values="0 0 0 0 .22  0 0 0 0 .09  0 0 0 0 .02  0 0 0 ' + al + ' 0" result="' + n + '"/>';
  return '<filter id="' + id + '" ' + region + ' color-interpolation-filters="sRGB"><feTurbulence type="fractalNoise" baseFrequency=".011" numOctaves="2" seed="' + seed + '" result="w"/><feDisplacementMap in="SourceGraphic" in2="w" scale="3.6" xChannelSelector="R" yChannelSelector="G" result="cut"/><feGaussianBlur in="cut" stdDeviation="' + soft + '" result="soft"/><feComponentTransfer in="soft" result="s"><feFuncA type="linear" slope="' + r(1.7 * soft) + '" intercept="' + r(.5 - .85 * soft) + '"/></feComponentTransfer><feTurbulence type="fractalNoise" baseFrequency=".8" numOctaves="3" seed="' + grain + '" result="g"/><feDiffuseLighting in="g" surfaceScale=".42" diffuseConstant="1.1" lighting-color="#fff" result="l"><feDistantLight azimuth="235" elevation="62"/></feDiffuseLighting><feComposite in="l" in2="s" operator="in" result="li"/><feBlend in="li" in2="s" mode="multiply" result="m"/><feComposite in="m" in2="s" operator="in" result="tex"/><feGaussianBlur in="s" stdDeviation="1.2" result="b"/><feSpecularLighting in="b" surfaceScale="5" specularConstant=".5" specularExponent="16" lighting-color="#fff" result="sp"><feDistantLight azimuth="225" elevation="50"/></feSpecularLighting><feComposite in="sp" in2="s" operator="in" result="spi"/><feComposite in="spi" in2="tex" operator="arithmetic" k1="0" k2=".28" k3="1" k4="0" result="top"/>'
    + sh(a, 'sh') + '<feGaussianBlur in="sh" stdDeviation="' + blur + '" result="shb"/><feOffset in="shb" dx="' + dx + '" dy="' + dy + '" result="sa"/>'
    + sh(near, 'sh2') + '<feGaussianBlur in="sh2" stdDeviation="1.1" result="sh2b"/><feOffset in="sh2b" dx=".7" dy="1.8" result="sb"/><feMerge><feMergeNode in="sa"/><feMergeNode in="sb"/><feMergeNode in="top"/></feMerge></filter>';
}
const wide = 'x="-30%" y="-30%" width="160%" height="170%"';
export const filters = () => [
  paperFilter('h0', { seed: 24, grain: 55, a: .16, blur: 3, dx: 1.4, dy: 3.4, region: wide }),   // lies on the sheet below
  paperFilter('h1', { soft: 1.8, seed: 17, grain: 48, a: .22, blur: 5.5, dx: 2.4, dy: 6, region: wide }),   // a card's height
  paperFilter('h2', { seed: 5, grain: 36, a: .26, blur: 10, dx: 4, dy: 11, region: wide }),      // stands off
  paperFilter('h3', { soft: 2.4, seed: 9, grain: 41, a: .3, blur: 15, dx: 5, dy: 17, region: wide }),       // the head, the tail's roof
].join('');

const sheet = (f, inner) => '<g filter="url(#' + f + ')"><g transform="translate(' + X0 + ' ' + Y0 + ') scale(' + S + ')">' + inner + '</g></g>';
const plain = inner => '<g transform="translate(' + X0 + ' ' + Y0 + ') scale(' + S + ')">' + inner + '</g>';
const H = D.head, onHead = inner => '<g transform="translate(' + H.x + ' ' + H.y + ')">' + inner + '</g>';
const nut = inner => '<g transform="translate(' + H.x + ' ' + H.y + ') scale(' + D.nutSize + ') translate(-214 -167)">' + inner + '</g>';
const acorn = sheet('h1', nut(path(D.acorn.nut, C.nut))) + sheet('h1', nut(path(D.acorn.cap, C.cap)));

// n: name, z: how near it is (parallax), box: x y w h in drawing units, pin: what it turns about
const pinTail = [120, 236], pinBody = [150, 239], pinHead = [H.x, H.y];
const local = (w, h, dy = 0) => [H.x - w / 2, H.y - h / 2 + dy, w, h];
export const layers = () => [
  { n: 'hollow', z: -.62, box: [10, 6, 234, 246], pin: pinTail, svg: sheet('h1', path(D.tail.hollow, C.back)) },
  { n: 'rim', z: -.4, box: [-6, -4, 268, 262], pin: pinTail, svg: sheet('h3', path(D.tail.rim, C.fur)) },
  { n: 'light', z: -.34, box: [4, 6, 142, 152], pin: pinTail, svg: sheet('h0', path(D.tail.light, C.light)) },
  { n: 'nutB', z: -.2, box: local(76, 88), pin: pinHead, svg: acorn },
  { n: 'body', z: 0, box: [68, 132, 166, 122], pin: pinBody, svg: sheet('h3', path(D.body, C.fur)) },
  { n: 'belly', z: .12, box: [124, 138, 94, 108], pin: pinBody, svg: sheet('h0', path(D.belly, C.belly)) },
  { n: 'thigh', z: .22, box: [74, 184, 96, 66], pin: pinBody, svg: sheet('h1', path(D.thighShade, C.back)) + sheet('h0', path(D.thigh, C.fur)) },
  { n: 'feet', z: .42, box: [76, 210, 164, 44], pin: pinBody, svg: sheet('h1', path(D.footNear, C.fur) + path(D.footFar, C.fur) + path(D.toes, C.back)) },
  ...['earF', 'earN'].map((n, i) => ({ n, z: .1, box: local(54, 88, -14), pin: pinHead, svg: sheet('h1', onHead(path(D.ear.leaf, C.fur))) + sheet('h0', onHead(path(D.ear.tuft, C.back) + path(D.ear.inner, C.back))) })),
  { n: 'skull', z: .34, box: [82, 70, 142, 112], pin: pinHead, svg: sheet('h3', path(D.skull, C.fur)) },
  ...['eyeF', 'eyeN'].flatMap(n => [
    { n, z: .4, box: local(36, 38), pin: pinHead, svg: sheet('h0', onHead('<circle r="12.6" fill="' + C.belly + '"/>')) },
    { n: n + 'P', z: .4, box: local(26, 26), pin: pinHead, svg: plain(onHead('<circle r="8.8" fill="' + C.ink + '"/><circle cx="2.6" cy="-3" r="2.7" fill="' + C.paper + '"/>')) },
    { n: n + 'L', z: .4, box: local(34, 34), pin: pinHead, svg: '<clipPath id="c' + n + '" clipPathUnits="userSpaceOnUse"><circle cx="' + r(X0 + S * H.x) + '" cy="' + r(Y0 + S * H.y) + '" r="' + r(12.9 * S) + '"/></clipPath><g clip-path="url(#c' + n + ')">' + sheet('h0', onHead('<g class="lid">' + path(D.lidShape, C.fur) + '</g>')) + '</g>' + plain(onHead('<g class="lash" opacity="0">' + path(D.lash, C.back) + '</g>')) },
  ]),
  { n: 'muzzle', z: .5, box: local(56, 46, 3), pin: pinHead, svg: sheet('h1', onHead(path(D.muzzle, C.belly))) },
  { n: 'mouth', z: .52, box: local(30, 24, 4), pin: pinHead, svg: plain(onHead('<g id="smile">' + path(D.smile, C.back) + '</g><g id="whistle">' + path(D.whistle, C.cap) + '</g>')) },
  { n: 'nose', z: .6, box: local(26, 22, 1), pin: pinHead, svg: sheet('h0', onHead(path(D.nose, C.ink))) },
  { n: 'nutF', z: .62, box: local(76, 88), pin: pinHead, svg: acorn },
  { n: 'armF', z: .5, box: [168, 146, 90, 84], pin: [200, 168], svg: sheet('h1', '<path id="far" fill="' + C.fur + '" d="' + D.far[0] + '"/><path id="foldF" fill="' + C.back + '" d="' + D.foldF + '"/>') },
  { n: 'armN', z: .7, box: [34, 144, 146, 100], pin: [116, 170], svg: sheet('h1', '<path id="near" fill="' + C.fur + '" d="' + D.near[0] + '"/><path id="foldN" fill="' + C.back + '" d="' + D.foldN + '"/>') },
];
const pc = x => r(x / 10, 3) + '%';
export function stage() {
  return '<svg class="ly" data-n="shadow" data-z="0" viewBox="0 0 1000 1000" style="left:0;top:0;width:100%;height:100%" aria-hidden="true"><ellipse cx="560" cy="910" rx="330" ry="17" fill="#3A1A05" opacity=".17" style="filter:blur(10px)"/></svg>'
    + layers().map(l => {
      const [x, y, w, h] = [X0 + S * l.box[0], Y0 + S * l.box[1], S * l.box[2], S * l.box[3]];
      const o = [(X0 + S * l.pin[0] - x) / w * 100, (Y0 + S * l.pin[1] - y) / h * 100].map(v => r(v) + '%').join(' ');
      return '<svg class="ly" data-n="' + l.n + '" data-z="' + l.z + '" viewBox="' + [x, y, w, h].map(v => r(v)).join(' ') + '" style="left:' + pc(x) + ';top:' + pc(y) + ';width:' + pc(w) + ';height:' + pc(h) + ';transform-origin:' + o + '" aria-hidden="true">' + l.svg + '</svg>';
    }).join('\n      ');
}

// The same sheets, standing still in one drawing: for the launch screen, the exported file and print.
export function paperStill(u, { yaw = 18, pitch = 9, roll = 4, gaze = [.55, -.85], whistling = true } = {}) {
  const uf = Math.max(0, (u - .2) / .8), [ax, ay, ar] = D.sample(D.nuts, u), n = v => r(v);
  const put = (x, y, more, d) => '<g transform="translate(' + n(x) + ' ' + n(y) + ') ' + more + '">' + d + '</g>';
  const tilt = d => '<g transform="rotate(' + roll + ' 150 160)">' + d + '</g>';
  const p = (az, el, k) => D.place(H, yaw, pitch, az, el, k), nutAt = d => put(ax, ay, 'rotate(' + n(ar) + ') scale(' + D.nutSize + ') translate(-214 -167)', d);
  const acornAt = sheet('h1', nutAt(path(D.acorn.nut, C.nut))) + sheet('h1', nutAt(path(D.acorn.cap, C.cap)));
  const ear = (side, s) => { const [x, y, z] = p(side * 76, 46, 1.02), on = d => tilt(put(x, y, 'rotate(' + n(side * 9 + .15 * yaw) + ') scale(' + n(s * (.9 + .1 * Math.max(.2, z))) + ' ' + s + ')', d)); return sheet('h1', on(path(D.ear.leaf, C.fur))) + sheet('h0', on(path(D.ear.tuft, C.back) + path(D.ear.inner, C.back))); };
  const eye = az => { const [x, y, z] = p(az, 4, 1), on = d => tilt(put(x, y, 'scale(' + n(.38 + .62 * Math.max(.2, z)) + ' 1)', d)); return sheet('h0', on('<circle r="12.6" fill="' + C.belly + '"/>')) + plain(on('<g transform="translate(' + n(gaze[0] * 3.6) + ' ' + n(gaze[1] * 3.6) + ')"><circle r="8.8" fill="' + C.ink + '"/><circle cx="2.6" cy="-3" r="2.7" fill="' + C.paper + '"/></g>')); };
  const front = (el, k, d) => { const [x, y, z] = p(0, el, k); return tilt(put(x, y, 'scale(' + n(.6 + .4 * Math.max(.2, z)) + ' 1)', d)); };
  return '<ellipse cx="560" cy="910" rx="330" ry="17" fill="#3A1A05" opacity=".17" style="filter:blur(10px)"/>'
    + sheet('h1', path(D.tail.hollow, C.back)) + sheet('h3', path(D.tail.rim, C.fur)) + sheet('h0', path(D.tail.light, C.light)) + (u > .74 ? acornAt : '')
    + sheet('h3', path(D.body, C.fur)) + sheet('h0', path(D.belly, C.belly)) + sheet('h1', path(D.thighShade, C.back)) + sheet('h0', path(D.thigh, C.fur)) + sheet('h1', path(D.footNear, C.fur) + path(D.footFar, C.fur) + path(D.toes, C.back))
    + ear(1, .8) + ear(-1, .86) + sheet('h3', tilt(put(yaw * .2, -pitch * .12, '', path(D.skull, C.fur)))) + eye(35) + eye(-35)
    + sheet('h1', front(-21, 1.08, path(D.muzzle, C.belly))) + plain(front(-25, 1.14, whistling ? path(D.whistle, C.cap) : path(D.smile, C.back))) + sheet('h0', front(-8, 1.2, path(D.nose, C.ink)))
    + (u > .74 ? '' : acornAt) + sheet('h1', path(D.contour(D.far, uf), C.fur) + (u === 0 ? path(D.foldF, C.back) : '')) + sheet('h1', path(D.contour(D.near, u), C.fur) + (u === 0 ? path(D.foldN, C.back) : ''));
}
export const alone = { yaw: 12, pitch: -7, roll: 0, gaze: [.2, .72], whistling: false };
