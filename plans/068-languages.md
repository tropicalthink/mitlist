# 068 Five languages, natively, plus accessibility

Branch `feat/068-languages` (from a2f1d41eb). Goal: a German, French, Spanish or
Dutch household never sees English or a foreign format anywhere in mitlist, every
sentence reads as if a native speaker wrote it in the app's calm voice, and the
main screens work with a screen reader and at 200 % text.

Owner of locale formatting app-wide (handed over by the website agent, Heed T-29
M-59). Grocery matching and aisle names stay with the lists agent.

## Teardown: how the leading household apps handle language

Researched Splitwise, Tricount, Settle Up, Bring!, AnyList, Cozi, Flatastic,
Todoist, Sweepy (store listings, help centres, feedback forums, one a11y audit).

| Household job | Best competitor today | Typical complaint | mitlist today (measured in code) | Gap |
|---|---|---|---|---|
| Amounts in my format | Tricount/Settle Up: a main currency per group | Splitwise reads "83,56" as 8356; "PLN2.69"; 2 decimals forced | Money screens format by locale; list prices "€3.00" in German (`list_item_line.dart`), amounts "1.5", prefills "18.02", chore intervals "3 d"/"2 wk", storage "1.5 GB", ratings "4.5" | 14 display sites |
| Notifications in my language when the app is closed | nobody; Splitwise sends the sender's language and called it an infrastructure limit | language "doesn't always update" | in the app: rendered from `copy` in the reader's language; on a locked phone: the server's English title/body (FCM `notification` block) | 16 of 16 templates English on the lock screen |
| Emails in my language | not documented anywhere | - | onboarding tips localized; verification code and password reset English only; notification emails English | 2 auth emails + notification emails |
| Errors in my language | - | - | server messages shown verbatim (`friendlyErrorMessage` prefers `serverMessage`): ~250 English strings; failed sync ops store an English sentence | every server refusal |
| App fully translated | Tricount 37 languages, AI-translated, "a helpful reference"; Settle Up community 84-97 % | machine-translated tone, typos | 2110 keys, 0 missing in de/fr/es/nl; quality unreviewed | review |
| Screen reader can do the job | Bring! audit 2023: "insufficient", 0/5 mobile operability | unlabeled switches, no feedback | `test/support/a11y.dart` guideline helper used by 4 tests | main screens unaudited |
| Large text doesn't break layout | nobody documents Dynamic Type | Cozi "tiny" text | German 360 dp at 200 % checked on 4 screens | main screens unaudited |
| Plurals and grammar | no evidence anywhere | - | ICU plurals in arb; some sentences built by hand | sweep |

None of the 8 App Store listings fills in Apple's accessibility labels (measured).

