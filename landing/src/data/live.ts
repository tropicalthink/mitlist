// What the working parts of the home page start with, in five languages: one
// household's list, its receipt, its bins and its week. Things are named and
// drawn as the app names and draws them (public/words.tsv, from its word list).
import fs from "node:fs";
import path from "node:path";
import { supportedLanguages, type SiteLanguage } from "./site";

const order = ["en", "de", "fr", "es", "nl"];
const words = new Map(fs.readFileSync(path.resolve("public/words.tsv"), "utf8").trim().split("\n").map((row) => {
  const [id, glyph, kind, ...names] = row.split("\t");
  return [id, { glyph, kind, names }] as const;
}));

export function thing(id: string, language: SiteLanguage) {
  const found = words.get(id);
  if (!found) throw new Error(`words.tsv has no "${id}"`);
  return { id, glyph: found.glyph, name: found.names[order.indexOf(language)].split("/")[0] };
}

/** On the list already, the first of them ticked; `by` is who from the household. */
export const onList: Array<{ id: string; amount?: string; ticked?: boolean; by?: number }> = [
  { id: "coffee", ticked: true, by: 2 },
  { id: "bread" },
  { id: "eggs", amount: "10×" },
  { id: "banana", amount: "6×" },
  { id: "spinach" },
  { id: "dish_soap" },
];

/** What the list types by itself, once, for someone who only watches. */
export const typed = "oat_milk";

/** The receipt: cents, and who shares a line (everyone when left out). */
export const receipt: Array<{ id: string; cents: number; who?: number[] }> = [
  { id: "bread", cents: 279 },
  { id: "eggs", cents: 329 },
  { id: "coffee", cents: 649, who: [0, 2] },
  { id: "spinach", cents: 199 },
  { id: "dish_soap", cents: 189 },
];

/** The week, Monday first: what is for dinner and what goes in the shop for it. */
export const week: Array<{ dinner?: keyof Copy["dinners"]; shop?: string[] }> = [
  { dinner: "shakshuka", shop: ["tomato", "bell_pepper", "eggs"] },
  { dinner: "risotto", shop: ["mushrooms", "rice", "parmesan"] },
  { dinner: "leftovers" },
  { dinner: "pizza", shop: ["flour", "mozzarella", "tomato"] },
  { dinner: "out" },
  { dinner: "curry", shop: ["chickpeas", "coconut_milk", "onion"] },
  {},
];

interface Copy {
  list: string; need: string; try: string; added: string; onIt: string; asTyped: string; left: string; done: string;
  shop: string; total: string; tap: string; takeOff: string;
  bins: string; ticked: string;
  weekShop: string; undo: string; onList: string; free: string;
  dinners: { shakshuka: string; risotto: string; leftovers: string; pizza: string; out: string; curry: string };
  app: string; back: string; on: string;
}

