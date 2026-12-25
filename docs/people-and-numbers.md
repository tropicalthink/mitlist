# People and numbers

How the team behind the hosted service sees who uses mitlist. It happens in Staffroom, the studio's own back office, and never in the app or on the website: mitlist has no admin. A server you run yourself has all of it off and never asks for it.

There are two halves, switched on separately.

- **Numbers**: once a day the server posts counts of the day before to Staffroom: new accounts and guests, who came back, households, platforms, storage, likely spam. Counts only.
- **People**: Staffroom asks this server about accounts while somebody looks. It keeps nothing. This server writes down who looked at or did what, to whom and why.

What is never in either: names of lists, items, expenses, notes, recipes, chores, households or people, amounts of money, photos, messages, tokens, network addresses.

## Settings

| Setting | What it does |
| --- | --- |
| `STAFFROOM_PUBLIC_KEY` | Opens `POST /api/v1/people/*` to requests signed with the private half. Empty: those addresses answer 404. Several keys, separated by commas, while one replaces another. Not a secret. Needs `PUBLIC_API_URL` |
| `STAFFROOM_URL` | Where the counts go, for example `https://staffroom.example` |
| `STAFFROOM_METRICS_KEY` | The numbers key of this app in Staffroom (begins with `srv_`). A secret. Set both or neither |

Both servers get the same values.

## Switching it on

1. Deploy Staffroom first, with its migrations 0084 and 0085. An older one refuses the numbers key.
2. Deploy this server with migration 000150. Nothing changes yet.
3. **Numbers.** In Staffroom open **Apps**, press **Numbers key** beside mitlist and copy the key; it is shown once. Set `STAFFROOM_URL` and `STAFFROOM_METRICS_KEY` and restart. Within the hour (at minute 17) the last 24 days arrive and mitlist appears in Staffroom's menu.
4. Publish the website: its privacy pages say what the team can see.
5. **People.** In Staffroom's `apps/api` run `pnpm people:keygen`. It makes the key pair on your computer, hands the private half straight to the Worker as a secret and never prints it. What it prints is the line `STAFFROOM_PUBLIC_KEY=…`: set it here and restart.
6. In Staffroom set `PEOPLE_SOURCES` (its `docs/guide.md`, under People) and open **People**.

**Shut the door at once:** empty `STAFFROOM_PUBLIC_KEY` and restart. **New key:** run `pnpm people:keygen` again, set the new line here beside the old one with a comma between them, and remove the old one once the page works.

## The door

Every request is signed (Ed25519) over the server's name, method, path, query, time, a one-time number, who asks, and the body's hash. `contracts/people-door.json` holds examples both sides test against. A request more than a minute off the clock is refused, and so is one seen before, on either server: the one-time numbers are in the database. Sessions, guests and integration credentials open nothing here. Pages hold 25 people and go 20 deep, and each person in Staffroom has a limit per minute and per day, so nobody downloads everybody.

If Staffroom says the key is not accepted and the key is right, look at the clocks and at `PUBLIC_API_URL`.

## What we say about somebody

Every rule is in `backend/internal/people/verdict.go`, and nothing in the server acts on a verdict. It says "too early to tell" for the first days, and many accounts at once are never enough for "spam". A label set by hand wins, is deleted with the account and is in the person's data export, like the times and reasons somebody looked (not the colleague's name).

Not known, and so not shown: the app's version, and whether somebody comes from an app store's review team. mitlist does not store either.

## The four actions

Send the sign-up code again, sign out everywhere, switch an account off and on, delete the account. Each is read out first with its consequences and needs a second request with a reason. Deleting runs the same code as the button in the app. Someone switched off is told that the account is no longer active when they sign in.

## Counts of emails, pushes and refused guests

They come from the table `daily_counts`. While that table does not exist, those numbers are left out.

## Try it with made-up people

Use an empty database of its own: this fills whatever it is pointed at.

```bash
cd backend
MITLIST_PEOPLE_DEMO='postgres://…/people_demo?sslmode=disable' MITLIST_PEOPLE=4000 \
  go test ./internal/people -run TestSeedDemo -count=1
```

Then start the server on that database, and Staffroom beside it with `pnpm people:keygen --file .dev.vars`.
