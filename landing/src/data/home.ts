import type { SiteLanguage } from "./site";

export interface HomeCopy {
  metaTitle: string;
  metaDescription: string;
  socialAlt: string;
  hostingLink: string;
  transparencyLink: string;
  privacyLink: string;
  beta: string;
  headline: string;
  intro: string;
  openApp: string;
  iphoneBeta: string;
  availability: string;
  /** Under it, linked to the self-host section. */
  selfHostFree: string;
  overviewTitle: string;
  overviewIntro: string;
  features: Array<{ title: string; body: string }>;
  workflows: Array<{ step: string; title: string; body: string }>;
  scannerNote: string;
  syncTitle: string;
  syncBody: string;
  pricingTitle: string;
  pricingBody: string;
  free: string;
  freeDetail: string;
  premium: string;
  monthly: string;
  month: string;
  yearly: string;
  year: string;
  equivalent: string;
  saving: string;
  sameFeatures: string;
  premiumDetail: string;
  pricingFootnote: string;
  trustTitle: string;
  trust: Array<{ title: string; body: string; link?: string }>;
  roadmapCta: string;
  faqTitle: string;
  faq: Array<{ question: string; answer: string }>;
  finalTitle: string;
  finalBody: string;
  smartTitle: string;
  smartIntro: string;
  replay: string;
  moments: Array<{ title: string; body: string; beforeAlt: string; afterAlt: string }>;
  homeTitle: string;
  homeBody: string;
  alts: { meals: string; calendar: string; home: string };
  proofScanTitle: string;
}

