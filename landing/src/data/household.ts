// The household that lives on this page: the same people in the list, on the
// receipt, on the bins and in the price, each in the ink the app gives them.
import { hands, penRing } from "./pen";
import type { SiteLanguage } from "./site";

export const you: Record<SiteLanguage, string> = { en: "You", de: "Du", es: "Tú", fr: "Toi", nl: "Jij" };

/** The first [count] people; `ink` is a class with their colours (global.css). */
export function household(language: SiteLanguage, count = 4) {
  return [[you[language], "MB"], ["Jonas", "JW"], ["Sam", "SO"], ["Lea", "LK"], ["Noor", "NA"], ["Tom", "TV"], ["Mia", "MR"], ["Eva", "EH"]]
    .slice(0, count)
    .map(([name, initials], i) => ({ name, initials, ink: `ink-${i % 6}`, ring: penRing(hands[i % hands.length], 72) }));
}
