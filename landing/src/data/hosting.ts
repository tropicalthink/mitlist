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
  /** The quick start under both cards (#quick-start). The commands are the guide's. */
  quick: string;
  quickTitle: string;
  quickNeeds: string;
  /** The small section on the home page. */
  homeTitle: string;
  homeBody: string;
  /** What it runs on, under the command. */
  homeNeeds: string;
  quickSteps: { title: string; body: string }[];
  quickAfter: string;
  /** What update, doctor and backup do, in that order. */
  quickHelper: [string, string, string];
  quickCompose: string;
  copy: string;
  copied: string;
}

export const hostingCopy: Record<SiteLanguage, HostingCopy> = {
  en: {
    title: "Self-hosted shopping list and household app — mitlist",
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
      "Text recognition on the device itself, in the apps and in the browser, so scans do not spend a hosted AI allowance",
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
      "One ready-made image for amd64 and arm64 (a Raspberry Pi 4 or 5 works), or build from source",
      "Your database, storage, domain and backups, and you decide who can sign up: anyone, only people with an invite, or nobody new",
      "HTTPS through the bundled Caddy, your own reverse proxy, or a tunnel such as Tailscale",
      "The iOS and Android apps connect over HTTPS: tap “Choose your server” on the sign-in screen",
      "Phone notifications go through the project's push relay if you turn it on; it never sees what they say",
    ],
    ownCta: "Read the self-hosting guide",
    quick: "Quick start",
    quickTitle: "One command, one question",
    quickNeeds: "It runs in Docker on 64-bit Linux (Debian, Ubuntu, Raspberry Pi OS and the like), Intel/AMD or ARM. A Raspberry Pi 4 or 5, an old laptop, a NAS or a small rented server with 1 GB of memory is enough, as long as it stays on. Windows and Mac are not supported yet.",
    homeTitle: "Or run it yourself",
    homeBody: "The whole app on your own computer, free forever, for any number of people. One command, one question.",
    homeNeeds: "Runs in Docker on 64-bit Linux, from a Raspberry Pi 4 up, with 1 GB of memory.",
    quickSteps: [
      { title: "Run the command", body: "It offers to install Docker if it is missing, and asks how your household will open mitlist." },
      { title: "Open the address it shows", body: "Make the first account. It is yours, and after it only people you invite get in." },
      { title: "Invite the others", body: "Send a link: in a browser they type a name and they are in. With an https address, the phone app connects by scanning a code." },
    ],
    quickAfter: "Afterwards, three commands are all you need:",
    quickHelper: [
      "the newest version; goes back by itself if that fails",
      "looks at everything and says what to fix",
      "a backup now; one is made every night anyway",
    ],
    quickCompose: "Prefer your own Docker Compose? Take the compose file",
    copy: "Copy",
    copied: "Copied",
  },
  de: {
    title: "Einkaufsliste und Haushalts-App selbst hosten — mitlist",
    description: "Nutze mitlist im offiziellen Hosting, kostenlos für bis zu vier Personen, oder betreib die komplette Open-Source-App mit Docker Compose auf deinem Server.",
    eyebrow: "Zwei gute Wege",
    heading: "Bequem gehostet. Oder selbst gehostet, mit voller Kontrolle.",
    intro: "So oder so dieselbe Haushalts-App. Beim offiziellen Hosting kümmern wir uns um den Server; hostest du selbst, hast du die Schlüssel und legst deine eigenen Grenzen fest.",
    official: "Offizielles Hosting",
    officialTitle: "Alle Funktionen, kostenlos für bis zu vier Personen",
    officialBody: "Haushalte mit bis zu vier Mitgliedern nutzen das offizielle Hosting kostenlos. Jeder Haushalt bekommt 1 GB für Fotos, Belege und andere Anhänge. Listen, Aufgaben, Rezepte, Geld und alles andere liegen nicht hinter einer Bezahlschranke.",
    officialList: [
      "Höchstens 10 MB pro hochgeladener Datei",
      "Keine Werbung und kein Verkauf von Haushaltsdaten",
      "Texterkennung direkt auf dem Gerät, in den Apps und im Browser, Scans verbrauchen also kein gehostetes KI-Kontingent",
      "Haushalte mit 5 oder mehr Mitgliedern brauchen ein Premium-Abo: 3,99 € monatlich oder 29,99 € jährlich, jederzeit kündbar",
      "Die Grenzen können sich ändern, falls die tatsächliche Nutzung den kostenlosen Dienst untragbar macht; Änderungen erklären wir vorher auf der Transparenzseite",
    ],
    terms: "AGB",
    privacy: "Datenschutz",
    transparency: "Transparenz",
    officialCta: "Offizielles Hosting nutzen",
    own: "Dein eigener Server",
    ownTitle: "Das komplette Produkt, keine Community-Edition",
    ownBody: "Ein Server betreibt Web-App, API und PostgreSQL mit Docker Compose. Anhänge bleiben auf der Festplatte des Servers oder liegen in einem beliebigen S3-kompatiblen Speicher. Keine Mitgliedergrenze, keine Abrechnung, kein Speicherlimit, solange du keins setzt, und nichts telefoniert nach Hause.",
    ownList: [
      "Quellcode unter AGPL-3.0, mit allen Funktionen",
      "Ein fertiges Image für amd64 und arm64 (ein Raspberry Pi 4 oder 5 reicht) oder selbst aus dem Quellcode bauen",
      "Deine Datenbank, dein Speicher, deine Domain, deine Backups, und du bestimmst, wer sich registrieren kann: alle, nur mit Einladung oder niemand Neues",
      "HTTPS über das mitgelieferte Caddy, deinen eigenen Reverse Proxy oder einen Tunnel wie Tailscale",
      "Die iOS- und Android-Apps verbinden sich per HTTPS: beim Anmelden auf „Server wählen“ tippen",
      "Push-Benachrichtigungen aufs Handy laufen über das Push-Relay des Projekts, wenn du es einschaltest; es sieht nie, was darin steht",
    ],
    ownCta: "Zur Self-Hosting-Anleitung",
    quick: "Schnellstart",
    quickTitle: "Ein Befehl, eine Frage",
    quickNeeds: "mitlist läuft in Docker auf 64-Bit-Linux (Debian, Ubuntu, Raspberry Pi OS und ähnliche), auf Intel/AMD oder ARM. Ein Raspberry Pi 4 oder 5, ein alter Laptop, ein NAS oder ein kleiner gemieteter Server mit 1 GB Arbeitsspeicher reicht, solange er anbleibt. Windows und Mac werden noch nicht unterstützt.",
    homeTitle: "Oder du betreibst es selbst",
    homeBody: "Die ganze App auf deinem eigenen Rechner, für immer kostenlos, für beliebig viele Personen. Ein Befehl, eine Frage.",
    homeNeeds: "Läuft in Docker auf 64-Bit-Linux, ab einem Raspberry Pi 4, mit 1 GB Arbeitsspeicher.",
    quickSteps: [
      { title: "Befehl ausführen", body: "Fehlt Docker, bietet er an, es zu installieren. Dann fragt er, wie dein Haushalt mitlist öffnen soll." },
      { title: "Die angezeigte Adresse öffnen", body: "Leg das erste Konto an. Es gehört dir, danach kommen nur Leute rein, die du einlädst." },
      { title: "Die anderen einladen", body: "Schick einen Link: Im Browser geben sie einen Namen ein und sind drin. Mit einer https-Adresse verbindet sich die Handy-App per Code-Scan." },
    ],
    quickAfter: "Danach reichen drei Befehle:",
    quickHelper: [
      "die neueste Version; klappt es nicht, läuft von selbst wieder die alte",
      "prüft alles und sagt, was zu tun ist",
      "jetzt eine Sicherung; jede Nacht entsteht ohnehin eine",
    ],
    quickCompose: "Lieber dein eigenes Docker Compose? Hier ist die Compose-Datei",
    copy: "Kopieren",
    copied: "Kopiert",
  },
  es: {
    title: "Lista de la compra y app del hogar self-hosted — mitlist",
    description: "Usa mitlist en el alojamiento oficial, gratis hasta cuatro personas, o instala la app completa de código abierto en tu servidor con Docker Compose.",
    eyebrow: "Dos buenas opciones",
    heading: "Alojado, sin preocupaciones. Autoalojado, con todo el control.",
    intro: "La misma app del hogar en ambos casos. Con el alojamiento oficial, el servidor no es cosa tuya; si lo alojas tú, tienes las llaves y pones tus propios límites.",
    official: "Alojamiento oficial",
    officialTitle: "Todas las funciones, gratis hasta cuatro personas",
    officialBody: "Los hogares de hasta cuatro miembros usan el alojamiento oficial gratis. Cada hogar tiene 1 GB para fotos, tiques y otros adjuntos. Listas, tareas, recetas, dinero y todo lo demás están disponibles sin funciones de pago.",
    officialList: [
      "Máximo 10 MB por archivo subido",
      "Sin anuncios y sin venta de datos del hogar",
      "Reconocimiento de texto en el propio dispositivo, en las apps y en el navegador, así que los escaneos no gastan una cuota de IA alojada",
      "Los hogares de 5 o más miembros necesitan una suscripción Premium: 3,99 € al mes o 29,99 € al año, cancelable en cualquier momento",
      "Los límites pueden ajustarse si el uso real hace insostenible el servicio gratuito; los cambios se explicarán antes en la página de transparencia",
    ],
    terms: "Términos del servicio",
    privacy: "Privacidad",
    transparency: "Transparencia",
    inEnglish: "(términos y privacidad en inglés)",
    officialCta: "Usar el alojamiento oficial",
    own: "Tu propio servidor",
    ownTitle: "El producto completo, no una edición comunitaria",
    ownBody: "Un solo servidor ejecuta la app web, la API y PostgreSQL con Docker Compose. Los adjuntos se quedan en el disco del servidor o van a cualquier almacenamiento compatible con S3. Sin límite de miembros, sin facturación, sin cuota de almacenamiento salvo que la pongas tú, y nada se envía al proyecto.",
    ownList: [
      "Código fuente AGPL-3.0, con todas las funciones",
      "Una imagen lista para amd64 y arm64 (sirve una Raspberry Pi 4 o 5), o compílalo desde el código fuente",
      "Tu base de datos, almacenamiento, dominio y copias de seguridad, y tú decides quién puede registrarse: cualquiera, solo con invitación o nadie más",
      "HTTPS con el Caddy incluido, tu propio proxy inverso o un túnel como Tailscale",
      "Las apps de iOS y Android se conectan por HTTPS: toca «Elige tu servidor» al iniciar sesión",
      "Las notificaciones push del teléfono pasan por el servicio de reenvío push del proyecto si lo activas; nunca ve lo que dicen",
    ],
    ownCta: "Leer la guía de self-hosting",
    quick: "Inicio rápido",
    quickTitle: "Un comando, una pregunta",
    quickNeeds: "mitlist funciona en Docker sobre Linux de 64 bits (Debian, Ubuntu, Raspberry Pi OS y similares), con Intel/AMD o ARM. Basta una Raspberry Pi 4 o 5, un portátil viejo, un NAS o un pequeño servidor alquilado con 1 GB de memoria, siempre que se quede encendido. Windows y Mac aún no son compatibles.",
    homeTitle: "O instálalo tú",
    homeBody: "Toda la app en tu propio ordenador, gratis para siempre y para cualquier número de personas. Un comando, una pregunta.",
    homeNeeds: "Funciona en Docker sobre Linux de 64 bits, desde una Raspberry Pi 4, con 1 GB de memoria.",
    quickSteps: [
      { title: "Ejecuta el comando", body: "Si falta Docker, te ofrece instalarlo, y te pregunta cómo abrirá mitlist tu hogar." },
      { title: "Abre la dirección que muestra", body: "Crea la primera cuenta. Es la tuya, y después solo entra quien tú invites." },
      { title: "Invita a los demás", body: "Envía un enlace: en el navegador escriben un nombre y ya están dentro. Con una dirección https, la app del móvil se conecta escaneando un código." },
    ],
    quickAfter: "Después bastan tres comandos:",
    quickHelper: [
      "la versión más reciente; si falla, vuelve sola a la anterior",
      "lo revisa todo y dice qué hay que arreglar",
      "una copia ahora; de todos modos se hace una cada noche",
    ],
    quickCompose: "¿Prefieres tu propio Docker Compose? Aquí tienes el archivo",
    copy: "Copiar",
    copied: "Copiado",
  },
  fr: {
    title: "Liste de courses et app du foyer auto-hébergées — mitlist",
    description: "Utilise mitlist sur l’hébergement officiel, gratuit jusqu’à quatre personnes, ou auto-héberge l’application open source complète avec Docker Compose.",
    eyebrow: "Deux bonnes options",
    heading: "Hébergé pour la simplicité. Auto-hébergé pour le contrôle.",
    intro: "La même application du foyer dans les deux cas. Avec l’hébergement officiel, le serveur n’est plus ton affaire ; en auto-hébergement, tu gardes les clés et fixes tes propres limites.",
    official: "Hébergement officiel",
    officialTitle: "Toutes les fonctions, gratuites jusqu’à quatre personnes",
    officialBody: "Les foyers de quatre membres au plus utilisent l’hébergement officiel gratuitement. Chaque foyer dispose de 1 Go pour les photos, les tickets et les autres pièces jointes. Listes, tâches, recettes, dépenses et tout le reste ne sont pas réservés à une offre payante.",
    officialList: [
      "10 Mo maximum par fichier envoyé",
      "Pas de publicité, pas de vente des données du foyer",
      "Reconnaissance de texte sur l’appareil, dans les applications et dans le navigateur : les scans ne consomment aucun quota d’IA hébergée",
      "Les foyers de 5 membres ou plus ont besoin d’un abonnement Premium : 3,99 € par mois ou 29,99 € par an, résiliable à tout moment",
      "Les limites peuvent évoluer si l’usage réel rend le service gratuit intenable ; tout changement sera d’abord expliqué sur la page Transparence",
    ],
    terms: "Conditions d’utilisation",
    privacy: "Confidentialité",
    transparency: "Transparence",
    inEnglish: "(conditions et confidentialité en anglais)",
    officialCta: "Utiliser l’hébergement officiel",
    own: "Ton propre serveur",
    ownTitle: "Le produit complet, pas une édition communautaire",
    ownBody: "Un seul serveur fait tourner l’application Web, l’API et PostgreSQL avec Docker Compose. Les pièces jointes restent sur le disque du serveur ou vont dans n’importe quel stockage compatible S3. Pas de limite de membres, pas de facturation, pas de quota de stockage sauf si tu en fixes un, et rien n’est envoyé au projet.",
    ownList: [
      "Code source sous AGPL-3.0, toutes les fonctions incluses",
      "Une image prête pour amd64 et arm64 (un Raspberry Pi 4 ou 5 suffit), ou compilation depuis les sources",
      "Ta base de données, ton stockage, ton domaine, tes sauvegardes, et tu choisis qui peut s’inscrire : tout le monde, sur invitation seulement ou personne de nouveau",
      "HTTPS avec le Caddy fourni, ton propre reverse proxy ou un tunnel comme Tailscale",
      "Les applications iOS et Android se connectent en HTTPS : appuie sur « Choisir le serveur » à la connexion",
      "Les notifications sur le téléphone passent par le relais push du projet si tu l’actives ; il ne voit jamais leur contenu",
    ],
    ownCta: "Lire le guide d’auto-hébergement",
    quick: "Démarrage rapide",
    quickTitle: "Une commande, une question",
    quickNeeds: "mitlist tourne dans Docker sous Linux 64 bits (Debian, Ubuntu, Raspberry Pi OS et similaires), sur Intel/AMD ou ARM. Un Raspberry Pi 4 ou 5, un vieux portable, un NAS ou un petit serveur loué avec 1 Go de mémoire suffit, s’il reste allumé. Windows et Mac ne sont pas encore pris en charge.",
    homeTitle: "Ou héberge-le toi-même",
    homeBody: "Toute l’application sur ton propre ordinateur, gratuite pour toujours, quel que soit le nombre de personnes. Une commande, une question.",
    homeNeeds: "Tourne dans Docker sous Linux 64 bits, à partir d’un Raspberry Pi 4, avec 1 Go de mémoire.",
    quickSteps: [
      { title: "Lance la commande", body: "Si Docker manque, elle propose de l’installer, puis demande comment ton foyer ouvrira mitlist." },
      { title: "Ouvre l’adresse affichée", body: "Crée le premier compte. C’est le tien, et ensuite seules les personnes que tu invites peuvent entrer." },
      { title: "Invite les autres", body: "Envoie un lien : dans le navigateur, il suffit d’écrire un nom. Avec une adresse https, l’application du téléphone se connecte en scannant un code." },
    ],
    quickAfter: "Ensuite, trois commandes suffisent :",
    quickHelper: [
      "la dernière version ; en cas d’échec, l’ancienne revient toute seule",
      "vérifie tout et dit quoi corriger",
      "une sauvegarde maintenant ; il s’en fait une chaque nuit de toute façon",
    ],
    quickCompose: "Tu préfères ton propre Docker Compose ? Voici le fichier",
    copy: "Copier",
    copied: "Copié",
  },
  nl: {
    title: "Boodschappenlijst en huishoud-app zelf hosten — mitlist",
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
      "Tekstherkenning op het apparaat zelf, in de apps en in de browser, dus scans kosten geen gehost AI-tegoed",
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
      "Eén kant-en-klare image voor amd64 en arm64 (een Raspberry Pi 4 of 5 werkt), of zelf bouwen vanaf de broncode",
      "Je database, opslag, domein en back-ups, en jij bepaalt wie zich kan registreren: iedereen, alleen met een uitnodiging of niemand nieuw",
      "HTTPS via de meegeleverde Caddy, je eigen reverse proxy of een tunnel zoals Tailscale",
      "De iOS- en Android-apps verbinden via HTTPS: tik bij het inloggen op ‘Kies je server’",
      "Pushmeldingen op je telefoon gaan via de pushrelay van het project als je die aanzet; die ziet nooit wat erin staat",
    ],
    ownCta: "Lees de handleiding voor zelf hosten",
    quick: "Snel beginnen",
    quickTitle: "Eén opdracht, één vraag",
    quickNeeds: "mitlist draait in Docker op 64-bits Linux (Debian, Ubuntu, Raspberry Pi OS en dergelijke), op Intel/AMD of ARM. Een Raspberry Pi 4 of 5, een oude laptop, een NAS of een kleine gehuurde server met 1 GB geheugen is genoeg, zolang hij aan blijft staan. Windows en Mac worden nog niet ondersteund.",
    homeTitle: "Of draai het zelf",
    homeBody: "De hele app op je eigen computer, voor altijd gratis, voor hoeveel mensen je ook wilt. Eén opdracht, één vraag.",
    homeNeeds: "Draait in Docker op 64-bits Linux, vanaf een Raspberry Pi 4, met 1 GB geheugen.",
    quickSteps: [
      { title: "Voer de opdracht uit", body: "Als Docker ontbreekt, biedt hij aan het te installeren. Daarna vraagt hij hoe je huishouden mitlist gaat openen." },
      { title: "Open het adres dat je ziet", body: "Maak het eerste account. Dat is van jou, daarna komen alleen mensen binnen die jij uitnodigt." },
      { title: "Nodig de anderen uit", body: "Stuur een link: in de browser typen ze een naam en ze zijn binnen. Met een https-adres verbindt de telefoonapp door een code te scannen." },
    ],
    quickAfter: "Daarna heb je genoeg aan drie opdrachten:",
    quickHelper: [
      "de nieuwste versie; lukt dat niet, dan komt de oude vanzelf terug",
      "bekijkt alles en zegt wat je moet doen",
      "nu een back-up; elke nacht wordt er toch al een gemaakt",
    ],
    quickCompose: "Liever je eigen Docker Compose? Hier is het bestand",
    copy: "Kopiëren",
    copied: "Gekopieerd",
  },
};
