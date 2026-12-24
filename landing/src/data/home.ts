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
  replay: string;
  smartTitle: string;
  moments: Array<{ title: string; body?: string; beforeAlt: string; afterAlt: string }>;
  overviewTitle: string;
  flows: Record<"meals" | "home" | "calendar", { title: string; alt: string }>;
  features: Array<{ title: string; body: string }>;
  trustTitle: string;
  trust: Record<"scan" | "offline" | "source" | "ads", { title: string; body?: string; link?: string }>;
  /** HouseholdPrice.astro; {n} is how many live there, {amount} each one's share. */
  price: Record<
    | "title" | "body" | "free" | "premium" | "you" | "onePerson" | "people" | "one" | "two" | "all" | "each"
    | "monthly" | "yearly" | "pace" | "month" | "year" | "note" | "monthlyAmount" | "yearlyAmount",
    string
  >;
  finalTitle: string;
}

export const homeCopy: Record<SiteLanguage, HomeCopy> = {
  en: {
    metaTitle: "Shared shopping list, chores and bills app | mitlist",
    socialAlt: "mitlist: a shared shopping list on a phone",
    metaDescription: "One app for flatmates, couples and families: shared shopping lists, chore rotation, split bills, meal plans and a calendar. Free for up to four people.",
    beta: "Now in public beta",
    headline: "One shared place for the life you manage together.",
    intro: "Shopping, chores, bills and meals, in one app for everyone at home.",
    openApp: "Open mitlist",
    availability: "Free for households of up to four.",
    replay: "Play again",
    smartTitle: "It works things out by itself.",
    moments: [
      {
        title: "Start typing. It knows what you mean.",
        beforeAlt: "A shopping list with “oat milk” typed in the add line and the matching suggestion below it.",
        afterAlt: "Oat milk added to the shopping list."
      },
      {
        title: "Snap the receipt. The expense fills itself in.",
        body: "Shop, total, date and items, read on your device.",
        beforeAlt: "The Money tab with recent expenses and what each person owes or lent.",
        afterAlt: "A new expense filled in from a photographed receipt: store, amount, category, split equally, date and the items."
      },
      {
        title: "Tick a chore. The turn moves on.",
        body: "No rota on the fridge.",
        beforeAlt: "Chores showing whose turn each one is.",
        afterAlt: "The chore ticked off and its next turn given to the next person."
      }
    ],
    overviewTitle: "The everyday things, finally connected.",
    flows: {
      meals: {
        title: "Plan dinner. Build the list.",
        alt: "The week’s meal plan with a button that builds the shopping list."
      },
      home: {
        title: "It opens on what needs you.",
        alt: "The household’s Home screen: what needs you, the pinwall and recent activity."
      },
      calendar: {
        title: "See the week as a household.",
        alt: "A week in the household calendar with meals, chores and an expense."
      }
    },
    features: [
      {
        title: "Shared shopping lists",
        body: "Live for everyone, sorted by aisle."
      },
      {
        title: "Split bills",
        body: "Equally, by share or item by item."
      },
      {
        title: "Chore rotation",
        body: "Fair turns, with reminders."
      },
      {
        title: "Meal planner",
        body: "Dinner goes straight onto the list."
      },
      {
        title: "Household calendar",
        body: "Meals, chores and bills in one week."
      },
      {
        title: "Pinwall",
        body: "Notes and photos for everyone."
      }
    ],
    trustTitle: "It runs on your terms.",
    trust: {
      scan: {
        title: "Scanning stays on your device",
        link: "What happens to your data"
      },
      offline: {
        title: "Works offline",
        body: "Your changes go out when you are back."
      },
      source: {
        title: "Open source",
        link: "View the source"
      },
      ads: {
        title: "No ads. No data sale.",
        link: "How hosting is paid for"
      }
    },
    price: {
      title: "How many of you live together?",
      body: "Every feature is included. Only the size of your home sets the price.",
      free: "Free",
      premium: "Premium",
      you: "You",
      onePerson: "1 person",
      people: "{n} people",
      one: "just for you",
      two: "for both of you",
      all: "for all {n} of you",
      each: "{amount} each",
      monthly: "Monthly",
      yearly: "Yearly, −37%",
      pace: "How to pay",
      month: "a month",
      year: "a year",
      note: "Free up to 4 people. From 5, one Premium covers everyone: €3.99 a month or €29.99 a year. Taxes are shown before payment; store prices may vary by region.",
      monthlyAmount: "€3.99",
      yearlyAmount: "€29.99"
    },
    finalTitle: "Bring the household together."
  },
  de: {
    metaTitle: "Gemeinsame Einkaufsliste, Putzplan & Kosten teilen | mitlist",
    socialAlt: "mitlist: eine gemeinsame Einkaufsliste auf einem Handy",
    metaDescription: "Eine App für WG, Paare und Familien: gemeinsame Einkaufsliste, Putzplan, Kosten teilen, Essensplaner und Kalender. Kostenlos für bis zu vier Personen.",
    beta: "Jetzt in der öffentlichen Beta",
    headline: "Ein gemeinsamer Ort für alles, was du mit deinem Haushalt organisierst.",
    intro: "Einkauf, Putzplan, Kosten und Essen in einer App für alle zu Hause.",
    openApp: "mitlist öffnen",
    availability: "Kostenlos für Haushalte mit bis zu vier Personen.",
    replay: "Noch einmal",
    smartTitle: "Es denkt von selbst mit.",
    moments: [
      {
        title: "Losschreiben. Es weiß, was gemeint ist.",
        beforeAlt: "Eine Einkaufsliste mit „Hafermilch“ in der Eingabezeile und dem passenden Vorschlag darunter.",
        afterAlt: "Hafermilch steht jetzt auf der Einkaufsliste."
      },
      {
        title: "Beleg fotografieren. Die Ausgabe füllt sich selbst aus.",
        body: "Laden, Summe, Datum und Artikel, auf deinem Gerät gelesen.",
        beforeAlt: "Der Bereich Geld mit den letzten Ausgaben und dem, was jede Person schuldet oder ausgelegt hat.",
        afterAlt: "Eine neue Ausgabe, aus einem fotografierten Beleg ausgefüllt: Laden, Betrag, Kategorie, gleichmäßig aufgeteilt, Datum und Positionen."
      },
      {
        title: "Aufgabe abhaken. Die Reihe geht weiter.",
        body: "Kein Putzplan am Kühlschrank.",
        beforeAlt: "Aufgaben mit der Angabe, wer jeweils dran ist.",
        afterAlt: "Die Aufgabe ist abgehakt, und die nächste Person ist dran."
      }
    ],
    overviewTitle: "Die Alltagssachen—endlich miteinander verbunden.",
    flows: {
      meals: {
        title: "Essen planen. Liste bauen.",
        alt: "Der Essensplan der Woche mit einer Schaltfläche, die die Einkaufsliste erstellt."
      },
      home: {
        title: "Zuerst kommt, was ansteht.",
        alt: "Die Startseite des Haushalts: was ansteht, die Pinnwand und die letzten Aktivitäten."
      },
      calendar: {
        title: "Die Woche gemeinsam sehen.",
        alt: "Eine Woche im Haushaltskalender mit Mahlzeiten, Aufgaben und einer Ausgabe."
      }
    },
    features: [
      {
        title: "Gemeinsame Einkaufsliste",
        body: "Live für alle, nach Gängen sortiert."
      },
      {
        title: "Kosten teilen",
        body: "Gleichmäßig, nach Anteilen oder pro Artikel."
      },
      {
        title: "Putzplan im Wechsel",
        body: "Faire Reihenfolge, mit Erinnerung."
      },
      {
        title: "Essensplaner",
        body: "Das Abendessen landet direkt auf der Liste."
      },
      {
        title: "Haushaltskalender",
        body: "Essen, Putzplan und Rechnungen in einer Woche."
      },
      {
        title: "Pinnwand",
        body: "Notizen und Fotos für alle."
      }
    ],
    trustTitle: "Es läuft nach deinen Regeln.",
    trust: {
      scan: {
        title: "Scans bleiben auf deinem Gerät",
        link: "Was mit deinen Daten passiert"
      },
      offline: {
        title: "Funktioniert offline",
        body: "Deine Änderungen gehen raus, sobald du wieder Netz hast."
      },
      source: {
        title: "Open Source",
        link: "Quellcode ansehen"
      },
      ads: {
        title: "Keine Werbung. Kein Datenverkauf.",
        link: "Wie das Hosting bezahlt wird"
      }
    },
    price: {
      title: "Wie viele seid ihr zu Hause?",
      body: "Alle Funktionen sind immer dabei. Nur die Größe eures Haushalts bestimmt den Preis.",
      free: "Kostenlos",
      premium: "Premium",
      you: "Du",
      onePerson: "1 Person",
      people: "{n} Personen",
      one: "nur für dich",
      two: "für euch beide",
      all: "für euch {n} zusammen",
      each: "je {amount}",
      monthly: "Monatlich",
      yearly: "Jährlich, −37 %",
      pace: "Zahlungsweise",
      month: "im Monat",
      year: "im Jahr",
      note: "Bis 4 Personen kostenlos. Ab 5 gilt ein Premium für alle: 3,99 € im Monat oder 29,99 € im Jahr. Steuern siehst du vor dem Bezahlen; Store-Preise können regional abweichen.",
      monthlyAmount: "3,99 €",
      yearlyAmount: "29,99 €"
    },
    finalTitle: "Bring deinen Haushalt zusammen."
  },
  es: {
    metaTitle: "Lista de la compra compartida, tareas y gastos | mitlist",
    socialAlt: "mitlist: una lista de la compra compartida en un teléfono",
    metaDescription: "Para pisos compartidos, parejas y familias: lista de la compra compartida, reparto de tareas, gastos compartidos y menú semanal. Gratis hasta cuatro personas.",
    beta: "Ya en beta pública",
    headline: "Un lugar compartido para todo lo que organizas con tu hogar.",
    intro: "Compra, tareas, gastos y comidas en una sola app para toda la casa.",
    openApp: "Abrir mitlist",
    availability: "Gratis para hogares de hasta cuatro personas.",
    replay: "Ver otra vez",
    smartTitle: "Resuelve los detalles por sí solo.",
    moments: [
      {
        title: "Empieza a escribir. Sabe lo que quieres decir.",
        beforeAlt: "Una lista de la compra con «leche de avena» escrita en la línea para añadir y la sugerencia que corresponde debajo.",
        afterAlt: "La leche de avena añadida a la lista de la compra."
      },
      {
        title: "Haz una foto del tique. El gasto se rellena solo.",
        body: "Tienda, total, fecha y productos, leídos en tu dispositivo.",
        beforeAlt: "La pestaña Dinero con los últimos gastos y lo que debe o ha prestado cada persona.",
        afterAlt: "Un gasto nuevo rellenado a partir de un tique fotografiado: tienda, importe, categoría, a partes iguales, fecha y artículos."
      },
      {
        title: "Marca una tarea. El turno pasa.",
        body: "Sin turnos pegados en la nevera.",
        beforeAlt: "Tareas con a quién le toca cada una.",
        afterAlt: "La tarea marcada y el siguiente turno asignado a la siguiente persona."
      }
    ],
    overviewTitle: "Las cosas del día a día, por fin conectadas.",
    flows: {
      meals: {
        title: "Planifica la cena. Crea la lista.",
        alt: "El plan de comidas de la semana con un botón que crea la lista de la compra."
      },
      home: {
        title: "Empieza por lo que te toca.",
        alt: "La pantalla de inicio del hogar: lo que te toca, el tablón y la actividad reciente."
      },
      calendar: {
        title: "Ve la semana en común.",
        alt: "Una semana en el calendario del hogar con comidas, tareas y un gasto."
      }
    },
    features: [
      {
        title: "Lista de la compra compartida",
        body: "En directo para todos, por pasillos."
      },
      {
        title: "Gastos compartidos",
        body: "A partes iguales, por porcentaje o por producto."
      },
      {
        title: "Reparto de tareas",
        body: "Turnos justos, con recordatorios."
      },
      {
        title: "Planificador de comidas",
        body: "La cena va directa a la lista."
      },
      {
        title: "Calendario del hogar",
        body: "Comidas, tareas y gastos en una semana."
      },
      {
        title: "Tablón",
        body: "Notas y fotos para todos."
      }
    ],
    trustTitle: "Funciona con tus reglas.",
    trust: {
      scan: {
        title: "Los escaneos se quedan en tu dispositivo",
        link: "Qué pasa con tus datos"
      },
      offline: {
        title: "Funciona sin conexión",
        body: "Tus cambios salen en cuanto vuelves a tener red."
      },
      source: {
        title: "Código abierto",
        link: "Ver el código"
      },
      ads: {
        title: "Sin anuncios ni venta de datos",
        link: "Cómo se paga el alojamiento"
      }
    },
    price: {
      title: "¿Cuántas personas viven en casa?",
      body: "Todas las funciones están incluidas. Solo el tamaño del hogar cambia el precio.",
      free: "Gratis",
      premium: "Premium",
      you: "Tú",
      onePerson: "1 persona",
      people: "{n} personas",
      one: "solo para ti",
      two: "para los dos",
      all: "para los {n}",
      each: "{amount} cada uno",
      monthly: "Mensual",
      yearly: "Anual, −37 %",
      pace: "Forma de pago",
      month: "al mes",
      year: "al año",
      note: "Gratis hasta 4 personas. A partir de 5, un Premium cubre a todos: 3,99 € al mes o 29,99 € al año. Los impuestos se muestran antes de pagar; los precios de las tiendas pueden variar según la región.",
      monthlyAmount: "3,99 €",
      yearlyAmount: "29,99 €"
    },
    finalTitle: "Reúne a tu hogar."
  },
  fr: {
    metaTitle: "Liste de courses partagée, tâches et dépenses | mitlist",
    socialAlt: "mitlist : une liste de courses partagée sur un téléphone",
    metaDescription: "Colocation, couple ou famille : liste de courses partagée, tâches ménagères en rotation, dépenses partagées et planning repas. Gratuit jusqu’à quatre personnes.",
    beta: "Désormais en bêta publique",
    headline: "Un espace commun pour tout ce que tu organises avec ton foyer.",
    intro: "Courses, ménage, dépenses et repas dans une seule app pour toute la maison.",
    openApp: "Ouvrir mitlist",
    availability: "Gratuit pour les foyers de quatre personnes maximum.",
    replay: "Revoir",
    smartTitle: "Il s’occupe des détails tout seul.",
    moments: [
      {
        title: "Commence à taper. Il comprend.",
        beforeAlt: "Une liste de courses avec « lait d’avoine » saisi dans la ligne d’ajout et la suggestion correspondante en dessous.",
        afterAlt: "Le lait d’avoine ajouté à la liste de courses."
      },
      {
        title: "Photographie le ticket. La dépense se remplit seule.",
        body: "Magasin, total, date et articles, lus sur ton appareil.",
        beforeAlt: "L’onglet Argent avec les dernières dépenses et ce que chacun doit ou a avancé.",
        afterAlt: "Une nouvelle dépense remplie à partir d’un ticket photographié : magasin, montant, catégorie, parts égales, date et articles."
      },
      {
        title: "Coche une tâche. Le tour passe.",
        body: "Plus de planning sur le frigo.",
        beforeAlt: "Des tâches avec la personne dont c’est le tour.",
        afterAlt: "La tâche cochée et le tour suivant donné à la personne suivante."
      }
    ],
    overviewTitle: "Le quotidien, enfin relié.",
    flows: {
      meals: {
        title: "Planifie le dîner. Crée la liste.",
        alt: "Le planning des repas de la semaine avec un bouton qui crée la liste de courses."
      },
      home: {
        title: "Il s’ouvre sur ce qui t’attend.",
        alt: "L’écran d’accueil du foyer : ce qui t’attend, le tableau et l’activité récente."
      },
      calendar: {
        title: "Vois la semaine ensemble.",
        alt: "Une semaine dans le calendrier du foyer avec des repas, des tâches et une dépense."
      }
    },
    features: [
      {
        title: "Liste de courses partagée",
        body: "En direct pour tous, triée par rayon."
      },
      {
        title: "Dépenses partagées",
        body: "À parts égales, en pourcentage ou article par article."
      },
      {
        title: "Tâches ménagères en rotation",
        body: "Des tours équitables, avec rappels."
      },
      {
        title: "Planning repas",
        body: "Le dîner passe directement sur la liste."
      },
      {
        title: "Calendrier du foyer",
        body: "Repas, tâches et dépenses sur une semaine."
      },
      {
        title: "Tableau",
        body: "Notes et photos pour tous."
      }
    ],
    trustTitle: "Selon tes règles.",
    trust: {
      scan: {
        title: "Les scans restent sur ton appareil",
        link: "Ce que deviennent tes données"
      },
      offline: {
        title: "Fonctionne hors ligne",
        body: "Tes changements partent dès que le réseau revient."
      },
      source: {
        title: "Open source",
        link: "Voir le code"
      },
      ads: {
        title: "Sans publicité ni vente de données",
        link: "Comment l’hébergement est financé"
      }
    },
    price: {
      title: "Vous êtes combien à la maison ?",
      body: "Toutes les fonctions sont incluses. Seule la taille du foyer change le prix.",
      free: "Gratuit",
      premium: "Premium",
      you: "Toi",
      onePerson: "1 personne",
      people: "{n} personnes",
      one: "rien que pour toi",
      two: "pour vous deux",
      all: "pour vous {n}",
      each: "{amount} chacun",
      monthly: "Mensuel",
      yearly: "Annuel, −37 %",
      pace: "Paiement",
      month: "par mois",
      year: "par an",
      note: "Gratuit jusqu’à 4 personnes. À partir de 5, un seul Premium couvre tout le monde : 3,99 € par mois ou 29,99 € par an. Les taxes s’affichent avant le paiement ; les prix des stores peuvent varier selon la région.",
      monthlyAmount: "3,99 €",
      yearlyAmount: "29,99 €"
    },
    finalTitle: "Rassemble ton foyer."
  },
  nl: {
    metaTitle: "Gedeelde boodschappenlijst, taken en kosten | mitlist",
    socialAlt: "mitlist: een gedeelde boodschappenlijst op een telefoon",
    metaDescription: "Voor studentenhuis, stel en gezin: gedeelde boodschappenlijst, schoonmaakrooster, kosten delen, weekmenu en agenda. Gratis voor huishoudens tot vier personen.",
    beta: "Nu in openbare bèta",
    headline: "Eén gedeelde plek voor alles wat je met je huishouden regelt.",
    intro: "Boodschappen, klusjes, kosten en eten in één app voor iedereen thuis.",
    openApp: "Open mitlist",
    availability: "Gratis voor huishoudens tot vier personen.",
    replay: "Nog een keer",
    smartTitle: "Het regelt de details zelf.",
    moments: [
      {
        title: "Begin te typen. Het snapt wat je bedoelt.",
        beforeAlt: "Een boodschappenlijst met een product getypt in de invoerregel en de passende suggestie eronder.",
        afterAlt: "Het product toegevoegd aan de boodschappenlijst."
      },
      {
        title: "Fotografeer de bon. De uitgave vult zichzelf in.",
        body: "Winkel, totaal, datum en artikelen, gelezen op je eigen apparaat.",
        beforeAlt: "Het tabblad Geld met de laatste uitgaven en wat ieder verschuldigd is of heeft voorgeschoten.",
        afterAlt: "Een nieuwe uitgave ingevuld vanaf een gefotografeerde bon: winkel, bedrag, categorie, gelijk verdeeld, datum en producten."
      },
      {
        title: "Vink een klusje af. De beurt gaat door.",
        body: "Geen rooster op de koelkast.",
        beforeAlt: "Klusjes met wie er aan de beurt is.",
        afterAlt: "Het klusje afgevinkt en de volgende beurt bij de volgende persoon."
      }
    ],
    overviewTitle: "De dagelijkse dingen, eindelijk verbonden.",
    flows: {
      meals: {
        title: "Plan het eten. Maak de lijst.",
        alt: "De maaltijdplanning van de week met een knop die de boodschappenlijst maakt."
      },
      home: {
        title: "Het begint bij wat op je wacht.",
        alt: "Het startscherm van het huishouden: wat op je wacht, het prikbord en recente activiteit."
      },
      calendar: {
        title: "Bekijk de week samen.",
        alt: "Een week in de huishoudagenda met maaltijden, klusjes en een uitgave."
      }
    },
    features: [
      {
        title: "Gedeelde boodschappenlijst",
        body: "Live voor iedereen, gesorteerd per schap."
      },
      {
        title: "Kosten delen",
        body: "Gelijk, naar verdeling of per artikel."
      },
      {
        title: "Schoonmaakrooster",
        body: "Eerlijke beurten, met herinnering."
      },
      {
        title: "Weekmenu",
        body: "Het avondeten gaat zo op de lijst."
      },
      {
        title: "Huishoudagenda",
        body: "Eten, klusjes en kosten in één week."
      },
      {
        title: "Prikbord",
        body: "Notities en foto’s voor iedereen."
      }
    ],
    trustTitle: "Op jouw voorwaarden.",
    trust: {
      scan: {
        title: "Scans blijven op je apparaat",
        link: "Wat er met je gegevens gebeurt"
      },
      offline: {
        title: "Werkt offline",
        body: "Je wijzigingen gaan mee zodra je weer bereik hebt."
      },
      source: {
        title: "Open source",
        link: "Bekijk de broncode"
      },
      ads: {
        title: "Geen advertenties of gegevensverkoop",
        link: "Hoe de hosting betaald wordt"
      }
    },
    price: {
      title: "Met hoeveel wonen jullie samen?",
      body: "Alle functies zitten erbij. Alleen de grootte van je huishouden bepaalt de prijs.",
      free: "Gratis",
      premium: "Premium",
      you: "Jij",
      onePerson: "1 persoon",
      people: "{n} personen",
      one: "alleen voor jou",
      two: "voor jullie tweeën",
      all: "voor {n} personen samen",
      each: "{amount} per persoon",
      monthly: "Maandelijks",
      yearly: "Jaarlijks, −37%",
      pace: "Betaalwijze",
      month: "per maand",
      year: "per jaar",
      note: "Gratis tot en met 4 personen. Vanaf 5 dekt één Premium iedereen: € 3,99 per maand of € 29,99 per jaar. Belasting zie je vóór je betaalt; prijzen in de appstores kunnen per regio verschillen.",
      monthlyAmount: "€ 3,99",
      yearlyAmount: "€ 29,99"
    },
    finalTitle: "Breng je huishouden samen."
  }
};
