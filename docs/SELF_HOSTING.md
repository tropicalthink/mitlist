# Run mitlist yourself

The whole app on your own machine, for as many people as you like.

You need 64-bit Linux (Debian, Ubuntu, Raspberry Pi OS and the like; Intel/AMD or ARM) on a computer that stays on, with 1 GB of memory and 2 GB of free disk. A Raspberry Pi 4 or 5, an old laptop, a NAS or a small rented server will do. Not Windows or Mac yet.

## Install

On that machine:

```bash
curl -fsSL https://mitlist.me/install.sh | sh
```

It offers to install Docker if it is missing, asks one question (how your
household will open mitlist; press Enter for "in a browser at home"), and ends
with an address.

1. Open the address and make your account. The first account is the owner's;
   after it, only people someone invited get in.
2. Invite the others from your household. In a browser the link is enough: they
   type a name and they are in.
3. For the phone app: in the browser, **You → About and support → mitlist on
   your phone** shows a code. Scan it with the phone. This needs an
   `https://` address, see [below](#which-address-should-i-choose).

Everything lives in the folder `mitlist`, with one helper. `./mitlist help`
lists what it can do; these are the three to remember:

```bash
./mitlist doctor     # looks at everything and says what to fix, and how
./mitlist update     # newest version; goes back by itself if that fails
./mitlist backup     # a backup now (one is made every night anyway)
```

The same check is in the app, for the owner's account alone: **You → About and
support → Server**.

## Questions

### Which address should I choose?

The installer asks this. You can change your mind at any time.

| | You need | Phone app | From outside your home |
| --- | --- | --- | --- |
| **1. At home, in a browser** | nothing | no | no |
| **2. Tailscale** | a free Tailscale account, and its app on each phone | yes | yes |
| **3. Your domain** | a domain pointing at the machine, ports 80 and 443 open | yes | yes |
| **4. Your domain, own proxy or tunnel** | something that already makes https | yes | yes |

No idea? Take 1 to look around, then 2: it opens nothing to the internet. For
2, HTTPS certificates must be on in Tailscale (admin console, DNS); the
installer tells you if they are not. A Cloudflare Tunnel is 4: point it at
`http://localhost:8080`.

### What does not work without https?

Browsers and the phone systems decide this, not mitlist. On an `http://`
address everything in the browser works except installing it as an app,
opening it without a connection, its notifications and scanning codes with the
camera, and the phone app does not connect.

### How do I change the address later?

```bash
./mitlist address https://mitlist.example.com
```

For a certificate made by this machine (3), first add `COMPOSE_PROFILES=https`
to `.env`. Phones that used the old address scan the code again. People sign in
again at the new one; nothing is lost.

### How do I use my own proxy?

Send your domain to `http://<this machine>:8080`: one address, no special
paths. It must not hold back answers, or changes by others arrive late. Caddy
needs only `reverse_proxy 127.0.0.1:8080`; for nginx:

```nginx
location / {
    proxy_pass http://127.0.0.1:8080;
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_buffering off;
    proxy_read_timeout 1h;
    client_max_body_size 32m;
}
```

With an https address the installer lets only this machine reach port 8080.
For a proxy on another machine or in a container set `MITLIST_BIND=0.0.0.0` and
add the proxy's address: `TRUSTED_PROXIES=127.0.0.0/8,::1/128,own-networks,<its address>`.
Then `./mitlist start`.

### How do I run it on a NAS, in Portainer, or with only a compose file?

One file and one setting:
[compose.yaml](https://github.com/tropicalthink/mitlist/releases/latest/download/compose.yaml)
and, in a file named `.env` beside it (or your tool's "environment" box), the
address people will type:

```dotenv
MITLIST_URL=http://192.168.1.20:8080
```

Then `docker compose up -d`, or your tool's Start button. No secrets to make:
the server makes its own keys. Portainer writes the settings to `stack.env`, so
add `MITLIST_ENV_FILE=stack.env` there. Backups land in a `backups` folder beside
the file.

Without the helper, the same things are:

| | |
| --- | --- |
| `./mitlist doctor` | `docker compose exec mitlist mitlist doctor` |
| `./mitlist backup` | `docker compose exec mitlist mitlist backup` |
| `./mitlist update` | `docker compose pull && docker compose up -d` (backs up first, but does not go back by itself) |

### How do phones get notifications?

The store apps accept notifications only through the project's own Apple and
Google accounts, so your server hands them to a relay the project runs. It is
off until you say so in `.env`, then `./mitlist start`:

```dotenv
PUSH_RELAY_URL=https://push.mitlist.me
```

The relay sees each phone's push token, its language and when something was
sent, never the text, the household or a name. Because of that a phone shows
"New activity in your household" and the app shows what it was. Browser
notifications need no relay, only https.

### How do I update?

```bash
./mitlist update
```

It downloads the newest version, backs up before the database changes, and
checks that the new version runs. If it does not, it puts the old version and
the database back and says why. Skipping versions is fine. `./mitlist update
1.4.0` takes one version and stays there.

An older version cannot read a newer database, so going back means putting back
the backup made before the update. Update the server before or soon after the
phones; if one is too old for the other, the app says which.

### Where are my backups, and how do I put one back?

In `mitlist/backups`: one file each, with the database, the photos and the
server's keys. The newest seven nightly ones are kept (`BACKUP_KEEP` in `.env`).
Copy the folder to another machine now and then: a backup on the same disk dies
with it. Anyone who has the file can read all of it.

```bash
./mitlist restore                # the newest
./mitlist restore <file>         # this one
```

It asks first, and backs up what is there now. With an external database or S3
photos, see [Every other setting](#every-other-setting).

### How do I move to another machine?

1. Old machine: `./mitlist backup`, then `./mitlist stop`.
2. New machine: install as above, with the same address if it stays the same.
3. Copy the backup over and run `./mitlist restore <file>`.

Accounts, photos and settings inside the app come along, and so do the keys, so
with the same address nobody has to sign in again. What you wrote into `.env`
yourself (email, for example) you copy yourself.

### Can I move my household from app.mitlist.me, or to it?

Not yet, in either direction. You can take your data out (You → Your data), but
nothing reads it back in. Start fresh on your own server and type in what is
still open: usually one shopping list, the chores and what people owe.

### Who can sign up?

After the first account, only people with an invite; they can start with just a
name and add an email later. To change that, put one of these in `.env` and run
`./mitlist start`:

```dotenv
SIGNUP_MODE=open              # anyone who can reach the address
SIGNUP_MODE=closed            # nobody new
GUEST_AUTH_ENABLED=false      # people you invite need an email and password
```

### Someone forgot their password

```bash
./mitlist reset-password person@example.com
```

prints a new one. With email set up they can do it themselves.

### Do I need email?

No. With it, people can reset their own password, prove their address and get
invites and reminders by mail. Any mail account that allows SMTP works:

```dotenv
SMTP_HOST=smtp.example.com
SMTP_PORT=587
SMTP_USERNAME=mitlist@example.com
SMTP_PASSWORD=...
SMTP_TLS=starttls
MAIL_FROM_EMAIL=mitlist@example.com
```

(`SMTP_TLS=tls` for port 465.) Then `./mitlist start` and
`./mitlist test-mail you@example.com`, which says what the mail server answered.

### Something is wrong

`./mitlist doctor` first: it looks at the address, https, live updates, the
clock, the disk, the database, backups, email, notifications and the version,
and gives the one step for each thing that needs it. If the server does not
start, `./mitlist start` prints the setting at fault and how to fix it.

- **The phone app cannot connect.** Open the address with `/healthz` behind it
  in the phone's browser. It should say `ok` with no certificate warning; the
  app does not accept a certificate you signed yourself.
- **It works at home but not outside.** That is choice 1 or a closed port: see
  [Which address](#which-address-should-i-choose).
- **I changed `POSTGRES_PASSWORD` and now it does not start.** The database
  keeps the password it was made with. Put the old one back.

- **The disk is filling up.** With email set up, the owner gets a mail when less
  than 2 GB are free, and another when it is well again (the same for a backup
  that failed or anything else that stopped working). Old versions of the image
  are the first to go: `docker image ls` shows them, and `./mitlist update`
  keeps only one to go back to. Then old files in `backups`, once they are copied
  somewhere else. Below 300 MB the server takes no new photos and makes no
  backups, so the last room is the database's. If it does fill up, nobody can
  save anything, the phones keep what people do, and all of it goes through by
  itself within a minute or so of there being room again.
- **Email or notifications stopped.** The server page in the app (You > Server)
  and `./mitlist doctor` say what is down, since when and why, for instance a
  password the mail server no longer takes. Fix the setting and run
  `./mitlist start`; it notices by itself within minutes that it works again,
  and codes that people still wait for go out then.

### What does it send out?

Once a day it asks the image registry which versions exist, without saying who
asks or which version you run (`UPDATE_CHECK=false` turns that off). It asks a
web address only when someone imports a recipe or connects a calendar, and the
push relay only if you turned it on. No usage data, no error reports.

### Every other setting

All optional, all in `.env`, applied with `./mitlist start`.
[backend/.env.example](../backend/.env.example) describes each.

| What | How |
| --- | --- |
| Someone else than the first account sees the server page | `SERVER_OWNER_EMAIL=person@example.com`; `SERVER_STATUS=false` hides it |
| Backups | `BACKUP_KEEP=30`, `BACKUP_DAILY=false` |
| Recipes from sites that block servers | `COMPOSE_PROFILES=scraper` (with a certificate: `https,scraper`) and `SCRAPER_FLARESOLVER_URL=http://flaresolverr:8191`; about 500 MB more memory |
| Recipes from YouTube descriptions | `YOUTUBE_API_KEY` (free, Google Cloud console) |
| Exchange rates filled in | `FX_RATE_API_URL=https://api.frankfurter.dev/v1` |
| Sign in with Google or Apple | your own developer credentials |
| Photos in S3 instead of on disk | `S3_BUCKET_NAME`, `S3_ENDPOINT_URL`, `AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`. Phones must reach that address. These photos are not in the backups |
| Another PostgreSQL (16) | `DATABASE_URL`. Backups include it |
| Browsers do not keep the app for when there is no connection | `MITLIST_WEB_OFFLINE=off`; those that have it drop it on their next visit |
| The web app draws wrong in some browser | `MITLIST_WEB_ENGINE=canvaskit` until it is fixed: Flutter's own drawing engine instead of the app's small one, 1.5 MB more on a first visit |
| Another site of yours shows the app inside a page (a dashboard) | `MITLIST_FRAME_ANCESTORS='self' https://dashboard.example.com`; without it only the app's own address may |
| Browsers keep to https once they came over it | `MITLIST_HSTS=max-age=15552000`. It holds for every port of the name, so not while another service runs on plain http under the same one |
| Limits for guests and spoken invite codes | `GUEST_*` and `INVITE_CODE_*` |
| Old guest-only households deleted | `ABANDONED_HOUSEHOLD_CLEANUP=delete` |
| Error reports to your own Sentry or GlitchTip | `SENTRY_DSN`; also one report when something outside stops working and one when it is back |
| Your monitoring asks whether all is well | `ADMIN_USER` and `ADMIN_PASS`, then `GET /internal/outages` with them: 200, or 503 with what is down. Closed to everyone while they are empty. Not on the web address: ask from a container on the same Docker network, `http://mitlist:8000/internal/outages` |
| The image from Docker Hub | `MITLIST_IMAGE=tropicalthink/mitlist`: the same image as the default on `ghcr.io` |
| Your own images | `MITLIST_IMAGE` and `MITLIST_TAG`; [release-images.yml](../.github/workflows/release-images.yml) builds them in a fork |
| Build from source | see [below](#build-it-yourself) |

### Build it yourself

With Docker, git and 4 GB of memory, in 10 to 20 minutes:

```bash
git clone https://github.com/tropicalthink/mitlist mitlist-source
(cd mitlist-source && docker buildx bake -f selfhost/docker-bake.hcl --load)
MITLIST_FILES=mitlist-source/selfhost MITLIST_IMAGE=mitlist MITLIST_TAG=local sh mitlist-source/selfhost/install.sh
```

To update: `git pull` there, build again, then `./mitlist update`.
