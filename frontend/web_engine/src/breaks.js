// Where a text may be broken: between letters as a person counts them, between
// words, and at the end of a line (Unicode's line breaking, UAX #14, as far as
// the scripts people here write need it).

let letters_, words_;
const letters = () => letters_ ??= new Intl.Segmenter(undefined, { granularity: 'grapheme' });
const words = () => words_ ??= new Intl.Segmenter(undefined, { granularity: 'word' });

/// Up to here every code unit is a letter of its own.
const SIMPLE = /^[\n\x20-\u{2ff}\u{1e00}-\u{1eff}\u{2010}-\u{2027}\u{20a0}-\u{20bf}]*$/u;

/// Where each letter starts, and the end of the text.
export const letterStarts = (text) => {
  const starts = [];
  if (SIMPLE.test(text)) {
    for (let i = 0; i <= text.length; i++) starts.push(i);
    return starts;
  }
  for (const { index } of letters().segment(text)) starts.push(index);
  starts.push(text.length);
  return starts;
};

/// The word (or the gap between two) around [at].
export const wordAround = (text, at) => {
  const found = at < text.length ? words().segment(text).containing(Math.max(0, at)) : null;
  return found ? { start: found.index, end: found.index + found.segment.length }
    : { start: text.length, end: text.length };
};

export const SOFT = 1, HARD = 2;

// The classes of UAX #14, one letter each: A letter, N digit, S space, B break
// after, H hyphen, O opens, C closes, P closes round, X exclamation, Q quotes,
// I separates numbers, Y slash, R before a number, T after one, G glue, M mark
// on the letter before, W word joiner, Z zero width space, J joins emoji, D
// ideograph or picture, E no start, F flag, K break before, L leaders, V dash,
// U Hebrew.
const ASCII = {
  '\t': 'B', ' ': 'S', '!': 'X', '"': 'Q', $: 'R', '%': 'T', "'": 'Q', '(': 'O', ')': 'P', '+': 'R',
  ',': 'I', '-': 'H', '.': 'I', '/': 'Y', ':': 'I', ';': 'I', '?': 'X', '[': 'O', '\\': 'R', ']': 'P',
  '{': 'O', '|': 'B', '}': 'C',
};
const OTHERS = [
  ['G', /[\u{a0}\u{34f}\u{2007}\u{2011}\u{202f}\u{180e}]/u],
  ['W', /[\u{2060}\u{feff}]/u], ['Z', /\u{200b}/u], ['J', /\u{200d}/u],
  ['Q', /[\u{ab}\u{bb}\u{2018}\u{2019}\u{201b}-\u{201d}\u{201f}\u{2039}\u{203a}]/u],
  ['O', /[\u{a1}\u{bf}\u{201a}\u{201e}\p{Ps}]/u], ['L', /[\u{2024}-\u{2026}\u{22ef}]/u], ['V', /\u{2014}/u],
  ['B', /[\u{ad}\u{58a}\u{2010}\u{2012}\u{2013}\u{2000}-\u{2006}\u{2008}-\u{200a}\u{205f}\u{3000}]/u],
  ['T', /[\u{a2}\u{b0}\u{2030}-\u{2037}\u{20a7}\u{20b6}\u{20bb}\u{20be}\u{2103}\u{2109}]/u],
  ['R', /[\u{b1}\u{2116}\u{2212}\u{2213}\p{Sc}]/u], ['K', /[\u{b4}\u{2c8}\u{2cc}]/u],
  // Small kana and the signs that never start a line.
  ['E', /[\u{203c}\u{203d}\u{2047}-\u{2049}\u{3005}\u{301c}\u{303b}\u{309b}-\u{309e}\u{30a0}\u{30fb}-\u{30fe}\u{3041}\u{3043}\u{3045}\u{3047}\u{3049}\u{3063}\u{3083}\u{3085}\u{3087}\u{308e}\u{3095}\u{3096}\u{30a1}\u{30a3}\u{30a5}\u{30a7}\u{30a9}\u{30c3}\u{30e3}\u{30e5}\u{30e7}\u{30ee}\u{30f5}\u{30f6}]/u],
  ['C', /[\u{3001}\u{3002}\u{ff0c}\u{ff0e}\p{Pe}]/u], ['X', /[\u{ff01}\u{ff1f}]/u],
  ['M', /[\p{M}\p{Emoji_Modifier}]/u], ['N', /\p{Nd}/u], ['U', /\p{Script=Hebrew}/u],
  ['F', /\p{Regional_Indicator}/u],
  ['D', /[\p{Ideographic}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}\u{1f000}-\u{1faff}\u{fffc}]|(?=[\u{231a}-\u{1faff}])\p{Extended_Pictographic}/u],
];
const classes = new Map();
const classOf = (c) => {
  let is = classes.get(c);
  if (!is) {
    is = c < '\x80' ? ASCII[c] ?? (c >= '0' && c <= '9' ? 'N' : c < ' ' ? 'M' : 'A')
      : OTHERS.find(([, those]) => those.test(c))?.[0] ?? 'A';
    classes.set(c, is);
  }
  return is;
};

