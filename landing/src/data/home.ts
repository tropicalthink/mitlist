import type { SiteLanguage } from "./site";

// The home page's words. Say a thing once: a title that carries itself has no body.
export interface HomeCopy {
  metaTitle: string;
  /** Alt text of the social card (public/social/card-{language}.png). */
  socialAlt: string;
  metaDescription: string;
  beta: string;
  headline: string;
  intro: string;
  openApp: string;
  availability: string;
  overviewTitle: string;
  /** Titles of the working parts under it (their own words are in live.ts). */
  scenes: Record<"receipt" | "bins" | "week", string>;
  trustTitle: string;
  /** Each a title, one sentence and, where there is more to read, a link. */
  trust: Record<"scan" | "offline" | "source" | "ads", { title: string; body: string; link?: string }>;
  /** HouseholdPrice.astro; {n} is how many live there, {amount} each one's share. */
  price: Record<
    | "title" | "body" | "free" | "premium" | "onePerson" | "people" | "more" | "one" | "two" | "all" | "each"
    | "monthly" | "yearly" | "pace" | "month" | "year" | "note" | "monthlyAmount" | "yearlyAmount",
    string
  >;
  finalTitle: string;
}

export const homeCopy: Record<SiteLanguage, HomeCopy> = {
  en: {
    metaTitle: "Shared shopping list, chores and bills app | mitlist",
    socialAlt: "mitlist. The trick to living together. A red squirrel holds an acorn in both paws.",
    metaDescription: "One app for flatmates, couples and families: shared shopping lists, chore rotation, split bills, meal plans and a calendar. Free for up to four people.",
    beta: "Now in public beta",
    headline: "One shared place for the life you manage together.",
    intro: "Shopping, chores, bills and meals, in one app for everyone at home.",
    openApp: "Open mitlist",
    availability: "Free for households of up to four.",
    overviewTitle: "The everyday things, finally connected.",
    scenes: {
      receipt: "Snap the receipt. The expense fills itself in.",
      bins: "Tick a chore. The turn moves on.",
      week: "Plan dinner. Build the list."
    },
    trustTitle: "It runs on your terms.",
    trust: {
      scan: {
        title: "Scanning stays on your device",
        body: "Your phone or browser reads lists, receipts and recipes itself.",
        link: "What happens to your data"
      },
      offline: {
        title: "Works offline",
        body: "Your changes go out when you are back."
      },
      source: {
        title: "Open source",
        body: "The app and its server, under the AGPL.",
        link: "View the source"
      },
      ads: {
        title: "No ads, no data sale",
        body: "Households of five or more pay a subscription instead.",
        link: "How hosting is paid for"
      }
    },
    price: {
      title: "How many of you live together?",
      body: "Every feature is included. Only the size of your home sets the price.",
      free: "Free",
      premium: "Premium",
      onePerson: "1 person",
      people: "{n} people",
      more: "more",
      one: "just for you",
      two: "for both of you",
      all: "for all {n} of you",
      each: "{amount} each",
      monthly: "Monthly",
      yearly: "Yearly, −37%",
      pace: "How to pay",
      month: "a month",
      year: "a year",
      note: "From 5 people, one Premium covers everyone: €3.99 a month or €29.99 a year. Taxes are shown before payment; store prices may vary by region.",
      monthlyAmount: "€3.99",
      yearlyAmount: "€29.99"
    },
    finalTitle: "Bring the household together."
  },
  de: {
    metaTitle: "Gemeinsame Einkaufsliste, Putzplan & Kosten teilen | mitlist",
    socialAlt: "mitlist. Der Trick fürs Zusammenleben. Ein rotes Eichhörnchen hält eine Eichel in beiden Pfoten.",
    metaDescription: "Eine App für WG, Paare und Familien: gemeinsame Einkaufsliste, Putzplan, Kosten teilen, Essensplaner und Kalender. Kostenlos für bis zu vier Personen.",
    beta: "Jetzt in der öffentlichen Beta",
    headline: "Ein gemeinsamer Ort für alles, was du mit deinem Haushalt organisierst.",
    intro: "Einkauf, Putzplan, Kosten und Essen in einer App für alle zu Hause.",
    openApp: "mitlist öffnen",
    availability: "Kostenlos für Haushalte mit bis zu vier Personen.",
    overviewTitle: "Der Alltag, endlich verbunden.",
    scenes: {
      receipt: "Beleg fotografieren. Die Ausgabe füllt sich selbst aus.",
      bins: "Aufgabe abhaken. Die Reihe geht weiter.",
      week: "Essen planen. Liste bauen."
    },
    trustTitle: "Es läuft nach deinen Regeln.",
    trust: {
      scan: {
        title: "Scans bleiben auf deinem Gerät",
        body: "Dein Handy oder Browser liest Listen, Belege und Rezepte selbst.",
        link: "Was mit deinen Daten passiert"
      },
      offline: {
        title: "Funktioniert offline",
        body: "Deine Änderungen gehen raus, sobald du wieder Netz hast."
      },
      source: {
        title: "Open Source",
        body: "Die App und ihr Server, unter der AGPL.",
        link: "Quellcode ansehen"
      },
      ads: {
        title: "Keine Werbung, kein Datenverkauf",
        body: "Stattdessen zahlen Haushalte ab fünf Personen ein Abo.",
        link: "Wie das Hosting bezahlt wird"
      }
    },
    price: {
      title: "Wie viele seid ihr zu Hause?",
      body: "Alle Funktionen sind immer dabei. Nur die Größe eures Haushalts bestimmt den Preis.",
      free: "Kostenlos",
      premium: "Premium",
      onePerson: "1 Person",
      people: "{n} Personen",
      more: "weitere",
      one: "nur für dich",
      two: "für euch beide",
      all: "für euch {n} zusammen",
      each: "je {amount}",
      monthly: "Monatlich",
      yearly: "Jährlich, −37 %",
      pace: "Zahlungsweise",
      month: "im Monat",
      year: "im Jahr",
      note: "Ab 5 Personen gilt ein Premium für alle: 3,99 € im Monat oder 29,99 € im Jahr. Steuern siehst du vor dem Bezahlen; Store-Preise können regional abweichen.",
      monthlyAmount: "3,99 €",
      yearlyAmount: "29,99 €"
    },
    finalTitle: "Bring deinen Haushalt zusammen."
  },
  es: {
    metaTitle: "Lista de la compra compartida, tareas y gastos | mitlist",
    socialAlt: "mitlist. El truco para convivir. Una ardilla roja sostiene una bellota con las dos patas.",
    metaDescription: "Para pisos compartidos, parejas y familias: lista de la compra compartida, reparto de tareas, gastos compartidos y menú semanal. Gratis hasta cuatro personas.",
    beta: "Ya en beta pública",
    headline: "Un lugar compartido para todo lo que organizas con tu hogar.",
    intro: "Compra, tareas, gastos y comidas en una sola app para toda la casa.",
    openApp: "Abrir mitlist",
    availability: "Gratis para hogares de hasta cuatro personas.",
    overviewTitle: "Las cosas del día a día, por fin conectadas.",
    scenes: {
      receipt: "Haz una foto del tique. El gasto se rellena solo.",
      bins: "Marca una tarea. El turno pasa.",
      week: "Planifica la cena. Crea la lista."
    },
    trustTitle: "Funciona con tus reglas.",
    trust: {
      scan: {
        title: "Los escaneos se quedan en tu dispositivo",
        body: "Tu móvil o tu navegador lee listas, tiques y recetas por sí mismo.",
        link: "Qué pasa con tus datos"
      },
      offline: {
        title: "Funciona sin conexión",
        body: "Tus cambios salen en cuanto vuelves a tener red."
      },
      source: {
        title: "Código abierto",
        body: "La app y su servidor, bajo la AGPL.",
        link: "Ver el código"
      },
      ads: {
        title: "Sin anuncios ni venta de datos",
        body: "En su lugar, los hogares de cinco o más pagan una suscripción.",
        link: "Cómo se paga el alojamiento"
      }
    },
    price: {
      title: "¿Cuántas personas viven en casa?",
      body: "Todas las funciones están incluidas. Solo el tamaño del hogar cambia el precio.",
      free: "Gratis",
      premium: "Premium",
      onePerson: "1 persona",
      people: "{n} personas",
      more: "más",
      one: "solo para ti",
      two: "para los dos",
      all: "para los {n}",
      each: "{amount} cada uno",
      monthly: "Mensual",
      yearly: "Anual, −37 %",
      pace: "Forma de pago",
      month: "al mes",
      year: "al año",
      note: "A partir de 5 personas, un Premium cubre a todos: 3,99 € al mes o 29,99 € al año. Los impuestos se muestran antes de pagar; los precios de las tiendas pueden variar según la región.",
      monthlyAmount: "3,99 €",
      yearlyAmount: "29,99 €"
    },
    finalTitle: "Reúne a tu hogar."
  },
  fr: {
    metaTitle: "Liste de courses partagée, tâches et dépenses | mitlist",
    socialAlt: "mitlist. L’astuce pour vivre ensemble. Un écureuil roux tient un gland entre ses pattes.",
    metaDescription: "Colocation, couple ou famille : liste de courses partagée, tâches ménagères en rotation, dépenses partagées et planning repas. Gratuit jusqu’à quatre personnes.",
    beta: "Désormais en bêta publique",
    headline: "Un espace commun pour tout ce que tu organises avec ton foyer.",
    intro: "Courses, ménage, dépenses et repas dans une seule app pour toute la maison.",
    openApp: "Ouvrir mitlist",
    availability: "Gratuit pour les foyers de quatre personnes maximum.",
    overviewTitle: "Le quotidien, enfin relié.",
    scenes: {
      receipt: "Photographie le ticket. La dépense se remplit seule.",
      bins: "Coche une tâche. Le tour passe.",
      week: "Planifie le dîner. Crée la liste."
    },
    trustTitle: "Selon tes règles.",
    trust: {
      scan: {
        title: "Les scans restent sur ton appareil",
        body: "Ton téléphone ou ton navigateur lit lui-même listes, tickets et recettes.",
        link: "Ce que deviennent tes données"
      },
      offline: {
        title: "Fonctionne hors ligne",
        body: "Tes changements partent dès que le réseau revient."
      },
      source: {
        title: "Open source",
        body: "L’app et son serveur, sous licence AGPL.",
        link: "Voir le code"
      },
      ads: {
        title: "Sans publicité ni vente de données",
        body: "À la place, les foyers de cinq personnes ou plus paient un abonnement.",
        link: "Comment l’hébergement est financé"
      }
    },
    price: {
      title: "Vous êtes combien à la maison ?",
      body: "Toutes les fonctions sont incluses. Seule la taille du foyer change le prix.",
      free: "Gratuit",
      premium: "Premium",
      onePerson: "1 personne",
      people: "{n} personnes",
      more: "de plus",
      one: "rien que pour toi",
      two: "pour vous deux",
      all: "pour vous {n}",
      each: "{amount} chacun",
      monthly: "Mensuel",
      yearly: "Annuel, −37 %",
      pace: "Paiement",
      month: "par mois",
      year: "par an",
      note: "À partir de 5 personnes, un seul Premium couvre tout le monde : 3,99 € par mois ou 29,99 € par an. Les taxes s’affichent avant le paiement ; les prix des stores peuvent varier selon la région.",
      monthlyAmount: "3,99 €",
      yearlyAmount: "29,99 €"
    },
    finalTitle: "Rassemble ton foyer."
  },
  nl: {
    metaTitle: "Gedeelde boodschappenlijst, taken en kosten | mitlist",
    socialAlt: "mitlist. De truc van samenwonen. Een rode eekhoorn houdt een eikel in beide pootjes.",
    metaDescription: "Voor studentenhuis, stel en gezin: gedeelde boodschappenlijst, schoonmaakrooster, kosten delen, weekmenu en agenda. Gratis voor huishoudens tot vier personen.",
    beta: "Nu in openbare bèta",
    headline: "Eén gedeelde plek voor alles wat je met je huishouden regelt.",
    intro: "Boodschappen, klusjes, kosten en eten in één app voor iedereen thuis.",
    openApp: "Open mitlist",
    availability: "Gratis voor huishoudens tot vier personen.",
    overviewTitle: "De dagelijkse dingen, eindelijk verbonden.",
    scenes: {
      receipt: "Fotografeer de bon. De uitgave vult zichzelf in.",
      bins: "Vink een klusje af. De beurt gaat door.",
      week: "Plan het eten. Maak de lijst."
    },
    trustTitle: "Op jouw voorwaarden.",
    trust: {
      scan: {
        title: "Scans blijven op je apparaat",
        body: "Je telefoon of browser leest lijsten, bonnen en recepten zelf.",
        link: "Wat er met je gegevens gebeurt"
      },
      offline: {
        title: "Werkt offline",
        body: "Je wijzigingen gaan mee zodra je weer bereik hebt."
      },
      source: {
        title: "Open source",
        body: "De app en de server, onder de AGPL.",
        link: "Bekijk de broncode"
      },
      ads: {
        title: "Geen advertenties of gegevensverkoop",
        body: "In plaats daarvan betalen huishoudens vanaf vijf personen een abonnement.",
        link: "Hoe de hosting betaald wordt"
      }
    },
    price: {
      title: "Met hoeveel wonen jullie samen?",
      body: "Alle functies zitten erbij. Alleen de grootte van je huishouden bepaalt de prijs.",
      free: "Gratis",
      premium: "Premium",
      onePerson: "1 persoon",
      people: "{n} personen",
      more: "meer",
      one: "alleen voor jou",
      two: "voor jullie tweeën",
      all: "voor {n} personen samen",
      each: "{amount} per persoon",
      monthly: "Maandelijks",
      yearly: "Jaarlijks, −37%",
      pace: "Betaalwijze",
      month: "per maand",
      year: "per jaar",
      note: "Vanaf 5 personen dekt één Premium iedereen: € 3,99 per maand of € 29,99 per jaar. Belasting zie je vóór je betaalt; prijzen in de appstores kunnen per regio verschillen.",
      monthlyAmount: "€ 3,99",
      yearlyAmount: "€ 29,99"
    },
    finalTitle: "Breng je huishouden samen."
  }
};