**Unfair advantages.** One connected system: one formatter and one parser for every
amount (lists, money, receipts, meals, widgets); notifications, emails and feed
lines rendered per reader from structured events (never the sender's language);
the same canonical grocery ids carry names in every catalog language.

## Targets and baseline (measured at a2f1d41eb)

| # | Target | Baseline | Goal | Now |
|---|---|---|---|---|
| T1 | Push templates a locked phone shows in the reader's language | 0 / 16 | 16 / 16, 5 languages | - |
| T2 | Server emails in the reader's language (verification, reset, notification) | onboarding only | all | - |
| T3 | Number/date display sites not following the app language | 14 | 0, structure test | - |
| T4 | Hard-coded English UI strings in lib (structure scanner) | tbd | 0, structure test | - |
| T5 | Server refusals shown in English to a non-English reader | ~250 messages | 0 | - |
| T6 | English or foreign formats on main screens rendered in de/fr/es/nl | tbd | 0, render test | - |
| T7 | Main screens at German 360 dp 200 %: overflows / tap target / label failures | tbd | 0 | - |
| T8 | Keys reviewed for naturalness per language | 0 | 2110 x 4 | - |

## Glossary (one word per concept)

Reviewed against every value in the five ARB files (en is the source). Each language has one word per concept; the reviewers' rewrites (de 284, fr 264, es 332, nl 366 values) apply it everywhere, server-sent texts included. A new key follows this table; a word not here is checked against the nearest concept first.

### German: du

| Concept | Word | Replaced |
|---|---|---|
| household | Haushalt | Gruppe |
| member / housemate | Mitglied (member count, roles); Mitbewohner (housemates, flatmates) | jeder in deiner Gruppe, Mitköche |
| list | Liste |  |
| list item | Eintrag | Artikel (list items, trip, scan review, widget, cost summary, shortcut) |
| shopping trip | Einkauf (verb Einkaufen) | Einkaufstour, Tour |
| expense | Ausgabe | Kosten (where an expense was meant) |
| balance | Saldo / Salden | Kontostand, Kassenbuch |
| settle up / settlement | ausgleichen / Ausgleich; record = eintragen | begleichen, Abrechnung, aufzeichnen, erfassen (settlement), stornieren |
| owe / lent / owed | Du schuldest / Du hast ausgelegt / Du bekommst | Du schuldest Geld, Dir steht Geld zu |
| split | aufteilen / Aufteilung / Anteil | Aufteilungsmodus |
| chore | Aufgabe | Hausarbeit (as chore name), Aufgaben (for to-do tasks, now To-dos/Dinge) |
| subtask | Teilaufgabe | Unteraufgabe |
| supplies | Material / Materialien | Bedarf, Bedarfe |
| turn / rotation | dran sein, Runde; reihum | Turnus, rotieren, Durchgang |
| meal plan | Essensplan |  |
| recipe | Rezept |  |
| pinwall / note | Pinnwand / Notiz | Pinwall, Board, Post, Beitrag, posten |
| calendar / busy | Kalender; belegt (share choice), beschäftigt (status) | nur beschäftigt (share choice) |
| reminder | Erinnerung; Listenerinnerung | Listen-Erinnerung |
| invite | Einladung / einladen / Einladungscode | Haushaltseinladungs-QR |
| guest | Gast / Gastkonto |  |
| sync / offline | synchronisieren / Synchronisierung; Sync- in short compounds; offline | Synchronisiere… (subjectless first person) |
| undo / redo | Rückgängig / Wiederholen; zurücknehmen in prose |  |
| receipt | Beleg | Kassenbon, Bon |
| scan | scannen / Scan; fotografieren for photo capture |  |
| widget | Widget; Startbildschirm (Android), Home-Bildschirm (iOS steps) |  |
| notification | Benachrichtigung |  |
| premium / supporter | Premium; Unterstützer, Unterstützer-Paket |  |
| feature board | Ideensammlung | Feature-Board, Board |
| phone | Handy | Telefon |
| brand | mitlist (lowercase) | Mitlist |

### French: tu (informal, singular). Gender-neutral phrasing for anything describing the reader.

| Concept | Word | Replaced |
|---|---|---|
| household | foyer | groupe |
| housemate / flatmate | colocs (in running text); membres du foyer where formal | colocataires |
| list item | élément (any list); article only in shopping-only contexts (trip, receipt, scan, missing ingredients) | article (generic list contexts) |
| to-do list | liste de choses à faire / À faire | liste de tâches, Tâches (collided with chores) |
| shopping trip | les courses | sorties |
| expense | dépense | frais, facture |
| balance | solde | balance, balance ouverte |
| settle up / settlement | régler / règlement | équilibrer, remboursement |
| owe / is owed / lent | doit / doit recevoir / a avancé | a une créance sur |
| split | partager / partage / parts | diviser |
| chore | tâche | corvée |
| turn / rotation | tour / roulement |  |
| meal plan | menu (de la semaine) | plan de repas |
| recipe / cookbook | recette / livre de recettes (livre when tight) |  |
| pinwall / note | tableau / note | Pinwall, pinwall, mur, publication |
| calendar | calendrier (the app's); agenda (a person's own external calendar) |  |
| reminder | rappel |  |
| invite / guest | invitation / invité | invité·e (person-addressed forms rephrased) |
| sync / offline | synchronisation / hors ligne |  |
| undo / redo | annuler / rétablir |  |
| receipt | ticket | reçu |
| scan | scanner |  |
| widget | widget |  |
| notification | notification | alertes |
| premium / supporter | Premium (capitalised product name) / soutien, pack soutien | premium (lowercase) |
| email | e-mail | Email |
| optional | facultatif | optionnel |
| tap | appuie (iOS step-by-step text keeps touche, matching iOS) | touche |
| You tab | Moi | Toi |
| brand | mitlist (lowercase) | Mitlist |

### Spanish: tú (informal singular; Spain Spanish)

| Concept | Word | Replaced |
|---|---|---|
| household | hogar | casa (as the entity: billing/premium copy), grupo |
| housemate/member | miembro (counts, settings); «los demás», «tu gente», «quienes viven contigo» in prose | compañeros |
| list | lista |  |
| shopping list | lista de la compra | lista de compras, listas de compra |
| item | artículo | elemento |
| shopping trip | la compra / «Ir a comprar» (title stays «De compras») | viaje de compras, viaje, Iniciar compra |
| expense | gasto |  |
| balance | saldo |  |
| settle up | saldar (cuentas) |  |
| settlement (a recorded payment) | pago | liquidación, liquidaciones |
| owe/lent | debes / te deben / prestaste |  |
| split | repartir / reparto | dividir, dividido, divídelo, repartos |
| all square | estar en paz | En paz, En total, en paz |
| chore | tarea |  |
| chore supplies | productos | suministros (clashed with the Utilities expense category) |
| due (chore) | toca (hoy / pronto / mañana) | vence, Para hoy, Tarea próxima |
| open (not done) | pendiente | abiertas |
| turn | turno; «te toca», «le toca a {name}» | Te toca a ti, Turno de {name} |
| rotation | por turnos / los turnos se reparten | Un turno se reparte |
| skip | saltar | omitir, omitida |
| meal plan | plan de comidas |  |
| recipe / cookbook | receta / recetario | libros de cocina |
| pinwall | tablón | Pinwall, pinwall, panel de pinwall, tablero (for the pinwall) |
| pinwall post | nota | publicación |
| calendar | calendario |  |
| reminder | recordatorio |  |
| invite | invitación / invitar |  |
| guest | invitado (cuenta de invitado) |  |
| sync / offline | sincronizar / sin conexión | cambios fallidos |
| undo | deshacer |  |
| receipt | tique | recibo, ticket |
| scan | escanear; take a photo = hacer una foto | tomar una foto, fotografiar |
| widget | widget |  |
| notification | notificación | avisos (in the preferences title) |
| premium | premium (lowercase in prose, as in English) |  |
| supporter | apoyar a mitlist / pack de apoyo | Apoyo (badge), Apoyar mitlist |
| phone | teléfono | móvil |
| add | añadir | agregar |
| error toasts | No se pudo… | Error al… |
| example abbreviation | p. ej. | ej. |

### Dutch: je (informal singular; jij/jouw for emphasis)

| Concept | Word | Replaced |
|---|---|---|
| household | huishouden | huis (as the household unit, kept for "in huis"/"het hele huis" phrasing) |
| housemate / member | huisgenoot (person you live with), lid / leden (membership, counts) |  |
| list | lijst |  |
| to-do list | takenlijst | te-doenlijst |
| item | item | artikel, artikelen |
| shopping trip | boodschappen doen | tocht, uitjes, Boodschappen starten |
| expense | uitgave |  |
| balance | saldo / saldi | grootboek |
| settle up / settlement | verrekenen / verrekening / verrekend | vereffenen, vereffening, vereffend, afrekenen (settle up); checkout is now betalen |
| owe / owed / lent | … schuldig (with an amount), moet nog betalen / krijgt nog (labels without amount), voorgeschoten (lent) | is verschuldigd, Je moet, Je bent schuldig (as bare label) |
| split | verdelen / verdeling | splitsen, splitsingen, gedeeld (split how) |
| chore | klusje / klusjes | klus, klussen, taak, taken (when meaning a chore) |
| turn / rotation | beurt, om de beurt, rouleren |  |
| overdue | te laat | achterstallig |
| meal plan | maaltijdplanning | maaltijdplan |
| recipe | recept |  |
| pinwall / note | prikbord / notitie, opprikken | pinwall, Pinwall-bord, bord, bericht, vastpinnen |
| calendar | agenda (Agenda view mode becomes Planning, as in Google Agenda) | kalender |
| reminder | herinnering |  |
| invite / join | uitnodiging; lid worden | deelnemen |
| guest | gast |  |
| sync / offline | synchroniseren / synchronisatie, offline | Sync-status, sync-balk |
| undo / redo | ongedaan maken / opnieuw uitvoeren | opnieuw (redo), opnieuw gedaan |
| receipt | bon | kassabon |
| scan | scannen |  |
| widget | widget |  |
| notification | melding | notificatie, Notificatie-inbox, Push-notificaties |
| premium / supporter | Premium, premium (as English), supporter, supporterspakket |  |
| sign in / sign up | inloggen / registreren | aanmelden, aangemeld |
| discard | weggooien | negeren (meant ignore) |
| Home tab | Start (nav and app bar), startscherm in prose | Home |
| remember me | Ingelogd blijven | Onthoud mij |
| e.g. | bijv. | bv. |
| brand | mitlist (lowercase) | Mitlist |

## Scoreboard

Measured on ada (mb-run, slot-held), base a2f1d41eb vs feat/068-languages.

| Target | Before | After | Proof |
|---|---|---|---|
| T1 Pushes and emails in the reader's language | 0/16 push templates on a locked phone | Done on fix/060-real-bugs (notifcopy); a shared contract (28 cases, Go and Dart) on feat/068-server-contract | contracts/notification-copy/vectors_v1.json |
| T2 English leaks on 9 main screens x de/fr/es/nl | 7 failing (Home seed-date false positive, nl Recipes, overflow) | 36/36 screens, 0 leaks | test/l10n/every_screen_in_every_language_test.dart |
| T3 Number, money, date and size display sites | 14 hand-formatted sites | 0 outside the allowlist (recipe quantities wait for feat/064-meals) | test/structure/locale_formats_test.dart, format_number_test, list_item_line_locale_test |
| T4 English sentences written into the UI | 1 real (conflict sheet), 11 scanner hints, sample data, share titles, meal list name, recipe note | 0; brand names only | test/structure/no_english_ui_literals_test.dart (fails on the base conflict sheet) |
| T5 Server refusals shown verbatim | about 250 English messages reach the reader | 17 known refusals translated; any other shows the status meaning outside English; stored sync errors translated at display | friendly_error_languages_test |
| T6 German 200 % at 360 dp, 9 screens | Shopping trip overflowed 160 px | 0 overflows, 0 small targets, 0 unlabelled | same audit test |
| T7 Long household names in Home's top bar | "Zuhause von Ada" cut at 360 dp (6/6 cases fail) | wraps between words, bar grows, never cuts a word (6/6 pass) | test/screens/home/hub_title_fits_test.dart |
| T8 Translation review | 0 keys reviewed | every key reviewed; 284 de, 264 fr, 332 es, 366 nl values rewritten to the glossary | glossary above |
| Lists of names | "A, B, C" in every language | "A, B und C", "Ana e Inés" | join_names_test |

Full suite: 2,334 passed, 2 skipped; flutter analyze clean; dart format applied.

## Calls for the user

1. The You tab is now "Profil" (de), "Perfil" (es), "Profiel" (nl), "Moi" (fr), since "Du"/"Tú"/"Jij" read as a pronoun, not a place. One value each in the arb files to undo.
2. Spanish is Spain Spanish with tú (no vosotros). A Latin American variant would be a new es_419 file, not a change here.
3. fix/060-real-bugs generates its notification catalog from the arb files; after both land, regenerate it so pushes use the reviewed wording (its drift test will say so).
