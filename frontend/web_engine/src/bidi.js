// Right-to-left text among left-to-right (Unicode's bidirectional algorithm, UAX
// #9, without the characters that force a direction: nobody types those).

const RIGHT = /[\p{Script=Hebrew}\p{Script=Arabic}\p{Script=Syriac}\p{Script=Thaana}\p{Script=Nko}\u{200f}\u{61c}]/u;
const ARABIC = /[\p{Script=Arabic}\p{Script=Syriac}\p{Script=Thaana}\u{61c}]/u;
const LEFT = /[\p{L}\p{Nl}\u{200e}]/u;
// Tried in this order: Arabic digits, digits, marks, letters each way, signs
// inside numbers, signs beside them, line ends.
const KINDS = [
  ['a', /[\u{660}-\u{669}\u{6dd}]/u], ['n', /[0-9\u{6f0}-\u{6f9}]/u], ['m', /\p{M}/u],
  ['R', RIGHT], ['L', LEFT], ['s', /[+\-,.:/\u{a0}]/u],
  ['t', /[#$%\u{a2}-\u{a5}\u{b0}\u{20a0}-\u{20bf}]/u], ['|', /\n/],
];

export const hasRight = (text) => RIGHT.test(text);

/// How deep each code unit lies: even goes left to right, odd right to left.
export const levels = (text, rightToLeft) => {
  const base = rightToLeft ? 1 : 0, n = text.length, strong = base ? 'R' : 'L';
  const kinds = [];
  for (const c of text) {
    const kind = KINDS.find(([, those]) => those.test(c))?.[0] ?? 'o';
    const is = kind === 'm' ? kinds[kinds.length - 1] ?? 'o' : kind;
    for (let k = 0; k < c.length; k++) kinds.push(is);
  }
  // Numbers: after Arabic letters they are Arabic; after Latin ones they are
  // part of the Latin; a sign inside or beside one belongs to it.
  let arabic = false, last = strong, i;
  for (i = 0; i < n; i++) {
    if ('LR|'.includes(kinds[i])) arabic = kinds[i] === 'R' && ARABIC.test(text[i]);
    else if (kinds[i] === 'n' && arabic) kinds[i] = 'a';
  }
  for (i = 1; i < n - 1; i++) {
    if (kinds[i] === 's' && kinds[i - 1] === kinds[i + 1] && 'na'.includes(kinds[i - 1])) kinds[i] = kinds[i - 1];
  }
  for (i = 0; i < n; i++) if (kinds[i] === 't' && kinds[i - 1] === 'n') kinds[i] = 'n';
  for (i = n - 2; i >= 0; i--) if (kinds[i] === 't' && kinds[i + 1] === 'n') kinds[i] = 'n';
  for (i = 0; i < n; i++) {
    if ('LR'.includes(kinds[i])) last = kinds[i];
    else if (kinds[i] === '|') last = strong;
    else if (kinds[i] === 'n' && last === 'L') kinds[i] = 'L';
  }
  const side = (k) => k === 'L' ? 'L' : 'Rna'.includes(k) ? 'R' : null;
  const loose = (k) => 'sto'.includes(k);
  // Brackets go the way of what is in them, or before them.
  const open = [];
  for (i = 0; i < n; i++) {
    const pair = '([{'.indexOf(text[i]), end = ')]}'.indexOf(text[i]);
    if (pair >= 0) open.push([i, pair]);
    if (end < 0 || !open.some(([, kind]) => kind === end)) continue;
    while (open[open.length - 1][1] !== end) open.pop();
    const [start] = open.pop(), within = kinds.slice(start + 1, i).map(side).filter(Boolean);
    const before = kinds.slice(0, start).map(side).filter(Boolean).pop() ?? strong;
    if (within.length) kinds[start] = kinds[i] = within.includes(strong) ? strong : before;
  }
  // What has no direction takes the one on both its sides, else the text's.
  for (i = 0; i < n;) {
    if (!loose(kinds[i])) { i++; continue; }
    let j = i;
    while (j < n && loose(kinds[j])) j++;
    const a = side(kinds[i - 1] ?? '|') ?? strong, b = side(kinds[j] ?? '|') ?? strong;
    kinds.fill(a === b ? a : strong, i, j);
    i = j;
  }
  return Uint8Array.from(kinds, (k) => k === '|' ? base : k === 'L' ? base * 2 : k === 'R' ? 1 : 2);
};

/// The order pieces of a line are seen in, from the left, by their levels.
export const visualOrder = (depths) => {
  const order = depths.map((_, i) => i);
  for (let level = Math.max(...depths); level > 0; level--) {
    for (let i = 0; i < order.length;) {
      if (depths[order[i]] < level) { i++; continue; }
      let j = i;
      while (j < order.length && depths[order[j]] >= level) j++;
      order.splice(i, j - i, ...order.slice(i, j).reverse());
      i = j;
    }
  }
  return order;
};
