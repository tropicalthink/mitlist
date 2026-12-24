<p align="center">
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/hero-dark.webp"><img src="docs/readme/hero-light.webp" width="100%" alt="mitlist: one shared place for the life you manage together. Two phones show a shared shopping list and what everyone owes."></picture>
</p>

<p align="center">
For flatmates, couples and families. Open source, and yours to host.
</p>

<p align="center">
<b><a href="https://app.mitlist.me">Open mitlist</a></b>
&nbsp;·&nbsp; <a href="https://play.google.com/store/apps/details?id=me.mitlist">Google Play</a>
&nbsp;·&nbsp; <a href="https://testflight.apple.com/join/dy8Gm4Fj">iPhone beta</a>
&nbsp;·&nbsp; <a href="#run-it-yourself">Run it yourself</a>
&nbsp;·&nbsp; <a href="https://mitlist.me">Website</a>
</p>

<br>

## It works things out by itself

The small jobs nobody wants are done before anyone has to ask.

<table>
<tr>
<td width="33%" valign="top" align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/list-before-dark.webp"><img src="docs/readme/list-before-light.webp" width="250" alt="A shopping list with “oat milk” typed in the add line and suggestions below it."></picture><p align="left"><b>Start typing. It knows what you mean.</b><br>Type “oat milk” and mitlist suggests it, in five languages. It learns the words your household uses.</p></td>
<td width="33%" valign="top" align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/money-receipt-dark.webp"><img src="docs/readme/money-receipt-light.webp" width="250" alt="A new expense filled in from a photographed receipt: store, amount, category, split, date and items."></picture><p align="left"><b>Snap the receipt. The expense fills itself in.</b><br>Store, total, date and items are read on your device. Handwritten lists and recipes work too.</p></td>
<td width="33%" valign="top" align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/chores-after-dark.webp"><img src="docs/readme/chores-after-light.webp" width="250" alt="A chore ticked off and its next turn given to the next person."></picture><p align="left"><b>Tick a chore. The turn moves on.</b><br>Rotating chores pass to whoever is next, so the work stays fair without a rota on the fridge.</p></td>
</tr>
</table>

## The everyday things, finally connected

<table>
<tr>
<td width="33%" valign="top" align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/meals-dark.webp"><img src="docs/readme/meals-light.webp" width="250" alt="The week’s meal plan with a button that builds the shopping list."></picture><p align="left"><b>Plan dinner. Build the list.</b><br>Put recipes on the meal plan and send their ingredients straight to the shopping list.</p></td>
<td width="33%" valign="top" align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/home-dark.webp"><img src="docs/readme/home-light.webp" width="250" alt="The Home screen: what needs you, the pinwall and recent activity."></picture><p align="left"><b>It opens on what needs you.</b><br>Your turn on a chore, tonight’s dinner, the notes on the pinwall and what everyone has done lately.</p></td>
<td width="33%" valign="top" align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/calendar-dark.webp"><img src="docs/readme/calendar-light.webp" width="250" alt="A week in the household calendar with meals, chores and an expense."></picture><p align="left"><b>See the week as a household.</b><br>Meals, chores, expenses and reminders meet in the same calendar.</p></td>
</tr>
</table>

- **Lists.** Shop together live, see who is at the store, and turn the trip into a shared expense.
- **Money.** Split equally, by shares, percentages, exact amounts or item by item, in any currency. Bills can repeat, and a payment counts once the other person confirms it.
- **Chores.** Set the work once and rotate it. Turns pass on by themselves while someone is away.
- **Meals.** Save recipes from a link or a photo, plan the week, and cook step by step with timers.
- **Pinwall.** Notes, photos and reminders where everyone can find them.
- **Everywhere.** Android, iPhone and the web, with home screen widgets and a [Home Assistant integration](home_assistant/README.md). In English, German, Spanish, French and Dutch.

## It runs on your terms

- **Photos are read on your device.** The scanner is about 7 MB of models that run on the phone or in the browser. No photo is sent away to be read.
- **It works without a connection.** Lists, chores and expenses open from your device, and your changes go out when you are back.
- **No ads, no data sale.** Usage statistics stay off until you turn them on. [What happens to your data](PRIVACY.md)
- **No cut-down edition.** This repository is the whole product, under the AGPL.

## Run it yourself

The whole app on your own computer: everything free, forever, for any number of people. A Raspberry Pi 4, a NAS or an old laptop will do.

```sh
curl -fsSL https://mitlist.me/install.sh | sh
```

It asks one question, how your household will open mitlist, and ends with an address. After that, three commands look after it:

```sh
./mitlist doctor     # says what is wrong and how to fix it
./mitlist update     # backs up first, and goes back if the new version fails
./mitlist backup     # one is made every night anyway
```

Underneath is [one short compose file](selfhost/compose.yaml) with one required setting. The [self-hosting guide](docs/SELF_HOSTING.md) covers https, your own proxy, a NAS, email and moving machines.

## Or let us run it

Every feature is included, for everyone. On our servers it is free for households of up to four people, in the phone apps and at [app.mitlist.me](https://app.mitlist.me). A larger household needs one Premium subscription for everybody in it: €3.99 a month or €29.99 a year. [That pays for the servers](https://mitlist.me/transparency/).

## What it doesn't do

mitlist has no bank import, pantry stock, barcode lookup or chat. If one of those is what you need most, [Actual Budget](https://actualbudget.org) is better at bank accounts and [Grocy](https://grocy.info) at keeping stock.

## Work on it

| Folder | What is in it |
| --- | --- |
| [`frontend/`](frontend) | The app for phones and the web: Flutter, Riverpod, a local SQLite database |
| [`backend/`](backend) | The server: Go and PostgreSQL |
| [`selfhost/`](selfhost) | The installer, the compose file and the `mitlist` command |
| [`intelligence/`](intelligence) | How the grocery words and their 1 MB model are made |
| [`home_assistant/`](home_assistant) | The Home Assistant integration |
| [`landing/`](landing) | [mitlist.me](https://mitlist.me) |

You need Docker and Flutter 3.44 or newer.

```sh
docker compose --profile dev up      # the database and the server, on port 8000

cd frontend                          # the app, in a second terminal
flutter pub get
flutter run
```

[AGENTS.md](AGENTS.md) explains how everything fits together, for people as much as for coding agents. [Build settings](docs/build-configuration.md) are listed separately.

## Talk to us

Ideas and bugs go on the [feedback board](https://feedback.mitlist.me) or in an issue here. Please report security problems to [security@mitlist.me](mailto:security@mitlist.me), not in public.

## License

[AGPL-3.0](LICENSE). Use it, change it and host it. If you offer a changed version to others, share your changes too.
