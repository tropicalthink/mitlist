// The app's commonest things in five languages (public/words.tsv), and finding
// one from what somebody types: the start of a name, a name in another
// language, one slip. The app's own reader (frontend/lib/services/words) knows
// far more; this is enough to feel what it is like.
export interface Thing { id?: string; name: string; glyph: string; kind: string; }
interface Word { id: string; glyph: string; kind: string; shown: string; own: string[]; other: string[]; }

let things: Word[] = [];
let asked: Promise<void> | undefined;

/** ï to i, œ to oe, ß to ss, small letters. */
export const fold = (text: string) =>
  text.toLowerCase().normalize("NFD").replace(/\p{M}/gu, "").replace(/œ/g, "oe").replace(/ß/g, "ss").replace(/[’']/g, " ").trim();

export function loadWords(language: string) {
  return (asked ??= fetch("/words.tsv").then((answer) => (answer.ok ? answer.text() : "")).then((text) => {
    const mine = ["en", "de", "fr", "es", "nl"].indexOf(language);
    things = text.trim().split("\n").filter(Boolean).map((row) => {
      const [id, glyph, kind, ...names] = row.split("\t");
      const own = names[mine].split("/");
      return { id, glyph, kind, shown: own[0], own: own.map(fold), other: names.filter((_, i) => i !== mine).flatMap((of) => of.split("/")).map(fold) };
    });
  }).catch(() => { asked = undefined; }));
}

/** At most one letter wrong, missing, extra or swapped with the next. */
function oneSlip(a: string, b: string) {
  if (a === b) return true;
  if (Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  while (i < a.length && a[i] === b[i]) i++;
  if (a.slice(i + 1) === b.slice(i + 1) || a.slice(i) === b.slice(i + 1) || a.slice(i + 1) === b.slice(i)) return true;
  return a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2);
}

/** What was typed may be, likeliest first; `exact` when the first is its very name. */
export function find(text: string, limit = 4): { found: Thing[]; exact: boolean } {
  const q = fold(text);
  if (!q) return { found: [], exact: false };
  const score = (word: Word) => {
    if (word.own.includes(q)) return 100;
    if (word.own.some((name) => name.startsWith(q))) return 80;
    if (q.length > 1 && word.own.some((name) => name.includes(` ${q}`))) return 60;
    if (word.other.includes(q)) return 55;
    if (q.length > 3 && word.other.some((name) => name.startsWith(q))) return 50;
    if (q.length > 3 && word.own.some((name) => [q.length - 1, q.length, q.length + 1].some((n) => n <= name.length && n >= name.length - 3 && oneSlip(q, name.slice(0, n))))) return 40;
    return 0;
  };
  const ranked = things.map((word) => ({ word, score: score(word) })).filter((it) => it.score).sort((a, b) => b.score - a.score);
  const best = ranked[0]?.score ?? 0;
  return {
    // A slip is only a guess: it never stands beside a name that begins this way.
    found: ranked.filter((it) => best === 40 || it.score > 40).slice(0, limit).map(({ word }) => ({ id: word.id, name: word.shown, glyph: word.glyph, kind: word.kind })),
    exact: best === 100 || best === 55,
  };
}

/** "2 milk", "500 g flour", "eggs 10": the amount apart from the words. */
export function readAmount(text: string) {
  const unit = "(kg|g|l|ml|cl|dl|x|×)?";
  const front = text.match(new RegExp(`^(\\d+(?:[.,]\\d+)?)\\s*${unit}\\s+(.+)$`, "i"));
  const back = front ? null : text.match(new RegExp(`^(.+?)\\s+(\\d+(?:[.,]\\d+)?)\\s*${unit}$`, "i"));
  const [words, number, of] = front ? [front[3], front[1], front[2]] : back ? [back[1], back[2], back[3]] : [text, "", ""];
  return { words: words.trim(), amount: !number ? "" : !of || /[x×]/i.test(of) ? `${number}×` : `${number} ${of.toLowerCase()}` };
}