const letter = (c) => c === 'A' || c === 'U';
/// May a line end between a character of class [a] and one of class [b]?
/// [spaced]: they have a space between them.
const parts = (a, b, spaced) => {
  if (spaced) {
    if ('PCXIYW'.includes(b)) return false;
    return !(a === 'O' || (a === 'Q' && b === 'O') || ('PC'.includes(a) && b === 'E') || (a === 'V' && b === 'V'));
  }
  if ('PCXIYWG'.includes(b)) return b === 'G' && 'BH'.includes(a);
  if ('WGOQ'.includes(a) || b === 'Q') return false;
  if ('BHE'.includes(b) || a === 'K') return false;
  if (a === 'V' || b === 'V') return a !== b;
  if (b === 'L') return false;
  if (a === 'J' && b === 'D') return false;
  if ((letter(a) || a === 'N') && (letter(b) || (b === 'N' && a !== 'N'))) return false;
  if (a === 'R' && (letter(b) || 'DNOH'.includes(b))) return false;
  if (b === 'T' && 'DNPC'.includes(a)) return false;
  if (letter(a) && 'RT'.includes(b)) return false;
  if (a === 'T' && (letter(b) || 'NO'.includes(b))) return false;
  if (b === 'R' && 'NPC'.includes(a)) return false;
  if (b === 'N' && 'NIYH'.includes(a)) return false;
  if (a === 'I' && letter(b)) return false;
  if ((letter(a) || a === 'N') && b === 'O') return false;
  if (a === 'P' && (letter(b) || b === 'N')) return false;
  if (a === 'Y' && b === 'U') return false;
  return true;
};

/// Scripts written without spaces: the browser knows their words.
const UNSPACED = /[\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]/u;
const LINE_END = /[\n\r\v\f\x85\u{2028}\u{2029}]/u;

/// For each code unit, whether a line may (SOFT) or must (HARD) end before it.
export const lineBreaks = (text) => {
  const at = new Uint8Array(text.length + 1);
  let a = '', spaced = false, zero = false, flags = 0, number = false, before = '';
  let i = 0;
  for (const c of text) {
    if (LINE_END.test(c)) {
      i++;
      if (c !== '\r' || text[i] !== '\n') at[i] = HARD;
      a = ''; spaced = zero = number = false; flags = 0;
      continue;
    }
    let b = classOf(c);
    if (b === 'S') { spaced = true; i++; continue; }
    if (b === 'Z') { zero = true; a = 'Z'; spaced = false; i++; continue; }
    if ('MJ'.includes(b) && a && !spaced && a !== 'Z') {
      // Belongs to the letter before it.
      if (b === 'J') a = 'J';
      i += c.length;
      continue;
    }
    if ('MJ'.includes(b)) b = 'A';
    // Spaces at the start may stand alone.
    if (!a && spaced && parts('A', b, true)) at[i] = SOFT;
    if (a) {
      let may = zero || parts(a, b, spaced);
      // A hyphen before a word that nothing stands before belongs to it.
      if (!spaced && a === 'H' && letter(b) && (before === '' || before === 'S')) may = false;
      if (!spaced && number && 'RT'.includes(b)) may = false;
      if (b === 'F' && a === 'F' && !spaced) may = flags % 2 === 0;
      if (may) at[i] = SOFT;
    }
    flags = b === 'F' ? flags + 1 : 0;
    number = b === 'N' || (number && !spaced && 'IYPC'.includes(b));
    before = spaced ? 'S' : a;
    a = b; spaced = zero = false;
    i += c.length;
  }
  if (UNSPACED.test(text)) {
    for (const { segment, index } of words().segment(text)) {
      if (index && UNSPACED.test(segment[0]) && UNSPACED.test(text[index - 1])) at[index] ||= SOFT;
    }
  }
  at[text.length] ||= SOFT;
  return at;
};

const SPACE = /[\s\x1c-\x1f\x85]/, HELD = /[\u{a0}\u{2007}\u{202f}]/u;
/// White space a line may end in and drop.
export const isSpace = (c) => c === ' ' || (SPACE.test(c) && !HELD.test(c));
/// White space that holds two words together.
export const isHeldSpace = (c) => c >= '\x80' && HELD.test(c);