export const homeCopy: Record<SiteLanguage, HomeCopy> = {
  en: {
    metaTitle: "Shared shopping list, chores and bills app | mitlist",
    socialAlt: "mitlist: a shared shopping list on a phone",
    hostingLink: "Official hosting or your own server",
    transparencyLink: "How hosting is paid for",
    privacyLink: "What happens to your data",
    metaDescription:
      "One app for flatmates, couples and families: shared shopping lists, chore rotation, split bills, meal plans and a calendar. Free for up to four people.",
    beta: "Now in public beta",
    headline: "One shared place for the life you manage together.",
    intro:
      "Plan meals, share lists, split expenses, rotate chores, and keep everyone’s week together—without chasing each other through the group chat.",
    openApp: "Open mitlist",
    iphoneBeta: "iPhone? Join the beta",
    availability:
      "Free for households of up to four, on your phone and on the web. The iPhone app is in beta.",
    selfHostFree: "Host it yourself and everything is free, forever.",
    overviewTitle: "The everyday things, finally connected.",
    overviewIntro:
      "Not another productivity suite. For flatmates, couples and families, mitlist is one warm, practical place for what actually needs doing.",
    features: [
      {
        title: "Shared shopping lists",
        body: "Shop together in real time, claim items, remember prices, and sort the trip around the store.",
      },
      {
        title: "Split bills",
        body: "Split expenses equally, by shares, percentages, or exact amounts—then settle without a spreadsheet.",
      },
      {
        title: "Chore rotation",
        body: "Set recurring work once, rotate it fairly, add supplies, and remind the right person.",
      },
      {
        title: "Meal planner",
        body: "Save recipes, plan the week, adjust servings, and turn ingredients into a shopping list.",
      },
      {
        title: "Household calendar",
        body: "See meals, chores, expenses, and pinwall reminders together in one household calendar.",
      },
      {
        title: "Pinwall",
        body: "Keep notes, plans, reminders, photos, and linked household items where everyone can find them.",
      },
    ],
    workflows: [
      {
        step: "01",
        title: "Plan dinner. Build the list.",
        body: "Put recipes on the meal plan and send their ingredients straight to shopping.",
      },
      {
        step: "02",
        title: "Finish the shop. Split the cost.",
        body: "Turn priced shopping items into a shared expense while the total is still fresh.",
      },
      {
        step: "03",
        title: "See the week as a household.",
        body: "Meals, chores, expenses, and reminders meet in the same calendar.",
      },
    ],
    scannerNote:
      "Receipts, lists and recipes are read on your phone or in your browser, not on a server.",
    syncTitle: "Together, even when the signal is patchy.",
    syncBody:
      "Connected households update in real time. When the connection drops, lists, money, chores and meals still open, and your changes go out when you are back.",
    pricingTitle: "Every feature is included.",
    pricingBody:
      "Premium pays for a larger household—not a better version of the app.",
    free: "Free",
    freeDetail: "Every feature for households of up to 4 people.",
    premium: "Premium",
    monthly: "€3.99",
    month: "per month",
    yearly: "€29.99",
    year: "per year",
    equivalent: "about €2.50/month",
    saving: "Save 37% yearly",
    sameFeatures: "The same complete app. Premium only covers a larger household.",
    premiumDetail:
      "One Premium subscription covers a household of 5 or more people.",
    pricingFootnote:
      "Taxes and the final amount are shown before payment. Store prices may vary by region. Self-hosted households are not subject to the hosted member limit.",
    trustTitle: "It runs on your terms.",
    trust: [
      {
        title: "Open source",
        body: "The complete product is AGPL-3.0 licensed. Read it, improve it, or verify what it does.",
        link: "View the source",
      },
      {
        title: "Self-hostable",
        body: "Run the complete app on your own infrastructure. There is no cut-down community edition.",
        link: "Read the docs",
      },
      {
        title: "No ads. No data sale.",
        body: "Official hosting is funded by larger households, not advertising or selling household activity.",
      },
    ],
    roadmapCta: "Feedback & roadmap",
    faqTitle: "Good questions.",
    faq: [
      {
        question: "Is mitlist really free?",
        answer:
          "Yes. Households of up to four people get every feature. Larger households need one Premium subscription; there are no paid feature gates.",
      },
      {
        question: "Where can I use it?",
        answer:
          "The web app is open to everyone. Android is on Google Play. iOS is available through TestFlight while the iOS app remains in beta.",
      },
      {
        question: "Does the scanner upload my list?",
        answer:
          "No. The text is read on your phone or in your browser, and the photo of a list is not uploaded.",
      },
      {
        question: "Can I self-host it?",
        answer:
          "Yes, all of it, with one command on a computer that stays on. The hosting page has the quick start.",
      },
      {
        question: "Does it work offline?",
        answer:
          "Mostly, yes. Lists, money, chores and meals open without a connection, in the app and in a browser you have used before, and your changes go out later. Some things, like a new invite, need a connection.",
      },
    ],
    finalTitle: "Bring the household together.",
    finalBody: "Less chasing. Less ‘who was meant to do that?’ More life handled together.",
    smartTitle: "It works things out by itself.",
    smartIntro: "The small jobs nobody wants are done before anyone has to ask.",
    replay: "Play again",
    moments: [
      {
        "title": "Start typing. It knows what you mean.",
        "body": "Type “oat milk” and mitlist suggests it at once, recognised on your device. One tap puts it on the shared list.",
        "beforeAlt": "A shopping list with “oat milk” typed in the add line and the matching suggestion below it.",
        "afterAlt": "Oat milk added to the shopping list."
      },
      {
        "title": "Snap the receipt. The expense fills itself in.",
        "body": "The store, total, date and items are read on your device, and the expense is ready to split equally or any way you like.",
        "beforeAlt": "The Money tab with recent expenses and what each person owes or lent.",
        "afterAlt": "A new expense filled in from a photographed receipt: store, amount, category, split equally, date and the items."
      },
      {
        "title": "Tick a chore. The turn moves on.",
        "body": "Rotating chores pass to whoever is next, so the work stays fair without a rota on the fridge.",
        "beforeAlt": "Chores showing whose turn each one is.",
        "afterAlt": "The chore ticked off and its next turn given to the next person."
      }
    ],
    homeTitle: "It opens on what needs you.",
    homeBody: "Your turn on a chore, tonight’s dinner, the notes on the pinwall and what everyone has done lately, on one screen.",
    alts: {
      "meals": "The week’s meal plan with a button that builds the shopping list.",
      "calendar": "A week in the household calendar with meals, chores and an expense.",
      "home": "The household’s Home screen: what needs you, the pinwall and recent activity."
    },
    proofScanTitle: "Scanning stays on your device",
  },
  de: {
    metaTitle: "Gemeinsame Einkaufsliste, Putzplan & Kosten teilen | mitlist",
    socialAlt: "mitlist: eine gemeinsame Einkaufsliste auf einem Handy",
    hostingLink: "Offizielles Hosting oder eigener Server",
    transparencyLink: "Wie das Hosting bezahlt wird",
    privacyLink: "Was mit deinen Daten passiert",
    metaDescription:
      "Eine App für WG, Paare und Familien: gemeinsame Einkaufsliste, Putzplan, Kosten teilen, Essensplaner und Kalender. Kostenlos für bis zu vier Personen.",
    beta: "Jetzt in der öffentlichen Beta",
    headline:
      "Ein gemeinsamer Ort für alles, was du mit deinem Haushalt organisierst.",
    intro:
      "Plane Mahlzeiten, teile Listen und Ausgaben, verteile Aufgaben und behalte die Woche im Blick—ohne den anderen im Gruppenchat hinterherzulaufen.",
    openApp: "mitlist öffnen",
    iphoneBeta: "iPhone? Zur Beta",
    availability:
      "Kostenlos für Haushalte mit bis zu vier Personen, auf dem Handy und im Web. Die iPhone-App ist in der Beta.",
    selfHostFree: "Selbst gehostet ist alles kostenlos, für immer.",
    overviewTitle: "Die Alltagssachen—endlich miteinander verbunden.",
    overviewIntro:
      "Keine weitere Produktivitätssuite. Für WG, Paare und Familien ist mitlist der warme, praktische Ort für alles, was bei dir zu Hause wirklich ansteht.",
    features: [
      {
        title: "Gemeinsame Einkaufsliste",
        body: "Kauf in Echtzeit gemeinsam ein, übernimm Einträge, merk dir Preise und sortiere den Einkauf passend zum Laden.",
      },
      {
        title: "Kosten teilen",
        body: "Teile Ausgaben gleich, nach Anteilen, Prozenten oder genauen Beträgen—und gleiche sie ohne Tabelle aus.",
      },
      {
        title: "Putzplan im Wechsel",
        body: "Lege Wiederholungen einmal fest, wechsle fair durch, ergänze Material und erinnere die richtige Person.",
      },
      {
        title: "Essensplaner",
        body: "Speichere Rezepte, plane die Woche, passe Portionen an und mach aus Zutaten eine Einkaufsliste.",
      },
      {
        title: "Haushaltskalender",
        body: "Sieh Mahlzeiten, Aufgaben, Ausgaben und Pinnwand-Erinnerungen in einem Haushaltskalender.",
      },
      {
        title: "Pinnwand",
        body: "Sammle Notizen, Pläne, Erinnerungen, Fotos und verknüpfte Einträge an einem gemeinsamen Ort.",
      },
    ],
    workflows: [
      {
        step: "01",
        title: "Essen planen. Liste bauen.",
        body: "Plane Rezepte ein und schick ihre Zutaten direkt auf die Einkaufsliste.",
      },
      {
        step: "02",
        title: "Einkauf fertig. Kosten teilen.",
        body: "Mach aus Einkäufen mit Preis direkt eine gemeinsame Ausgabe.",
      },
      {
        step: "03",
        title: "Die Woche gemeinsam sehen.",
        body: "Mahlzeiten, Aufgaben, Ausgaben und Erinnerungen treffen sich im selben Kalender.",
      },
    ],
    scannerNote:
      "Belege, Listen und Rezepte werden auf deinem Handy oder in deinem Browser gelesen, nicht auf einem Server.",
    syncTitle: "Gemeinsam—auch bei wackeligem Empfang.",
    syncBody:
      "Verbundene Haushalte aktualisieren sich in Echtzeit. Bricht die Verbindung ab, öffnen sich Listen, Geld, Aufgaben und Mahlzeiten trotzdem, und deine Änderungen gehen raus, sobald du wieder online bist.",
    pricingTitle: "Alle Funktionen sind inklusive.",
    pricingBody: "Premium bezahlt einen größeren Haushalt—keine bessere App.",
    free: "Kostenlos",
    freeDetail: "Alle Funktionen für Haushalte mit bis zu 4 Personen.",
    premium: "Premium",
    monthly: "3,99 €",
    month: "pro Monat",
    yearly: "29,99 €",
    year: "pro Jahr",
    equivalent: "etwa 2,50 €/Monat",
    saving: "Jährlich 37 % sparen",
    sameFeatures: "Dieselbe vollständige App. Premium gilt nur für einen größeren Haushalt.",
    premiumDetail: "Ein Premium-Abo gilt für einen Haushalt ab 5 Personen.",
    pricingFootnote:
      "Steuern und Endbetrag werden vor dem Kauf angezeigt. Store-Preise können regional abweichen. Selbst gehostete Haushalte haben kein mitlist-Mitgliederlimit.",
    trustTitle: "Es läuft nach deinen Regeln.",
    trust: [
      {
        title: "Open Source",
        body: "Das vollständige Produkt steht unter AGPL-3.0. Prüf es, verbessere es oder bau darauf auf.",
        link: "Quellcode ansehen",
      },
      {
        title: "Selbst hostbar",
        body: "Betreib die vollständige App auf deiner eigenen Infrastruktur—ohne abgespeckte Community-Edition.",
        link: "Dokumentation lesen",
      },
      {
        title: "Keine Werbung. Kein Datenverkauf.",
        body: "Größere Haushalte finanzieren das Hosting, nicht Werbung oder der Verkauf deiner Aktivitäten.",
      },
    ],
    roadmapCta: "Feedback & Roadmap",
    faqTitle: "Gute Fragen.",
    faq: [
      {
        question: "Ist mitlist wirklich kostenlos?",
        answer:
          "Ja. Bis zu vier Personen erhalten alle Funktionen. Größere Haushalte brauchen ein Premium-Abo; es gibt keine bezahlten Funktionssperren.",
      },
      {
        question: "Wo kann ich mitlist nutzen?",
        answer:
          "Die Web-App ist für alle offen. Android gibt es bei Google Play. iOS läuft über TestFlight, solange die iOS-App in der Beta ist.",
      },
      {
        question: "Wird meine gescannte Liste hochgeladen?",
        answer:
          "Nein. Der Text wird auf deinem Handy oder in deinem Browser gelesen, und das Foto einer Liste wird nicht hochgeladen.",
      },
      {
        question: "Kann ich mitlist selbst hosten?",
        answer:
          "Ja, komplett, mit einem Befehl auf einem Rechner, der anbleibt. Den Schnellstart findest du auf der Hosting-Seite.",
      },
      {
        question: "Funktioniert mitlist offline?",
        answer:
          "Größtenteils ja. Listen, Geld, Aufgaben und Mahlzeiten öffnen sich ohne Verbindung, in der App und in einem Browser, den du schon benutzt hast, und deine Änderungen gehen später raus. Manches, etwa eine neue Einladung, braucht eine Verbindung.",
      },
    ],
    finalTitle: "Bring deinen Haushalt zusammen.",
    finalBody: "Weniger Hinterherlaufen. Weniger ‚Wer war dafür zuständig?‘ Mehr gemeinsam erledigt.",
    smartTitle: "Es denkt von selbst mit.",
    smartIntro: "Die kleinen Aufgaben, die niemand mag, sind erledigt, bevor jemand fragen muss.",
    replay: "Noch einmal",
    moments: [
      {
        "title": "Losschreiben. Es weiß, was gemeint ist.",
        "body": "Gib „Hafermilch“ ein, und mitlist schlägt sie sofort vor, erkannt auf deinem Gerät. Ein Tipp, und sie steht auf der gemeinsamen Liste.",
        "beforeAlt": "Eine Einkaufsliste mit „Hafermilch“ in der Eingabezeile und dem passenden Vorschlag darunter.",
        "afterAlt": "Hafermilch steht jetzt auf der Einkaufsliste."
      },
      {
        "title": "Beleg fotografieren. Die Ausgabe füllt sich selbst aus.",
        "body": "Laden, Summe, Datum und Positionen werden auf deinem Gerät gelesen, und die Ausgabe ist bereit, gleichmäßig oder beliebig aufgeteilt zu werden.",
        "beforeAlt": "Der Bereich Geld mit den letzten Ausgaben und dem, was jede Person schuldet oder ausgelegt hat.",
        "afterAlt": "Eine neue Ausgabe, aus einem fotografierten Beleg ausgefüllt: Laden, Betrag, Kategorie, gleichmäßig aufgeteilt, Datum und Positionen."
      },
      {
        "title": "Aufgabe abhaken. Die Reihe geht weiter.",
        "body": "Wechselnde Aufgaben gehen an die nächste Person. So bleibt es fair, ohne Putzplan am Kühlschrank.",
        "beforeAlt": "Aufgaben mit der Angabe, wer jeweils dran ist.",
        "afterAlt": "Die Aufgabe ist abgehakt, und die nächste Person ist dran."
      }
    ],
    homeTitle: "Zuerst kommt, was ansteht.",
    homeBody: "Deine Aufgabe, das Abendessen von heute, die Notizen an der Pinnwand und was alle zuletzt erledigt haben, auf einem Bildschirm.",
    alts: {
      "meals": "Der Essensplan der Woche mit einer Schaltfläche, die die Einkaufsliste erstellt.",
      "calendar": "Eine Woche im Haushaltskalender mit Mahlzeiten, Aufgaben und einer Ausgabe.",
      "home": "Die Startseite des Haushalts: was ansteht, die Pinnwand und die letzten Aktivitäten."
    },
    proofScanTitle: "Scans bleiben auf deinem Gerät",
  },
  es: {} as HomeCopy,
  fr: {} as HomeCopy,
  nl: {} as HomeCopy,
};

