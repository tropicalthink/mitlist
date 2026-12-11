import type { SiteLanguage } from "./site";

// The hosting page. Facts (limits, prices, variables) are the same in every
// language and follow docs/SELF_HOSTING.md; only the words change.
export interface HostingCopy {
  title: string;
  description: string;
  eyebrow: string;
  heading: string;
  intro: string;
  official: string;
  officialTitle: string;
  officialBody: string;
  officialList: string[];
  terms: string;
  privacy: string;
  transparency: string;
  /** Shown after the terms and privacy links when they open the English text. */
  inEnglish?: string;
  officialCta: string;
  own: string;
  ownTitle: string;
  ownBody: string;
  ownList: string[];
  ownCta: string;
}

export const hostingCopy: Record<SiteLanguage, HostingCopy> = {
  en: {
    title: "Hosted or self-hosted household app — mitlist",
    description: "Use mitlist on the official hosted service, free for up to four people, or self-host the complete open-source app with Docker Compose on your own server.",
    eyebrow: "Two good doors",
    heading: "Hosted for ease. Self-hosted for control.",
    intro: "The same household app either way. Official hosting removes server chores; self-hosting gives you the keys and lets you set your own limits.",
    official: "Official hosting",
    officialTitle: "Every feature, free for up to four people",
    officialBody: "Households of up to four members use official hosting for free. Each household gets 1 GB for photos, receipts, and other attachments. Lists, chores, recipes, money, and the rest of the product are not feature-gated.",
    officialList: [
      "10 MB maximum per uploaded file",
      "No ads and no sale of household data",
      "On-device text recognition in the iOS and Android apps, so scans do not spend a hosted AI allowance",
      "Households with 5 or more members need one Premium subscription: €3.99 monthly or €29.99 yearly, cancellable any time",
      "Limits may be adjusted if real usage makes the free service unsustainable; changes will be explained on the transparency page first",
    ],
    terms: "Terms of Service",
    privacy: "Privacy",
    transparency: "Transparency",
    officialCta: "Use official hosting",
    own: "Your own server",
    ownTitle: "The complete product, not a community edition",
    ownBody: "One server runs the web app, the API and PostgreSQL with Docker Compose. Attachments stay on the server's disk or go to any S3-compatible storage. No member limit, no billing, no storage quota unless you set one, and nothing phones home.",
    ownList: [
      "AGPL-3.0 source, every feature included",
      "Prebuilt images for amd64 and arm64 (a Raspberry Pi 4 or 5 works), or build from source",
      "Your database, storage, domain and backups, and you decide who can sign up: anyone, only people with an invite, or nobody new",
      "HTTPS through the bundled Caddy, your own reverse proxy, or a tunnel such as Tailscale",
      "The iOS and Android apps connect over HTTPS: tap “Choose your server” on the sign-in screen",
      "Phone notifications go through the project's push relay if you turn it on; it never sees what they say",
    ],
    ownCta: "Read the self-hosting guide",
  },
  de: {
    title: "Haushalts-App selbst hosten oder gehostet nutzen — mitlist",
    description: "Nutzt mitlist im offiziellen Hosting, kostenlos für bis zu vier Personen, oder betreibt die komplette Open-Source-App mit Docker Compose auf eurem Server.",
    eyebrow: "Zwei gute Wege",
    heading: "Bequem gehostet. Oder selbst gehostet, mit voller Kontrolle.",
    intro: "So oder so dieselbe Haushalts-App. Beim offiziellen Hosting kümmern wir uns um den Server; hostet ihr selbst, habt ihr die Schlüssel und legt eure eigenen Grenzen fest.",
    official: "Offizielles Hosting",
    officialTitle: "Alle Funktionen, kostenlos für bis zu vier Personen",
    officialBody: "Haushalte mit bis zu vier Mitgliedern nutzen das offizielle Hosting kostenlos. Jeder Haushalt bekommt 1 GB für Fotos, Belege und andere Anhänge. Listen, Aufgaben, Rezepte, Geld und alles andere liegen nicht hinter einer Bezahlschranke.",
    officialList: [
      "Höchstens 10 MB pro hochgeladener Datei",
      "Keine Werbung und kein Verkauf von Haushaltsdaten",
      "Texterkennung direkt auf dem Gerät in den iOS- und Android-Apps, Scans verbrauchen also kein gehostetes KI-Kontingent",
      "Haushalte mit 5 oder mehr Mitgliedern brauchen ein Premium-Abo: 3,99 € monatlich oder 29,99 € jährlich, jederzeit kündbar",
      "Die Grenzen können sich ändern, falls die tatsächliche Nutzung den kostenlosen Dienst untragbar macht; Änderungen erklären wir vorher auf der Transparenzseite",
    ],
    terms: "AGB",
    privacy: "Datenschutz",
    transparency: "Transparenz",
    officialCta: "Offizielles Hosting nutzen",
    own: "Euer eigener Server",
    ownTitle: "Das komplette Produkt, keine Community-Edition",
    ownBody: "Ein Server betreibt Web-App, API und PostgreSQL mit Docker Compose. Anhänge bleiben auf der Festplatte des Servers oder liegen in einem beliebigen S3-kompatiblen Speicher. Keine Mitgliedergrenze, keine Abrechnung, kein Speicherlimit, solange ihr keins setzt, und nichts telefoniert nach Hause.",
    ownList: [
      "Quellcode unter AGPL-3.0, mit allen Funktionen",
      "Fertige Images für amd64 und arm64 (ein Raspberry Pi 4 oder 5 reicht) oder selbst aus dem Quellcode bauen",
      "Eure Datenbank, euer Speicher, eure Domain, eure Backups, und ihr bestimmt, wer sich registrieren kann: alle, nur mit Einladung oder niemand Neues",
      "HTTPS über das mitgelieferte Caddy, euren eigenen Reverse Proxy oder einen Tunnel wie Tailscale",
      "Die iOS- und Android-Apps verbinden sich per HTTPS: beim Anmelden auf „Server wählen“ tippen",
      "Push-Benachrichtigungen aufs Handy laufen über das Push-Relay des Projekts, wenn ihr es einschaltet; es sieht nie, was darin steht",
    ],
    ownCta: "Zur Self-Hosting-Anleitung",
  },
  es: {
    title: "App del hogar: alojamiento oficial o self-hosted — mitlist",
    description: "Usad mitlist en el alojamiento oficial, gratis hasta cuatro personas, o instalad la app completa de código abierto en vuestro servidor con Docker Compose.",
    eyebrow: "Dos buenas opciones",
    heading: "Alojado, para ir tranquilos. Autoalojado, para tener el control.",
    intro: "La misma app del hogar en ambos casos. Con el alojamiento oficial, el servidor no es cosa vuestra; si lo alojáis vosotros, tenéis las llaves y ponéis vuestros propios límites.",
    official: "Alojamiento oficial",
    officialTitle: "Todas las funciones, gratis hasta cuatro personas",
    officialBody: "Los hogares de hasta cuatro miembros usan el alojamiento oficial gratis. Cada hogar tiene 1 GB para fotos, tiques y otros adjuntos. Listas, tareas, recetas, dinero y todo lo demás están disponibles sin funciones de pago.",
    officialList: [
      "Máximo 10 MB por archivo subido",
      "Sin anuncios y sin venta de datos del hogar",
      "Reconocimiento de texto en el propio dispositivo en las apps de iOS y Android, así que los escaneos no gastan una cuota de IA alojada",
      "Los hogares de 5 o más miembros necesitan una suscripción Premium: 3,99 € al mes o 29,99 € al año, cancelable en cualquier momento",
      "Los límites pueden ajustarse si el uso real hace insostenible el servicio gratuito; los cambios se explicarán antes en la página de transparencia",
    ],
    terms: "Términos del servicio",
    privacy: "Privacidad",
    transparency: "Transparencia",
    inEnglish: "(términos y privacidad en inglés)",
    officialCta: "Usar el alojamiento oficial",
    own: "Vuestro propio servidor",
    ownTitle: "El producto completo, no una edición comunitaria",
    ownBody: "Un solo servidor ejecuta la app web, la API y PostgreSQL con Docker Compose. Los adjuntos se quedan en el disco del servidor o van a cualquier almacenamiento compatible con S3. Sin límite de miembros, sin facturación, sin cuota de almacenamiento salvo que la pongáis vosotros, y nada se envía al proyecto.",
    ownList: [
      "Código fuente AGPL-3.0, con todas las funciones",
      "Imágenes listas para amd64 y arm64 (sirve una Raspberry Pi 4 o 5), o compiladlo desde el código fuente",
      "Vuestra base de datos, almacenamiento, dominio y copias de seguridad, y decidís quién puede registrarse: cualquiera, solo con invitación o nadie más",
      "HTTPS con el Caddy incluido, vuestro propio proxy inverso o un túnel como Tailscale",
      "Las apps de iOS y Android se conectan por HTTPS: tocad «Elige tu servidor» al iniciar sesión",
      "Las notificaciones push del teléfono pasan por el servicio de reenvío push del proyecto si lo activáis; nunca ve lo que dicen",
    ],
    ownCta: "Leer la guía de self-hosting",
  },
  fr: {
    title: "Application du foyer hébergée ou auto-hébergée — mitlist",
    description: "Utilisez mitlist sur l’hébergement officiel, gratuit jusqu’à quatre personnes, ou auto-hébergez l’application open source complète avec Docker Compose.",
    eyebrow: "Deux bonnes options",
    heading: "Hébergé pour la simplicité. Auto-hébergé pour le contrôle.",
    intro: "La même application du foyer dans les deux cas. Avec l’hébergement officiel, le serveur n’est plus votre affaire ; en auto-hébergement, vous gardez les clés et fixez vos propres limites.",
    official: "Hébergement officiel",
    officialTitle: "Toutes les fonctions, gratuites jusqu’à quatre personnes",
    officialBody: "Les foyers de quatre membres au plus utilisent l’hébergement officiel gratuitement. Chaque foyer dispose de 1 Go pour les photos, les tickets et les autres pièces jointes. Listes, tâches, recettes, dépenses et tout le reste ne sont pas réservés à une offre payante.",
    officialList: [
      "10 Mo maximum par fichier envoyé",
      "Pas de publicité, pas de vente des données du foyer",
      "Reconnaissance de texte sur l’appareil dans les applications iOS et Android : les scans ne consomment aucun quota d’IA hébergée",
      "Les foyers de 5 membres ou plus ont besoin d’un abonnement Premium : 3,99 € par mois ou 29,99 € par an, résiliable à tout moment",
      "Les limites peuvent évoluer si l’usage réel rend le service gratuit intenable ; tout changement sera d’abord expliqué sur la page Transparence",
    ],
    terms: "Conditions d’utilisation",
    privacy: "Confidentialité",
    transparency: "Transparence",
    inEnglish: "(conditions et confidentialité en anglais)",
    officialCta: "Utiliser l’hébergement officiel",
    own: "Votre propre serveur",
    ownTitle: "Le produit complet, pas une édition communautaire",
    ownBody: "Un seul serveur fait tourner l’application Web, l’API et PostgreSQL avec Docker Compose. Les pièces jointes restent sur le disque du serveur ou vont dans n’importe quel stockage compatible S3. Pas de limite de membres, pas de facturation, pas de quota de stockage sauf si vous en fixez un, et rien n’est envoyé au projet.",
    ownList: [
      "Code source sous AGPL-3.0, toutes les fonctions incluses",
      "Images prêtes pour amd64 et arm64 (un Raspberry Pi 4 ou 5 suffit), ou compilation depuis les sources",
      "Votre base de données, votre stockage, votre domaine, vos sauvegardes, et vous choisissez qui peut s’inscrire : tout le monde, sur invitation seulement ou personne de nouveau",
      "HTTPS avec le Caddy fourni, votre propre reverse proxy ou un tunnel comme Tailscale",
      "Les applications iOS et Android se connectent en HTTPS : appuyez sur « Choisir le serveur » à la connexion",
      "Les notifications sur le téléphone passent par le relais push du projet si vous l’activez ; il ne voit jamais leur contenu",
    ],
    ownCta: "Lire le guide d’auto-hébergement",
  },
  nl: {
    title: "Huishoud-app: officiële hosting of zelf hosten — mitlist",
    description: "Gebruik mitlist op de officiële hosting, gratis tot vier personen, of host de complete opensource-app zelf met Docker Compose op je eigen server.",
    eyebrow: "Twee goede wegen",
    heading: "Gehost voor gemak. Zelf gehost voor controle.",
    intro: "Hoe dan ook dezelfde huishoud-app. Met de officiële hosting heb je geen omkijken naar de server; host je zelf, dan heb je de sleutels en bepaal je je eigen grenzen.",
    official: "Officiële hosting",
    officialTitle: "Alle functies, gratis tot vier personen",
    officialBody: "Huishoudens met maximaal vier leden gebruiken de officiële hosting gratis. Elk huishouden krijgt 1 GB voor foto’s, bonnen en andere bijlagen. Lijsten, klusjes, recepten, geld en de rest zitten niet achter een betaalmuur.",
    officialList: [
      "Maximaal 10 MB per geüpload bestand",
      "Geen advertenties en geen verkoop van huishoudgegevens",
      "Tekstherkenning op het apparaat zelf in de iOS- en Android-apps, dus scans kosten geen gehost AI-tegoed",
      "Huishoudens met 5 of meer leden hebben één Premium-abonnement nodig: € 3,99 per maand of € 29,99 per jaar, op elk moment opzegbaar",
      "De limieten kunnen veranderen als het echte gebruik de gratis dienst onhoudbaar maakt; wijzigingen leggen we eerst uit op de transparantiepagina",
    ],
    terms: "Gebruiksvoorwaarden",
    privacy: "Privacy",
    transparency: "Transparantie",
    inEnglish: "(voorwaarden en privacy in het Engels)",
    officialCta: "Officiële hosting gebruiken",
    own: "Je eigen server",
    ownTitle: "Het complete product, geen community-editie",
    ownBody: "Eén server draait de webapp, de API en PostgreSQL met Docker Compose. Bijlagen blijven op de schijf van de server of gaan naar elke S3-compatibele opslag. Geen ledenlimiet, geen facturering, geen opslaglimiet tenzij je er een instelt, en niets belt naar huis.",
    ownList: [
      "Broncode onder AGPL-3.0, met alle functies",
      "Kant-en-klare images voor amd64 en arm64 (een Raspberry Pi 4 of 5 werkt), of zelf bouwen vanaf de broncode",
      "Jullie database, opslag, domein en back-ups, en jij bepaalt wie zich kan registreren: iedereen, alleen met een uitnodiging of niemand nieuw",
      "HTTPS via de meegeleverde Caddy, je eigen reverse proxy of een tunnel zoals Tailscale",
      "De iOS- en Android-apps verbinden via HTTPS: tik bij het inloggen op ‘Kies je server’",
      "Pushmeldingen op je telefoon gaan via de pushrelay van het project als je die aanzet; die ziet nooit wat erin staat",
    ],
    ownCta: "Lees de handleiding voor zelf hosten",
  },
};
