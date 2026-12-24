// What is on the page's shopping list. The list itself, the receipt and the
// week all read this one, so what happens in one shows in the others.
import { fold, type Thing } from "./words";

export interface Line extends Thing { ticked: boolean; mine: boolean; amount: string; }
type News = { kind: "added" | "removed" | "ticked"; line: Line; by: number };

const listeners: Array<(news: News) => void> = [];
const tell = (news: News) => listeners.forEach((listener) => listener(news));

export const basket = {
  lines: [] as Line[],
  hear: (listener: (news: News) => void) => { listeners.push(listener); },
  /** The line that is this thing already, whatever it is called. */
  has: (thing: Thing) => basket.lines.find((line) => (thing.id && line.id === thing.id) || fold(line.name) === fold(thing.name)),
  add(thing: Thing, { amount = "", mine = false, by = 0 } = {}) {
    const line = { ...thing, amount, mine, ticked: false };
    basket.lines.push(line);
    tell({ kind: "added", line, by });
    return line;
  },
  remove(line: Line) {
    basket.lines = basket.lines.filter((other) => other !== line);
    tell({ kind: "removed", line, by: 0 });
  },
  tick(line: Line, ticked: boolean, by = 0) {
    if (line.ticked === ticked) return;
    line.ticked = ticked;
    tell({ kind: "ticked", line, by });
  },
};

export const still = window.matchMedia("(prefers-reduced-motion: reduce)");
export const wait = (ms: number) => new Promise((done) => setTimeout(done, ms));

/** Runs once, the first time enough of an element is in view (at once without an observer). */
export function whenSeen(element: Element, run: () => void, threshold = 0.5) {
  if (!("IntersectionObserver" in window)) return run();
  const seen = new IntersectionObserver((entries) => {
    if (!entries.some((entry) => entry.isIntersecting)) return;
    seen.disconnect();
    run();
  }, { threshold });
  seen.observe(element);
}