// The remaining translations deliberately inherit the full English structure
// until their reviewed launch copy below overrides every visitor-facing field.
const derived = (language: "es" | "fr" | "nl", values: Partial<HomeCopy>) => {
  homeCopy[language] = { ...homeCopy.en, ...values };
};

derived("es", {
  metaTitle: "Lista de la compra compartida, tareas y gastos | mitlist",
  socialAlt: "mitlist: una lista de la compra compartida en un teléfono",
  hostingLink: "Alojamiento oficial o tu propio servidor",
  transparencyLink: "Cómo se paga el alojamiento",
  privacyLink: "Qué pasa con tus datos",
  metaDescription:
    "Para pisos compartidos, parejas y familias: lista de la compra compartida, reparto de tareas, gastos compartidos y menú semanal. Gratis hasta cuatro personas.",
  beta: "Ya en beta pública",
  headline: "Un lugar compartido para todo lo que organizas con tu hogar.",
  intro:
    "Planifica comidas, comparte listas, reparte gastos y tareas y mantén la semana en orden, sin perseguir a nadie por el chat del grupo.",
  openApp: "Abrir mitlist",
  iphoneBeta: "¿iPhone? Únete a la beta",
  availability:
    "Gratis para hogares de hasta cuatro personas, en el móvil y en la web. La app de iPhone está en beta.",
  selfHostFree: "Si lo alojas tú, todo es gratis, para siempre.",
  overviewTitle: "Las cosas del día a día, por fin conectadas.",
  overviewIntro:
    "No es otra suite de productividad. Para pisos compartidos, parejas y familias, mitlist es un lugar cálido y práctico para lo que realmente hay que hacer.",
  features: [
    {
      title: "Lista de la compra compartida",
      body: "Compra con los demás en tiempo real, quédate con artículos, recuerda precios y ordena el recorrido por la tienda.",
    },
    {
      title: "Gastos compartidos",
      body: "Reparte gastos a partes iguales, por partes, porcentajes o importes exactos, y salda cuentas sin hojas de cálculo.",
    },
    {
      title: "Reparto de tareas",
      body: "Configura las repeticiones una vez, reparte los turnos de forma justa, añade productos y avisa a quien le toca.",
    },
    {
      title: "Planificador de comidas",
      body: "Guarda recetas, planifica la semana, ajusta raciones y convierte los ingredientes en una lista.",
    },
    {
      title: "Calendario del hogar",
      body: "Reúne comidas, tareas, gastos y recordatorios del tablón en un calendario del hogar.",
    },
    {
      title: "Tablón",
      body: "Guarda notas, planes, recordatorios, fotos y elementos relacionados donde todos los encuentren.",
    },
  ],
  workflows: [
    {
      step: "01",
      title: "Planifica la cena. Crea la lista.",
      body: "Añade recetas al plan y envía sus ingredientes directamente a la lista de la compra.",
    },
    {
      step: "02",
      title: "Compra hecha. Coste repartido.",
      body: "Convierte los artículos con precio en un gasto compartido al terminar.",
    },
    {
      step: "03",
      title: "Ve la semana en común.",
      body: "Comidas, tareas, gastos y recordatorios se encuentran en el mismo calendario.",
    },
  ],
  scannerNote:
    "Los tiques, las listas y las recetas se leen en tu teléfono o en tu navegador, no en un servidor.",
  syncTitle: "Juntos, incluso con poca cobertura.",
  syncBody:
    "Los hogares conectados se actualizan en tiempo real. Si se corta la conexión, las listas, el dinero, las tareas y las comidas se siguen abriendo, y tus cambios se envían cuando vuelves.",
  pricingTitle: "Todas las funciones están incluidas.",
  pricingBody:
    "Premium paga por un hogar más grande, no por una versión mejor de la app.",
  free: "Gratis",
  freeDetail: "Todas las funciones para hogares de hasta 4 personas.",
  premium: "Premium",
  monthly: "3,99 €",
  month: "al mes",
  yearly: "29,99 €",
  year: "al año",
  equivalent: "unos 2,50 €/mes",
  saving: "Ahorra un 37 % al año",
  sameFeatures: "La misma aplicación completa. Premium solo cubre un hogar mayor.",
  premiumDetail: "Una suscripción Premium cubre un hogar de 5 personas o más.",
  pricingFootnote:
    "Los impuestos y el importe final se muestran antes del pago. Los precios de las tiendas pueden variar según la región. El límite no se aplica al autoalojamiento.",
  trustTitle: "Funciona con tus reglas.",
  trust: [
    {
      title: "Código abierto",
      body: "El producto completo usa la licencia AGPL-3.0. Puedes leerlo, mejorarlo y comprobar qué hace.",
      link: "Ver el código",
    },
    {
      title: "Autoalojable",
      body: "Ejecuta la app completa en tu propia infraestructura. No existe una edición comunitaria recortada.",
      link: "Leer la documentación",
    },
    {
      title: "Sin anuncios ni venta de datos",
      body: "Los hogares grandes financian el servicio, no la publicidad ni la venta de tu actividad.",
    },
  ],
  roadmapCta: "Opiniones y hoja de ruta",
  faqTitle: "Buenas preguntas.",
  faq: [
    {
      question: "¿mitlist es realmente gratis?",
      answer:
        "Sí. Los hogares de hasta cuatro personas reciben todas las funciones. Los hogares mayores necesitan una suscripción Premium.",
    },
    {
      question: "¿Dónde puedo usarlo?",
      answer:
        "La app web está abierta. Android está en Google Play. iOS se prueba mediante TestFlight mientras la app de iOS sigue en beta.",
    },
    {
      question: "¿Se sube mi lista escaneada?",
      answer:
        "No. El texto se lee en tu teléfono o en tu navegador, y la foto de una lista no se sube.",
    },
    {
      question: "¿Puedo alojarlo yo?",
      answer:
        "Sí, entera, con un solo comando en un ordenador que se quede encendido. El inicio rápido está en la página de alojamiento.",
    },
    {
      question: "¿Funciona sin conexión?",
      answer:
        "En gran parte, sí. Las listas, el dinero, las tareas y las comidas se abren sin conexión, en la app y en un navegador que ya hayas usado, y tus cambios se envían después. Algunas cosas, como una invitación nueva, necesitan conexión.",
    },
  ],
  finalTitle: "Reúne a tu hogar.",
  finalBody: "Menos perseguirse. Menos «¿a quién le tocaba?». Más vida resuelta juntos.",
  smartTitle: "Resuelve los detalles por sí solo.",
  smartIntro: "Las pequeñas tareas que nadie quiere quedan hechas antes de que nadie tenga que pedirlas.",
  replay: "Ver otra vez",
  moments: [
    {
      "title": "Empieza a escribir. Sabe lo que quieres decir.",
      "body": "Escribe «leche de avena» y mitlist la sugiere al momento, reconocida en tu dispositivo. Un toque y está en la lista compartida.",
      "beforeAlt": "Una lista de la compra con «leche de avena» escrita en la línea para añadir y la sugerencia que corresponde debajo.",
      "afterAlt": "La leche de avena añadida a la lista de la compra."
    },
    {
      "title": "Haz una foto del tique. El gasto se rellena solo.",
      "body": "La tienda, el total, la fecha y los artículos se leen en tu dispositivo, y el gasto queda listo para repartirlo a partes iguales o como quieras.",
      "beforeAlt": "La pestaña Dinero con los últimos gastos y lo que debe o ha prestado cada persona.",
      "afterAlt": "Un gasto nuevo rellenado a partir de un tique fotografiado: tienda, importe, categoría, a partes iguales, fecha y artículos."
    },
    {
      "title": "Marca una tarea. El turno pasa.",
      "body": "Las tareas rotativas pasan a quien le toca, así el reparto sigue siendo justo sin un cuadrante en la nevera.",
      "beforeAlt": "Tareas con a quién le toca cada una.",
      "afterAlt": "La tarea marcada y el siguiente turno asignado a la siguiente persona."
    }
  ],
  homeTitle: "Empieza por lo que te toca.",
  homeBody: "Tu turno en una tarea, la cena de hoy, las notas del tablón y lo último que ha hecho cada uno, en una sola pantalla.",
  alts: {
    "meals": "El plan de comidas de la semana con un botón que crea la lista de la compra.",
    "calendar": "Una semana en el calendario del hogar con comidas, tareas y un gasto.",
    "home": "La pantalla de inicio del hogar: lo que te toca, el tablón y la actividad reciente."
  },
  proofScanTitle: "Los escaneos se quedan en tu dispositivo",
});
derived("fr", {
  metaTitle: "Liste de courses partagée, tâches et dépenses | mitlist",
  socialAlt: "mitlist : une liste de courses partagée sur un téléphone",
  hostingLink: "Hébergement officiel ou ton propre serveur",
  transparencyLink: "Comment l’hébergement est financé",
  privacyLink: "Ce que deviennent tes données",
  metaDescription:
    "Colocation, couple ou famille : liste de courses partagée, tâches ménagères en rotation, dépenses partagées et planning repas. Gratuit jusqu’à quatre personnes.",
  beta: "Désormais en bêta publique",
  headline: "Un espace commun pour tout ce que tu organises avec ton foyer.",
  intro:
    "Planifie les repas, partage les listes et les dépenses, fais tourner les tâches et garde la semaine en ordre—sans courir après les autres dans la conversation de groupe.",
  openApp: "Ouvrir mitlist",
  iphoneBeta: "iPhone ? Rejoindre la bêta",
  availability:
    "Gratuit pour les foyers de quatre personnes maximum, sur téléphone et sur le Web. L’app iPhone est en bêta.",
  selfHostFree: "Auto-hébergé, tout est gratuit, pour toujours.",
  overviewTitle: "Le quotidien, enfin relié.",
  overviewIntro:
    "Pas une énième suite de productivité. En colocation, en couple ou en famille, mitlist offre un espace chaleureux et pratique pour ce qu’il faut vraiment faire.",
  features: [
    {
      title: "Liste de courses partagée",
      body: "Fais les courses ensemble en temps réel, attribue les articles, retiens les prix et organise le trajet en magasin.",
    },
    {
      title: "Dépenses partagées",
      body: "Partage à parts égales, en pourcentages, en parts ou en montants exacts, puis règle les comptes sans tableur.",
    },
    {
      title: "Tâches ménagères en rotation",
      body: "Règle les récurrences une fois, fais tourner équitablement, ajoute le matériel et préviens la bonne personne.",
    },
    {
      title: "Planning repas",
      body: "Enregistre les recettes, planifie la semaine, ajuste les portions et transforme les ingrédients en liste.",
    },
    {
      title: "Calendrier du foyer",
      body: "Réunis repas, tâches, dépenses et rappels du tableau dans un calendrier commun.",
    },
    {
      title: "Tableau",
      body: "Garde notes, projets, rappels, photos et éléments liés à portée de tout le monde.",
    },
  ],
  workflows: [
    {
      step: "01",
      title: "Planifie le dîner. Crée la liste.",
      body: "Place les recettes au menu et envoie leurs ingrédients directement sur la liste de courses.",
    },
    {
      step: "02",
      title: "Courses terminées. Coût partagé.",
      body: "Transforme les articles avec un prix en dépense commune dès la fin des courses.",
    },
    {
      step: "03",
      title: "Vois la semaine ensemble.",
      body: "Repas, tâches, dépenses et rappels se retrouvent dans le même calendrier.",
    },
  ],
  scannerNote:
    "Les tickets, les listes et les recettes sont lus sur ton téléphone ou dans ton navigateur, pas sur un serveur.",
  syncTitle: "Ensemble, même quand le réseau vacille.",
  syncBody:
    "Les foyers connectés se mettent à jour en temps réel. Si la connexion tombe, les listes, l’argent, les tâches et les repas s’ouvrent quand même, et tes modifications partent à ton retour.",
  pricingTitle: "Toutes les fonctions sont incluses.",
  pricingBody:
    "Premium finance un foyer plus grand, pas une meilleure version de l’app.",
  free: "Gratuit",
  freeDetail: "Toutes les fonctions pour les foyers de 4 personnes maximum.",
  premium: "Premium",
  monthly: "3,99 €",
  month: "par mois",
  yearly: "29,99 €",
  year: "par an",
  equivalent: "environ 2,50 €/mois",
  saving: "Économise 37 % à l’année",
  sameFeatures: "La même application complète. Premium couvre seulement un foyer plus grand.",
  premiumDetail:
    "Un abonnement Premium couvre un foyer de 5 personnes ou plus.",
  pricingFootnote:
    "Les taxes et le montant final sont affichés avant paiement. Les prix des stores peuvent varier selon la région. La limite ne concerne pas l’auto-hébergement.",
  trustTitle: "Selon tes règles.",
  trust: [
    {
      title: "Open source",
      body: "Le produit complet est sous licence AGPL-3.0. Lis-le, améliore-le ou vérifie son fonctionnement.",
      link: "Voir le code",
    },
    {
      title: "Auto-hébergeable",
      body: "Fais tourner l’application complète sur ta propre infrastructure, sans édition communautaire limitée.",
      link: "Lire la documentation",
    },
    {
      title: "Sans publicité ni vente de données",
      body: "Les grands foyers financent le service, pas la publicité ni la vente de ton activité.",
    },
  ],
  roadmapCta: "Retours et feuille de route",
  faqTitle: "Bonnes questions.",
  faq: [
    {
      question: "mitlist est-il vraiment gratuit ?",
      answer:
        "Oui. Jusqu’à quatre personnes profitent de toutes les fonctions. Les foyers plus grands ont besoin d’un abonnement Premium.",
    },
    {
      question: "Où puis-je l’utiliser ?",
      answer:
        "L’application Web est ouverte. Android est sur Google Play. iOS passe par TestFlight tant que l’application iOS reste en bêta.",
    },
    {
      question: "Ma liste scannée est-elle envoyée ?",
      answer:
        "Non. Le texte est lu sur ton téléphone ou dans ton navigateur, et la photo d’une liste n’est pas envoyée.",
    },
    {
      question: "Puis-je l’auto-héberger ?",
      answer:
        "Oui, en entier, avec une seule commande sur un ordinateur qui reste allumé. Le démarrage rapide est sur la page hébergement.",
    },
    {
      question: "Fonctionne-t-il hors connexion ?",
      answer:
        "En grande partie, oui. Les listes, l’argent, les tâches et les repas s’ouvrent sans connexion, dans l’application et dans un navigateur déjà utilisé, et tes modifications partent plus tard. Certaines choses, comme une nouvelle invitation, demandent une connexion.",
    },
  ],
  finalTitle: "Rassemble ton foyer.",
  finalBody: "Moins de relances. Moins de « c’était à qui ? ». Plus de choses réglées ensemble.",
  smartTitle: "Il s’occupe des détails tout seul.",
  smartIntro: "Les petites tâches que personne n’aime sont faites avant que quiconque ait à demander.",
  replay: "Revoir",
  moments: [
    {
      "title": "Commence à taper. Il comprend.",
      "body": "Tape « lait d’avoine » et mitlist le propose aussitôt, reconnu sur ton appareil. Un geste et il est sur la liste commune.",
      "beforeAlt": "Une liste de courses avec « lait d’avoine » saisi dans la ligne d’ajout et la suggestion correspondante en dessous.",
      "afterAlt": "Le lait d’avoine ajouté à la liste de courses."
    },
    {
      "title": "Photographie le ticket. La dépense se remplit seule.",
      "body": "Le magasin, le total, la date et les articles sont lus sur ton appareil, et la dépense est prête à être partagée à parts égales ou comme tu veux.",
      "beforeAlt": "L’onglet Argent avec les dernières dépenses et ce que chacun doit ou a avancé.",
      "afterAlt": "Une nouvelle dépense remplie à partir d’un ticket photographié : magasin, montant, catégorie, parts égales, date et articles."
    },
    {
      "title": "Coche une tâche. Le tour passe.",
      "body": "Les tâches tournantes passent à la personne suivante : le partage reste juste, sans planning sur le frigo.",
      "beforeAlt": "Des tâches avec la personne dont c’est le tour.",
      "afterAlt": "La tâche cochée et le tour suivant donné à la personne suivante."
    }
  ],
  homeTitle: "Il s’ouvre sur ce qui t’attend.",
  homeBody: "Ton tour pour une tâche, le dîner de ce soir, les notes du tableau et ce que chacun a fait récemment, sur un seul écran.",
  alts: {
    "meals": "Le planning des repas de la semaine avec un bouton qui crée la liste de courses.",
    "calendar": "Une semaine dans le calendrier du foyer avec des repas, des tâches et une dépense.",
    "home": "L’écran d’accueil du foyer : ce qui t’attend, le tableau et l’activité récente."
  },
  proofScanTitle: "Les scans restent sur ton appareil",
});
derived("nl", {
  metaTitle: "Gedeelde boodschappenlijst, taken en kosten | mitlist",
  socialAlt: "mitlist: een gedeelde boodschappenlijst op een telefoon",
  hostingLink: "Officiële hosting of je eigen server",
  transparencyLink: "Hoe de hosting betaald wordt",
  privacyLink: "Wat er met je gegevens gebeurt",
  metaDescription:
    "Voor studentenhuis, stel en gezin: gedeelde boodschappenlijst, schoonmaakrooster, kosten delen, weekmenu en agenda. Gratis voor huishoudens tot vier personen.",
  beta: "Nu in openbare bèta",
  headline: "Eén gedeelde plek voor alles wat je met je huishouden regelt.",
  intro:
    "Plan maaltijden, deel lijsten en uitgaven, verdeel klusjes en houd ieders week bij—zonder elkaar in de groepschat achterna te zitten.",
  openApp: "Open mitlist",
  iphoneBeta: "iPhone? Doe mee met de bèta",
  availability:
    "Gratis voor huishoudens tot vier personen, op je telefoon en op het web. De iPhone-app is in bèta.",
  selfHostFree: "Host je het zelf, dan is alles gratis, voor altijd.",
  overviewTitle: "De dagelijkse dingen, eindelijk verbonden.",
  overviewIntro:
    "Geen nieuw productiviteitspakket. Voor studentenhuis, stel of gezin is mitlist een warme, praktische plek voor wat echt moet gebeuren.",
  features: [
    {
      title: "Gedeelde boodschappenlijst",
      body: "Doe samen realtime boodschappen, neem items op je, onthoud prijzen en orden de route door de winkel.",
    },
    {
      title: "Kosten delen",
      body: "Verdeel uitgaven gelijk, in aandelen, percentages of exacte bedragen en verreken zonder spreadsheet.",
    },
    {
      title: "Schoonmaakrooster",
      body: "Stel herhaling in, rouleer eerlijk, voeg benodigdheden toe en herinner de juiste persoon.",
    },
    {
      title: "Weekmenu",
      body: "Bewaar recepten, plan de week, pas porties aan en zet ingrediënten op een boodschappenlijst.",
    },
    {
      title: "Huishoudagenda",
      body: "Bekijk maaltijden, klusjes, uitgaven en prikbordherinneringen in één huishoudagenda.",
    },
    {
      title: "Prikbord",
      body: "Bewaar notities, plannen, herinneringen, foto’s en gekoppelde items waar iedereen ze vindt.",
    },
  ],
  workflows: [
    {
      step: "01",
      title: "Plan het eten. Maak de lijst.",
      body: "Zet recepten in de maaltijdplanning en stuur de ingrediënten direct naar de boodschappenlijst.",
    },
    {
      step: "02",
      title: "Klaar met winkelen. Kosten gedeeld.",
      body: "Maak van boodschappen met een prijs meteen een gedeelde uitgave.",
    },
    {
      step: "03",
      title: "Bekijk de week samen.",
      body: "Maaltijden, klusjes, uitgaven en herinneringen komen samen in dezelfde agenda.",
    },
  ],
  scannerNote:
    "Bonnen, lijsten en recepten worden op je telefoon of in je browser gelezen, niet op een server.",
  syncTitle: "Samen, ook bij slecht bereik.",
  syncBody:
    "Verbonden huishoudens worden realtime bijgewerkt. Valt de verbinding weg, dan openen lijsten, geld, klusjes en maaltijden nog steeds, en je wijzigingen gaan weg zodra je terug bent.",
  pricingTitle: "Elke functie is inbegrepen.",
  pricingBody:
    "Premium betaalt voor een groter huishouden, niet voor een betere app.",
  free: "Gratis",
  freeDetail: "Alle functies voor huishoudens tot 4 personen.",
  premium: "Premium",
  monthly: "€ 3,99",
  month: "per maand",
  yearly: "€ 29,99",
  year: "per jaar",
  equivalent: "ongeveer € 2,50/maand",
  saving: "Bespaar jaarlijks 37%",
  sameFeatures: "Dezelfde complete app. Premium is alleen voor een groter huishouden.",
  premiumDetail:
    "Eén Premium-abonnement dekt een huishouden van 5 personen of meer.",
  pricingFootnote:
    "Belastingen en het definitieve bedrag verschijnen voor betaling. Winkelprijzen kunnen per regio verschillen. De limiet geldt niet voor zelfhosting.",
  trustTitle: "Op jouw voorwaarden.",
  trust: [
    {
      title: "Open source",
      body: "Het complete product heeft een AGPL-3.0-licentie. Lees, verbeter of controleer zelf wat het doet.",
      link: "Bekijk de broncode",
    },
    {
      title: "Zelf te hosten",
      body: "Draai de volledige app op je eigen infrastructuur. Er is geen uitgeklede community-editie.",
      link: "Lees de documentatie",
    },
    {
      title: "Geen advertenties of gegevensverkoop",
      body: "Grotere huishoudens financieren de dienst, niet advertenties of de verkoop van jouw activiteit.",
    },
  ],
  roadmapCta: "Feedback en roadmap",
  faqTitle: "Goede vragen.",
  faq: [
    {
      question: "Is mitlist echt gratis?",
      answer:
        "Ja. Huishoudens tot vier personen krijgen elke functie. Grotere huishoudens hebben één Premium-abonnement nodig.",
    },
    {
      question: "Waar kan ik het gebruiken?",
      answer:
        "De webapp staat voor iedereen open. Android staat in Google Play. iOS loopt via TestFlight zolang de iOS-app in bèta is.",
    },
    {
      question: "Wordt mijn scan geüpload?",
      answer:
        "Nee. De tekst wordt op je telefoon of in je browser gelezen, en de foto van een lijst wordt niet geüpload.",
    },
    {
      question: "Kan ik het zelf hosten?",
      answer:
        "Ja, helemaal, met één opdracht op een computer die aan blijft staan. Op de hostingpagina staat hoe je snel begint.",
    },
    {
      question: "Werkt het offline?",
      answer:
        "Grotendeels wel. Lijsten, geld, klusjes en maaltijden openen zonder verbinding, in de app en in een browser die je al eerder gebruikte, en je wijzigingen gaan later weg. Sommige dingen, zoals een nieuwe uitnodiging, hebben verbinding nodig.",
    },
  ],
  finalTitle: "Breng je huishouden samen.",
  finalBody: "Minder najagen. Minder ‘wie zou dat doen?’. Meer samen geregeld.",
  smartTitle: "Het regelt de details zelf.",
  smartIntro: "De kleine klusjes die niemand wil doen, zijn klaar voordat iemand erom hoeft te vragen.",
  replay: "Nog een keer",
  moments: [
    {
      "title": "Begin te typen. Het snapt wat je bedoelt.",
      "body": "Typ een product en mitlist stelt het meteen voor, herkend op je apparaat. Eén tik en het staat op de gedeelde lijst.",
      "beforeAlt": "Een boodschappenlijst met een product getypt in de invoerregel en de passende suggestie eronder.",
      "afterAlt": "Het product toegevoegd aan de boodschappenlijst."
    },
    {
      "title": "Fotografeer de bon. De uitgave vult zichzelf in.",
      "body": "Winkel, totaal, datum en producten worden op je apparaat gelezen, en de uitgave staat klaar om gelijk of anders te verdelen.",
      "beforeAlt": "Het tabblad Geld met de laatste uitgaven en wat ieder verschuldigd is of heeft voorgeschoten.",
      "afterAlt": "Een nieuwe uitgave ingevuld vanaf een gefotografeerde bon: winkel, bedrag, categorie, gelijk verdeeld, datum en producten."
    },
    {
      "title": "Vink een klusje af. De beurt gaat door.",
      "body": "Roulerende klusjes gaan naar wie de volgende is, zodat het eerlijk blijft zonder schema op de koelkast.",
      "beforeAlt": "Klusjes met wie er aan de beurt is.",
      "afterAlt": "Het klusje afgevinkt en de volgende beurt bij de volgende persoon."
    }
  ],
  homeTitle: "Het begint bij wat op je wacht.",
  homeBody: "Jouw beurt voor een klusje, het eten van vanavond, de notities op het prikbord en wat iedereen laatst deed, op één scherm.",
  alts: {
    "meals": "De maaltijdplanning van de week met een knop die de boodschappenlijst maakt.",
    "calendar": "Een week in de huishoudagenda met maaltijden, klusjes en een uitgave.",
    "home": "Het startscherm van het huishouden: wat op je wacht, het prikbord en recente activiteit."
  },
  proofScanTitle: "Scans blijven op je apparaat",
});
