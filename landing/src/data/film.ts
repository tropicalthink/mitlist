// The film (landing/film): its files, its chapters and the words round it.
import fs from "node:fs";
import path from "node:path";
import type { SiteLanguage } from "./site";

/** A new cut gets a new number: browsers keep the files for a long time. */
export const film = {
  wide: { webp: "/film/film-1.webp", av1: "/film/film-1.av1.mp4", h264: "/film/film-1.mp4" },
  tall: { webp: "/film/film-1-tall.webp", av1: "/film/film-1-tall.av1.mp4", h264: "/film/film-1-tall.mp4" },
};

/** The videos are not in git (landing/film/README.md). Without them the page shows the picture alone. */
export const hasFilm = [film.wide, film.tall].every((cut) => [cut.av1, cut.h264].every((file) => fs.existsSync(path.join(process.cwd(), "public", file))));

export const seconds = 53;
/** When each chapter starts, in the order of `chapters` below. */
export const starts = [0, 4.7, 12.8, 20.7, 33.2, 40.2];

interface Copy { shows: string; play: string; pause: string; full: string; chapters: [string, string, string, string, string, string] }

export const filmCopy: Record<SiteLanguage, Copy> = {
  en: {
    shows: "A film of the app: a shopping list on paper is scanned, the week’s dinners add to it, two people tick it off in their own ink, the shop is split and the bins are taken out.",
    play: "Play", pause: "Pause", full: "Full screen",
    chapters: ["Write it", "Scan it", "Plan dinners", "Shop together", "Split it", "Take turns"],
  },
  de: {
    shows: "Ein Film der App: Ein Einkaufszettel wird gescannt, die Abendessen der Woche kommen dazu, zwei haken in ihrer Farbe ab, der Einkauf wird aufgeteilt und der Müll rausgebracht.",
    play: "Abspielen", pause: "Pause", full: "Vollbild",
    chapters: ["Aufschreiben", "Scannen", "Essen planen", "Einkaufen", "Aufteilen", "Abwechseln"],
  },
  es: {
    shows: "Una película de la app: se escanea una lista en papel, se suman las cenas de la semana, dos personas la tachan con su color, se reparte la compra y se saca la basura.",
    play: "Reproducir", pause: "Pausar", full: "Pantalla completa",
    chapters: ["Apuntar", "Escanear", "Planear cenas", "Comprar juntos", "Repartir", "Turnarse"],
  },
  fr: {
    shows: "Un film de l’app : une liste sur papier est scannée, les dîners de la semaine s’y ajoutent, deux personnes la cochent chacune de sa couleur, les courses sont partagées et les poubelles sorties.",
    play: "Lire", pause: "Pause", full: "Plein écran",
    chapters: ["Noter", "Scanner", "Prévoir", "Faire les courses", "Partager", "Alterner"],
  },
  nl: {
    shows: "Een film van de app: een briefje wordt gescand, de maaltijden van de week komen erbij, twee mensen vinken af in hun eigen kleur, de boodschappen worden verdeeld en het vuilnis gaat naar buiten.",
    play: "Afspelen", pause: "Pauze", full: "Volledig scherm",
    chapters: ["Opschrijven", "Scannen", "Eten plannen", "Samen halen", "Verdelen", "Om de beurt"],
  },
};
