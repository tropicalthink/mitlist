import type { SiteLanguage } from "./site";

// The transparency page. Facts (places, providers, prices, dates) are the same
// in every language and match the privacy policy; only the words change.
export interface TransparencyCopy {
  title: string;
  description: string;
  eyebrow: string;
  heading: string;
  intro: string;
  promisesTitle: string;
  promises: string[];
  smallTitle: string;
  small: string[];
  services: string;
  /** Links the privacy policy, which lists every provider. */
  servicesLink: string;
  moneyTitle: string;
  money: string[];
  cta: string;
}

export const transparencyCopy: Record<SiteLanguage, TransparencyCopy> = {
  en: {
    title: "Transparency: how free hosting is paid for — mitlist",
    description: "How mitlist plans to keep official hosting free, what it costs, and which promises do not change.",
    eyebrow: "Show the workings",
    heading: "Free should come with a plan.",
    intro: "Official hosting is designed to stay modest, legible, and inexpensive to operate. This page records the limits, infrastructure, and funding model in public.",
    promisesTitle: "What does not change",
    promises: [
      "The complete self-hosted product stays free and open source under the AGPL.",
      "There will be no ads and no selling household data.",
      "The official app will not deliberately cripple self-hosting.",
      "Export and account deletion remain available; your data is not leverage.",
      "Our own tools show us accounts and numbers, never what is in your lists, expenses or notes. The privacy policy says exactly what we see.",
    ],
    smallTitle: "How hosting stays small",
    small: [
      "The hosted service runs across infrastructure we operate in Eygelshoven, the Netherlands, and Nuremberg, Germany. PostgreSQL is self-managed and replicated, Cloudflare fronts the service, and Cloudflare R2 stores attachments under our EU data-location configuration. Each household has 1 GB of file storage, with atomic quota reservations and cleanup of abandoned uploads.",
      "Lists, receipts and recipes are read on the device itself, on phones and in browsers alike. No hosted AI service is called for a scan.",
      "Encrypted PostgreSQL backups are taken twice daily. A rolling 30-day retention policy and a separate recovery copy for R2 attachments are public-beta launch work; until those controls are verified, we do not claim a zero recovery point or independent attachment backup.",
    ],
    services: "Other services in the loop: Amazon SES in Frankfurt for transactional email, Firebase for push notifications and app attestation, Cloudflare Turnstile for web guest sign-up, and a self-run GlitchTip for crash reports.",
    servicesLink: "The privacy policy lists each one with what it receives.",
    moneyTitle: "How the money works",
    money: [
      "Households of up to four members use official hosting for free. Households of five or more people pay €3.99 monthly or €29.99 yearly for Premium. One subscription covers the household and unlocks nothing else: no feature gates, no ads, no upsells. Web subscriptions run through Polar; in-app subscriptions through the App Store and Google Play. Taxes and the final amount are shown before payment, and store prices may vary by region.",
      "Premium pays for infrastructure first. As the hosted service settles, this page will publish the monthly compute, storage, email, and monitoring totals rather than inventing numbers in advance.",
      "If Premium cannot cover growth, the first response is tighter fair-use limits, announced here at least 30 days ahead — not feature locks in the open-source app.",
    ],
    cta: "Follow the work on GitHub",
  },
  de: {
    title: "Transparenz: wie das kostenlose Hosting bezahlt wird — mitlist",
    description: "Wie mitlist das offizielle Hosting kostenlos halten will, was es kostet und welche Versprechen sich nicht ändern.",
    eyebrow: "Offen gezeigt",
    heading: "Kostenlos braucht einen Plan.",
    intro: "Das offizielle Hosting soll bescheiden, nachvollziehbar und günstig im Betrieb bleiben. Auf dieser Seite stehen Grenzen, Infrastruktur und Finanzierung öffentlich.",
    promisesTitle: "Was sich nicht ändert",
    promises: [
      "Das komplette selbst gehostete Produkt bleibt kostenlos und Open Source unter der AGPL.",
      "Es wird keine Werbung geben und keinen Verkauf von Haushaltsdaten.",
      "Die offizielle App wird das Selbsthosten nicht absichtlich einschränken.",
      "Export und Kontolöschung bleiben verfügbar; deine Daten sind kein Druckmittel.",
      "Unsere eigenen Werkzeuge zeigen uns Konten und Zahlen, nie, was in deinen Listen, Ausgaben oder Notizen steht. Die Datenschutzerklärung sagt genau, was wir sehen.",
    ],
    smallTitle: "Wie das Hosting klein bleibt",
    small: [
      "Der gehostete Dienst läuft auf Infrastruktur, die wir in Eygelshoven (Niederlande) und Nürnberg betreiben. PostgreSQL betreiben wir selbst und repliziert, Cloudflare steht vor dem Dienst, und Cloudflare R2 speichert Anhänge mit unserer Einstellung für Datenhaltung in der EU. Jeder Haushalt hat 1 GB Dateispeicher, mit atomaren Kontingent-Reservierungen und dem Aufräumen abgebrochener Uploads.",
      "Listen, Belege und Rezepte werden auf dem Gerät selbst gelesen, auf dem Handy genauso wie im Browser. Für einen Scan wird kein gehosteter KI-Dienst aufgerufen.",
      "Verschlüsselte PostgreSQL-Backups entstehen zweimal täglich. Eine rollierende Aufbewahrung von 30 Tagen und eine separate Wiederherstellungskopie der R2-Anhänge gehören zur Arbeit für den Start der öffentlichen Beta; bis diese Vorkehrungen geprüft sind, versprechen wir weder eine Wiederherstellung ohne Datenverlust noch ein unabhängiges Backup der Anhänge.",
    ],
    services: "Weitere beteiligte Dienste: Amazon SES in Frankfurt für Transaktions-E-Mails, Firebase für Push-Benachrichtigungen und App-Attestierung, Cloudflare Turnstile für Gastkonten im Web sowie ein selbst betriebenes GlitchTip für Absturzberichte.",
    servicesLink: "Die Datenschutzerklärung nennt jeden Dienst und was er erhält.",
    moneyTitle: "Wie das Geld funktioniert",
    money: [
      "Haushalte mit bis zu vier Mitgliedern nutzen das offizielle Hosting kostenlos. Haushalte ab fünf Personen zahlen 3,99 € monatlich oder 29,99 € jährlich für Premium. Ein Abo deckt den Haushalt ab und schaltet sonst nichts frei: keine Funktionssperren, keine Werbung, keine Zusatzverkäufe. Web-Abos laufen über Polar, In-App-Abos über den App Store und Google Play. Steuern und der Endbetrag werden vor der Zahlung angezeigt; Store-Preise können je nach Region abweichen.",
      "Premium bezahlt zuerst die Infrastruktur. Sobald sich der gehostete Dienst eingespielt hat, veröffentlicht diese Seite die monatlichen Summen für Rechenleistung, Speicher, E-Mail und Monitoring, statt vorab Zahlen zu erfinden.",
      "Wenn Premium das Wachstum nicht deckt, sind engere Fair-Use-Grenzen die erste Antwort, mindestens 30 Tage vorher hier angekündigt, und keine Funktionssperren in der Open-Source-App.",
    ],
    cta: "Die Arbeit auf GitHub verfolgen",
  },
  es: {
    title: "Transparencia: cómo se paga el alojamiento gratuito — mitlist",
    description: "Cómo piensa mitlist mantener gratuito el alojamiento oficial, cuánto cuesta y qué promesas no cambian.",
    eyebrow: "Las cuentas a la vista",
    heading: "Lo gratis necesita un plan.",
    intro: "El alojamiento oficial está pensado para seguir siendo modesto, comprensible y barato de mantener. Esta página recoge en público los límites, la infraestructura y la financiación.",
    promisesTitle: "Lo que no cambia",
    promises: [
      "El producto autoalojado completo sigue siendo gratuito y de código abierto bajo la AGPL.",
      "No habrá anuncios ni venta de datos del hogar.",
      "La app oficial no limitará a propósito el autoalojamiento.",
      "La exportación y el borrado de la cuenta seguirán disponibles; tus datos no son moneda de cambio.",
      "Nuestras propias herramientas nos muestran cuentas y cifras, nunca lo que hay en tus listas, gastos o notas. La política de privacidad dice exactamente qué vemos.",
    ],
    smallTitle: "Cómo se mantiene pequeño el alojamiento",
    small: [
      "El servicio alojado funciona en infraestructura que gestionamos en Eygelshoven (Países Bajos) y Núremberg (Alemania). PostgreSQL lo administramos nosotros y está replicado, Cloudflare está delante del servicio y Cloudflare R2 guarda los adjuntos con nuestra configuración de ubicación de datos en la UE. Cada hogar tiene 1 GB de almacenamiento de archivos, con reservas de cuota atómicas y limpieza de subidas abandonadas.",
      "Las listas, los tiques y las recetas se leen en el propio dispositivo, tanto en el teléfono como en el navegador. Ningún escaneo llama a un servicio de IA alojado.",
      "Las copias de seguridad cifradas de PostgreSQL se hacen dos veces al día. Una retención continua de 30 días y una copia de recuperación aparte para los adjuntos de R2 son trabajo pendiente para el lanzamiento de la beta pública; hasta que esas medidas estén verificadas, no prometemos una recuperación sin pérdida de datos ni una copia independiente de los adjuntos.",
    ],
    services: "Otros servicios que intervienen: Amazon SES en Fráncfort para el correo transaccional, Firebase para las notificaciones push y la verificación de la app, Cloudflare Turnstile para las cuentas de invitado en la web, y un GlitchTip propio para los informes de errores.",
    servicesLink: "La política de privacidad (en inglés) indica cada uno y lo que recibe.",
    moneyTitle: "Cómo funciona el dinero",
    money: [
      "Los hogares de hasta cuatro miembros usan el alojamiento oficial gratis. Los hogares de cinco o más personas pagan 3,99 € al mes o 29,99 € al año por Premium. Una suscripción cubre el hogar y no desbloquea nada más: ni funciones bloqueadas, ni anuncios, ni ventas adicionales. Las suscripciones web se gestionan con Polar; las de la app, con App Store y Google Play. Los impuestos y el importe final se muestran antes del pago, y los precios de las tiendas pueden variar según la región.",
      "Premium paga primero la infraestructura. Cuando el servicio alojado se asiente, esta página publicará los totales mensuales de computación, almacenamiento, correo y monitorización en lugar de inventar cifras por adelantado.",
      "Si Premium no cubre el crecimiento, la primera respuesta serán límites de uso razonable más estrictos, anunciados aquí con al menos 30 días de antelación, y no funciones bloqueadas en la app de código abierto.",
    ],
    cta: "Seguir el trabajo en GitHub",
  },
  fr: {
    title: "Transparence : comment l’hébergement gratuit est payé — mitlist",
    description: "Comment mitlist compte garder l’hébergement officiel gratuit, ce qu’il coûte et quelles promesses ne changent pas.",
    eyebrow: "Les comptes au clair",
    heading: "La gratuité mérite un plan.",
    intro: "L’hébergement officiel est conçu pour rester modeste, lisible et peu coûteux à faire tourner. Cette page consigne publiquement les limites, l’infrastructure et le financement.",
    promisesTitle: "Ce qui ne change pas",
    promises: [
      "Le produit auto-hébergé complet reste gratuit et open source sous licence AGPL.",
      "Il n’y aura ni publicité ni vente des données du foyer.",
      "L’application officielle ne bridera pas volontairement l’auto-hébergement.",
      "L’export et la suppression du compte restent disponibles ; tes données ne sont pas un moyen de pression.",
      "Nos propres outils nous montrent des comptes et des chiffres, jamais le contenu de tes listes, dépenses ou notes. La politique de confidentialité dit exactement ce que nous voyons.",
    ],
    smallTitle: "Comment l’hébergement reste léger",
    small: [
      "Le service hébergé tourne sur une infrastructure que nous exploitons à Eygelshoven (Pays-Bas) et à Nuremberg (Allemagne). PostgreSQL est géré par nos soins et répliqué, Cloudflare se place devant le service et Cloudflare R2 stocke les pièces jointes avec notre configuration de localisation des données dans l’UE. Chaque foyer dispose de 1 Go de stockage de fichiers, avec des réservations de quota atomiques et le nettoyage des envois abandonnés.",
      "Les listes, les tickets et les recettes sont lus sur l’appareil lui-même, sur le téléphone comme dans le navigateur. Aucun service d’IA hébergé n’est appelé pour un scan.",
      "Des sauvegardes PostgreSQL chiffrées sont faites deux fois par jour. Une rétention glissante de 30 jours et une copie de récupération séparée pour les pièces jointes R2 font partie du travail de lancement de la bêta publique ; tant que ces mesures ne sont pas vérifiées, nous ne promettons ni restauration sans perte ni sauvegarde indépendante des pièces jointes.",
    ],
    services: "Autres services impliqués : Amazon SES à Francfort pour les e-mails transactionnels, Firebase pour les notifications push et l’attestation de l’application, Cloudflare Turnstile pour les comptes invités sur le Web, et une instance GlitchTip que nous gérons pour les rapports de plantage.",
    servicesLink: "La politique de confidentialité (en anglais) indique chacun d’eux et ce qu’il reçoit.",
    moneyTitle: "Comment fonctionne l’argent",
    money: [
      "Les foyers de quatre membres au plus utilisent l’hébergement officiel gratuitement. Les foyers de cinq personnes ou plus paient 3,99 € par mois ou 29,99 € par an pour Premium. Un abonnement couvre le foyer et ne débloque rien d’autre : pas de fonctions verrouillées, pas de publicité, pas de ventes additionnelles. Les abonnements Web passent par Polar ; les abonnements intégrés, par l’App Store et Google Play. Les taxes et le montant final sont affichés avant le paiement, et les prix des stores peuvent varier selon la région.",
      "Premium paie d’abord l’infrastructure. Une fois le service hébergé stabilisé, cette page publiera les totaux mensuels de calcul, de stockage, d’e-mail et de supervision, plutôt que d’inventer des chiffres à l’avance.",
      "Si Premium ne couvre pas la croissance, la première réponse sera des limites d’usage raisonnable plus strictes, annoncées ici au moins 30 jours à l’avance, et non des fonctions verrouillées dans l’application open source.",
    ],
    cta: "Suivre le travail sur GitHub",
  },
  nl: {
    title: "Transparantie: hoe gratis hosting betaald wordt — mitlist",
    description: "Hoe mitlist de officiële hosting gratis wil houden, wat die kost en welke beloften niet veranderen.",
    eyebrow: "Open kaart",
    heading: "Gratis vraagt om een plan.",
    intro: "De officiële hosting is bedoeld om bescheiden, begrijpelijk en goedkoop te blijven. Op deze pagina staan de limieten, de infrastructuur en de financiering openbaar.",
    promisesTitle: "Wat niet verandert",
    promises: [
      "Het complete zelf gehoste product blijft gratis en open source onder de AGPL.",
      "Er komen geen advertenties en we verkopen geen huishoudgegevens.",
      "De officiële app maakt zelf hosten niet opzettelijk lastiger.",
      "Exporteren en je account verwijderen blijven mogelijk; je gegevens zijn geen drukmiddel.",
      "Onze eigen hulpmiddelen tonen ons accounts en aantallen, nooit wat er in je lijsten, uitgaven of notities staat. Het privacybeleid zegt precies wat we zien.",
    ],
    smallTitle: "Hoe de hosting klein blijft",
    small: [
      "De gehoste dienst draait op infrastructuur die we beheren in Eygelshoven en in Neurenberg (Duitsland). PostgreSQL beheren we zelf en is gerepliceerd, Cloudflare staat voor de dienst en Cloudflare R2 bewaart bijlagen met onze instelling voor gegevensopslag in de EU. Elk huishouden heeft 1 GB bestandsopslag, met atomaire quotumreserveringen en opruiming van afgebroken uploads.",
      "Lijsten, bonnen en recepten worden op het apparaat zelf gelezen, op je telefoon en in de browser. Voor een scan wordt geen gehoste AI-dienst aangeroepen.",
      "Versleutelde PostgreSQL-back-ups worden twee keer per dag gemaakt. Een doorlopende bewaartermijn van 30 dagen en een aparte herstelkopie van de R2-bijlagen horen bij het werk voor de lancering van de openbare bèta; tot die maatregelen gecontroleerd zijn, beloven we geen herstel zonder gegevensverlies en geen onafhankelijke back-up van bijlagen.",
    ],
    services: "Andere diensten die meedoen: Amazon SES in Frankfurt voor transactionele e-mail, Firebase voor pushmeldingen en app-attestatie, Cloudflare Turnstile voor gastaccounts op het web, en een eigen GlitchTip voor crashrapporten.",
    servicesLink: "Het privacybeleid (in het Engels) noemt elke dienst en wat die ontvangt.",
    moneyTitle: "Hoe het geld werkt",
    money: [
      "Huishoudens met maximaal vier leden gebruiken de officiële hosting gratis. Huishoudens van vijf of meer personen betalen € 3,99 per maand of € 29,99 per jaar voor Premium. Eén abonnement dekt het huishouden en ontgrendelt verder niets: geen afgeschermde functies, geen advertenties, geen upsells. Webabonnementen lopen via Polar, in-app-abonnementen via de App Store en Google Play. Belastingen en het eindbedrag zie je vóór de betaling, en prijzen in de stores kunnen per regio verschillen.",
      "Premium betaalt eerst de infrastructuur. Zodra de gehoste dienst stabiel draait, publiceert deze pagina de maandelijkse totalen voor rekenkracht, opslag, e-mail en monitoring, in plaats van vooraf cijfers te verzinnen.",
      "Als Premium de groei niet dekt, zijn strengere fair-use-limieten het eerste antwoord, hier minstens 30 dagen vooraf aangekondigd, en geen afgeschermde functies in de opensource-app.",
    ],
    cta: "Volg het werk op GitHub",
  },
};
