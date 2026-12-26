// Holds the text of our engine to CanvasKit's: every line break, height, width,
// selection box and tap position, over the app's own strings in five languages
// and made-up ones, in styles and widths picked by a seed.
//
//   node web_engine/test/text.mjs [--seeds 1-40] [--each 60] [--by 0.02] [--show 12]

import { appStrings, arg, open, random } from './browser.mjs';

const [first, last = first] = arg('seeds', '1-20').split('-').map(Number);
const each = Number(arg('each', 60)), by = Number(arg('by', 0.02)), show = Number(arg('show', 12)), least = Number(arg('least', 20));
const strings = appStrings();
const MADE_UP = [
  'Donaudampfschifffahrtsgesellschaftskapitänsmütze', 'https://app.mitlist.me/join/K7PM-3XQD?server=home.example.org&x=1',
  '1½ tbsp (2–3 g) salt/pepper', '“Quoted” ‘words’ «ici» — dash – en-dash', 'a-b well-known e-mail -5 +3 5% €12.50 12,50 € $1,234.56',
  'e\u{301}te\u{301} cafe\u{301}', 'one\u{a0}held\u{a0}together 10\u{202f}000 km', 'soft\u{ad}hyphen\u{ad}ated', 'zero\u{200b}width',
  'end with spaces   ', '   start with spaces', 'two\n\nbreaks\n', '\n', ' ', 'x', 'A...B?!', "l'huile d'olive, qu'est-ce", 'AVAWA To. Ty, r. f, 11:30-12:45',
  'Straße Größe ÄÖÜ ß', '¿Qué? ¡Sí!', 'Sam & Alex (2/3)', '3x4 1x1 -> => <- ...', 'name@example.org', '#1 @home *star* _under_ ~x~ |a|b| {c} [d] \\e',
];
// What our two fonts lack CanvasKit would fetch a font for, and what they join
// into one sign it spaces as one: neither is compared.
const written = (text, { families, letterSpacing, rtl }) => {
  if (families?.[0] === 'Space Grotesk') text = text.replace(/\u{202f}/gu, ' ');
  return letterSpacing || rtl ? text.replace(/<?[-=]+>|<[-=]+/g, '') : text;
};
const pick = (r, list) => list[Math.floor(r() * list.length)];
const maybe = (r, chance, value) => r() < chance ? value() : undefined;

const style = (r, all = true) => ({
  size: pick(r, [10, 11, 12, 13, 14, 14, 15, 16, 16, 18, 20, 22, 24, 28, 14 * 1.3, 32]),
  weight: pick(r, ['Normal', 'Normal', 'Medium', 'SemiBold', 'Bold']),
  ...(all ? { families: r() < 0.25 ? ['Space Grotesk'] : ['Inter'] } : {}),
  height: maybe(r, 0.6, () => pick(r, [1, 1.2, 1.25, 1.35, 1.4, 1.43, 1.5, 2, 0.9])),
  evenly: r() < 0.4, // (Letters drawn closer lose their ligatures in a browser, not in Skia.)
  letterSpacing: maybe(r, 0.25, () => pick(r, [0.1, 0.25, 0.5, 0.8, 1.5])),
  features: maybe(r, 0.2, () => [{ name: 'tnum', value: 1 }]),
});
const description = (r) => {
  const words = () => {
    const text = r() < 0.7 ? pick(r, strings) : pick(r, MADE_UP);
    return r() < 0.15 ? text + ' ' + pick(r, MADE_UP) : text;
  };
  const spans = [{ text: words() }];
  if (r() < 0.35) spans.push({ text: ' ' + words(), style: style(r) });
  if (r() < 0.15) spans.push({ hole: { width: 10 + r() * 30, height: 8 + r() * 40, align: pick(r, ['Baseline', 'Middle', 'Top', 'Bottom', 'AboveBaseline', 'BelowBaseline']) } }, { text: words() });
  const base = style(r), rtl = r() < 0.03;
  for (const span of spans) if (span.text) span.text = written(span.text, { ...base, ...span.style, rtl });
  return {
    spans, style: base, width: r() < 0.1 ? undefined : Math.round(least + r() * r() * 700) + (r() < 0.3 ? r() : 0),
    align: pick(r, [undefined, undefined, 'Center', 'Right', 'End']), rtl,
    maxLines: maybe(r, 0.35, () => pick(r, [1, 1, 2, 3])), // (Dots in a line that runs to the left are not where Skia has them.)
    ellipsis: rtl ? undefined : maybe(r, 0.35, () => '…'),
    behavior: pick(r, [undefined, undefined, 'DisableAll', 'DisableFirstAscent', 'DisableLastDescent']),
    strut: maybe(r, 0.3, () => ({ size: base.size, height: base.height, evenly: base.evenly, forced: r() < 0.5, leading: maybe(r, 0.2, () => 0.1) })),
  };
};
const asks = (r) => ({
  ranges: Array.from({ length: 5 }, () => {
    const a = r(), b = r();
    return [Math.min(a, b), Math.max(a, b), pick(r, ['Tight', 'Max', 'IncludeLineSpacingMiddle', 'IncludeLineSpacingTop', 'IncludeLineSpacingBottom', 'Strut']), 'Tight'];
  }),
  points: Array.from({ length: 8 }, () => [r(), r()]), at: Array.from({ length: 4 }, r),
});

const { page, close } = await open();
let wrong = 0, done = 0;
const kinds = {};
for (let seed = first; seed <= last; seed++) {
  const r = random(seed);
  const work = Array.from({ length: each }, () => [description(r), asks(r)]);
  const found = await page.evaluate(([work, by]) => work.map(([d, a]) => {
    try { return differences(measured(pair.real, d, a), measured(pair.light, d, a), by); } catch (e) { return ['threw: ' + e.stack.slice(0, 300)]; }
  }), [work, by]);
  found.forEach((list, i) => {
    done++;
    if (!list.length) return;
    wrong++;
    for (const what of new Set(list.map((l) => l.split(/[.:]/)[0]))) kinds[what] = (kinds[what] ?? 0) + 1;
    if (wrong <= show) console.log(`seed ${seed} #${i}\n  ${JSON.stringify(work[i][0])}\n  ${list.slice(0, 8).join('\n  ')}${/^(rects|places|glyphs)/.test(list[0]) ? '\n  asked ' + JSON.stringify(work[i][1]) : ''}`);
  });
}
console.log(`${done - wrong} of ${done} texts the same`, kinds);
await close();
process.exitCode = wrong ? 1 : 0;