export const liveCopy: Record<SiteLanguage, Copy> = {
  en: {
    list: "Groceries", need: "What do you need?", try: "A mitlist list you can use", added: "{name} added", onIt: "On the list", asTyped: "Add “{name}”", left: "{n} to get", done: "All in",
    shop: "Corner shop", total: "Total", tap: "Someone’s not having any? Tap them off the line.", takeOff: "{person} shares {name}",
    bins: "Take out the bins", ticked: "Done. {person} is next.",
    weekShop: "Shop for this week", undo: "Undo", onList: "{n} things on the list", free: "Free",
    dinners: { shakshuka: "Shakshuka", risotto: "Mushroom risotto", leftovers: "Leftovers", pizza: "Homemade pizza", out: "Eating out", curry: "Chickpea curry" },
    app: "And here’s the app itself.", back: "Previous screens", on: "More screens",
  },
  de: {
    list: "Einkauf", need: "Was brauchst du?", try: "Eine mitlist-Liste zum Ausprobieren", added: "{name} hinzugefügt", onIt: "Auf der Liste", asTyped: "„{name}“ hinzufügen", left: "Noch {n}", done: "Alles da",
    shop: "Supermarkt", total: "Gesamt", tap: "Jemand isst nicht mit? Einfach von der Zeile tippen.", takeOff: "{person} teilt sich {name}",
    bins: "Müll rausbringen", ticked: "Erledigt. Als Nächstes: {person}.",
    weekShop: "Für diese Woche einkaufen", undo: "Rückgängig", onList: "{n} Dinge auf der Liste", free: "Frei",
    dinners: { shakshuka: "Shakshuka", risotto: "Pilzrisotto", leftovers: "Reste", pizza: "Pizza vom Blech", out: "Auswärts essen", curry: "Kichererbsen-Curry" },
    app: "Und so sieht die App aus.", back: "Vorige Bildschirme", on: "Weitere Bildschirme",
  },
  es: {
    list: "Compra", need: "¿Qué necesitas?", try: "Una lista de mitlist para probar", added: "{name}: en la lista", onIt: "En la lista", asTyped: "Añadir «{name}»", left: "Faltan {n}", done: "Todo listo",
    shop: "Supermercado", total: "Total", tap: "¿Alguien no come de esto? Quítalo de la línea con un toque.", takeOff: "{person} comparte {name}",
    bins: "Sacar la basura", ticked: "Hecho. Ahora le toca a {person}.",
    weekShop: "Comprar para esta semana", undo: "Deshacer", onList: "{n} cosas en la lista", free: "Libre",
    dinners: { shakshuka: "Shakshuka", risotto: "Risotto de setas", leftovers: "Sobras", pizza: "Pizza casera", out: "Comer fuera", curry: "Curry de garbanzos" },
    app: "Y así es la app.", back: "Pantallas anteriores", on: "Más pantallas",
  },
  fr: {
    list: "Courses", need: "De quoi as-tu besoin ?", try: "Une liste mitlist à essayer", added: "{name} : sur la liste", onIt: "Dans la liste", asTyped: "Ajouter « {name} »", left: "Encore {n}", done: "Tout y est",
    shop: "Supermarché", total: "Total", tap: "Quelqu’un n’en prend pas ? Touche ses initiales sur la ligne.", takeOff: "{person} partage {name}",
    bins: "Sortir les poubelles", ticked: "Fait. Au tour de {person}.",
    weekShop: "Faire les courses de la semaine", undo: "Annuler", onList: "{n} choses sur la liste", free: "Libre",
    dinners: { shakshuka: "Shakshuka", risotto: "Risotto aux champignons", leftovers: "Restes", pizza: "Pizza maison", out: "Repas à l’extérieur", curry: "Curry de pois chiches" },
    app: "Et voici l’app.", back: "Écrans précédents", on: "Autres écrans",
  },
  nl: {
    list: "Boodschappen", need: "Wat heb je nodig?", try: "Een mitlist-lijst om te proberen", added: "{name} toegevoegd", onIt: "Op de lijst", asTyped: "“{name}” toevoegen", left: "Nog {n}", done: "Alles binnen",
    shop: "Supermarkt", total: "Totaal", tap: "Iemand eet niet mee? Tik diegene van de regel.", takeOff: "{person} deelt {name}",
    bins: "Vuilnis buitenzetten", ticked: "Klaar. Volgende beurt: {person}.",
    weekShop: "Boodschappen voor deze week", undo: "Ongedaan maken", onList: "{n} dingen op de lijst", free: "Vrij",
    dinners: { shakshuka: "Shakshuka", risotto: "Paddenstoelen-risotto", leftovers: "Restjes", pizza: "Zelfgemaakte pizza", out: "Uit eten", curry: "Kikkererwten-curry" },
    app: "En zo ziet de app eruit.", back: "Vorige schermen", on: "Meer schermen",
  },
};

/** Monday to Sunday, short, in the page's language. */
export const weekdays = Object.fromEntries(supportedLanguages.map((language) => [language,
  Array.from({ length: 7 }, (_, i) => new Intl.DateTimeFormat(language, { weekday: "short", timeZone: "UTC" }).format(new Date(Date.UTC(2026, 0, 5 + i)))),
])) as Record<SiteLanguage, string[]>;
