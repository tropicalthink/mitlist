import type { SiteLanguage } from "./site";

// The security page: how to report a vulnerability privately.
export interface SecurityCopy {
  title: string;
  description: string;
  eyebrow: string;
  heading: string;
  intro: string;
  reportTitle: string;
  reportHeading: string;
  /** Text before and after the security address. */
  reportBefore: string;
  reportAfter: string;
  cta: string;
  nextTitle: string;
  nextHeading: string;
  next: string[];
  note: string;
}

export const securityCopy: Record<SiteLanguage, SecurityCopy> = {
  en: {
    title: "Report a security issue — mitlist",
    description: "How to report a security vulnerability in mitlist privately, what to include, and what not to send.",
    eyebrow: "Report privately",
    heading: "Help us keep households safe.",
    intro: "If you believe you have found a vulnerability, please tell us privately so we can investigate and protect people before details are shared publicly.",
    reportTitle: "Report an issue",
    reportHeading: "Email our security contact",
    reportBefore: "Send a clear description, affected URL or version, reproduction steps, and the impact you observed to",
    reportAfter: "Please do not include household data you do not own.",
    cta: "Email security",
    nextTitle: "What happens next",
    nextHeading: "We will keep you in the loop",
    next: ["We acknowledge reports as soon as practical.", "We investigate and share progress when we can.", "We coordinate disclosure after a fix is available.", "We credit reporters who want to be named."],
    note: "During public beta, response times are best-effort. Do not open public issues for unpatched vulnerabilities.",
  },
  de: {
    title: "Sicherheitslücke melden — mitlist",
    description: "Wie du eine Sicherheitslücke in mitlist vertraulich meldest, was in die Meldung gehört und was du nicht mitschicken solltest.",
    eyebrow: "Vertraulich melden",
    heading: "Hilf uns, Haushalte zu schützen.",
    intro: "Wenn du glaubst, eine Sicherheitslücke gefunden zu haben, sag es uns bitte vertraulich, damit wir sie untersuchen und Menschen schützen können, bevor Details öffentlich werden.",
    reportTitle: "Problem melden",
    reportHeading: "Schreib an unseren Sicherheitskontakt",
    reportBefore: "Schick eine klare Beschreibung, die betroffene URL oder Version, die Schritte zum Nachstellen und die beobachteten Auswirkungen an",
    reportAfter: "Bitte schick keine Haushaltsdaten mit, die dir nicht gehören.",
    cta: "Sicherheitskontakt anschreiben",
    nextTitle: "Wie es weitergeht",
    nextHeading: "Wir halten dich auf dem Laufenden",
    next: ["Wir bestätigen Meldungen so bald wie möglich.", "Wir untersuchen das Problem und berichten über Fortschritte, wenn wir können.", "Wir stimmen die Veröffentlichung ab, sobald es einen Fix gibt.", "Wir nennen Meldende, die genannt werden möchten."],
    note: "Während der öffentlichen Beta antworten wir so schnell, wie es uns möglich ist. Bitte eröffne keine öffentlichen Issues für Sicherheitslücken, die noch nicht behoben sind.",
  },
  es: {
    title: "Informar de una vulnerabilidad — mitlist",
    description: "Cómo informar en privado de una vulnerabilidad de seguridad en mitlist, qué incluir y qué no enviar.",
    eyebrow: "Informa en privado",
    heading: "Ayúdanos a proteger los hogares.",
    intro: "Si crees que has encontrado una vulnerabilidad, cuéntanoslo en privado para que podamos investigarla y proteger a las personas antes de que se publiquen los detalles.",
    reportTitle: "Informar de un problema",
    reportHeading: "Escribe a nuestro contacto de seguridad",
    reportBefore: "Envía una descripción clara, la URL o versión afectada, los pasos para reproducirlo y el impacto que observaste a",
    reportAfter: "No incluyas datos de hogares que no sean tuyos.",
    cta: "Escribir a seguridad",
    nextTitle: "Qué pasa después",
    nextHeading: "Te mantendremos al tanto",
    next: ["Confirmamos la recepción de los informes lo antes posible.", "Investigamos y te contamos los avances cuando podemos.", "Coordinamos la divulgación cuando haya una corrección disponible.", "Damos crédito a quien quiera aparecer con su nombre."],
    note: "Durante la beta pública respondemos en cuanto podemos, sin plazos garantizados. No abras incidencias públicas sobre vulnerabilidades sin corregir.",
  },
  fr: {
    title: "Signaler une faille de sécurité — mitlist",
    description: "Comment signaler en privé une faille de sécurité dans mitlist, quoi inclure et ce qu’il ne faut pas envoyer.",
    eyebrow: "Signaler en privé",
    heading: "Aidez-nous à protéger les foyers.",
    intro: "Si vous pensez avoir trouvé une faille, prévenez-nous en privé afin que nous puissions l’examiner et protéger les personnes avant que les détails ne soient rendus publics.",
    reportTitle: "Signaler un problème",
    reportHeading: "Écrivez à notre contact sécurité",
    reportBefore: "Envoyez une description claire, l’URL ou la version concernée, les étapes pour reproduire le problème et l’impact observé à",
    reportAfter: "N’incluez pas de données de foyers qui ne vous appartiennent pas.",
    cta: "Écrire au contact sécurité",
    nextTitle: "La suite",
    nextHeading: "Nous vous tenons informé",
    next: ["Nous accusons réception des signalements dès que possible.", "Nous enquêtons et partageons l’avancement quand nous le pouvons.", "Nous coordonnons la divulgation une fois un correctif disponible.", "Nous citons les personnes qui le souhaitent."],
    note: "Pendant la bêta publique, nous répondons dès que possible, sans délai garanti. N’ouvrez pas de ticket public pour une faille non corrigée.",
  },
  nl: {
    title: "Een beveiligingsprobleem melden — mitlist",
    description: "Hoe je een kwetsbaarheid in mitlist vertrouwelijk meldt, wat je meestuurt en wat je beter niet kunt sturen.",
    eyebrow: "Vertrouwelijk melden",
    heading: "Help ons huishoudens veilig te houden.",
    intro: "Denk je een kwetsbaarheid te hebben gevonden? Laat het ons vertrouwelijk weten, zodat we het kunnen onderzoeken en mensen kunnen beschermen voordat details openbaar worden.",
    reportTitle: "Een probleem melden",
    reportHeading: "Mail ons beveiligingscontact",
    reportBefore: "Stuur een duidelijke beschrijving, de betrokken URL of versie, de stappen om het na te bootsen en de gevolgen die je zag naar",
    reportAfter: "Stuur geen huishoudgegevens mee die niet van jou zijn.",
    cta: "Beveiliging mailen",
    nextTitle: "Wat er daarna gebeurt",
    nextHeading: "We houden je op de hoogte",
    next: ["We bevestigen meldingen zo snel als het kan.", "We zoeken het uit en delen de voortgang wanneer dat kan.", "We stemmen de openbaarmaking af zodra er een oplossing is.", "We noemen melders die genoemd willen worden."],
    note: "Tijdens de openbare bèta reageren we zo snel als we kunnen, zonder garantie. Open geen openbare issues voor kwetsbaarheden die nog niet zijn opgelost.",
  },
};
