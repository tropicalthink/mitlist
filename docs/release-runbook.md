# Release runbook

How a version reaches the two production servers, fuwuqier and anansi, behind one Cloudflare tunnel. About 15 minutes. Server and web first, store apps after: new apps send things an older server refuses.

`NEW` is the full commit being released, `OLD` the one that is live. Commands run in the mitlist stack's folder on the server.

## 1. Before

- [ ] `scripts/rehearsal/run.sh` passes on `NEW`.
- [ ] `OLD` is written down: the image tag in the infra repo's `hosts/<node>/stacks/mitlist/compose.yml`, on `origin/main`.
- [ ] `prod` is at `NEW`, `build-prod` is green, and `git.tropicalthink.com/tropicalthink/mitlist:NEW` exists.
- [ ] A database backup finished today, and none is running or about to start.
- [ ] Both databases are up and the standby is synchronous.
- [ ] Each server has at least 5 GB free (`df -h /`).
- [ ] New secrets are in each server's `secrets.sops.env`. What is typed into `.env` on the server is overwritten within two minutes.
- [ ] One infra commit is ready, not pushed: `NEW` as the image on both servers, `RUN_MIGRATIONS_ON_STARTUP` still `"false"`.

One server alone carries about 150 screen loads a second comfortably and 250 at most (measured in September 2026), so taking one out is no problem at today's size.

Pick a quiet hour, and not a Monday before noon: a server that starts then sends the weekly summary again to some households.

## 2. Hold both servers

They apply infra commits by themselves within two minutes, so on **both**:

```bash
touch .disabled
```

Push the infra commit. After two minutes, on both:

- [ ] `grep image: compose.yml` shows `NEW`, and `docker compose ps` still shows `OLD`.
- [ ] With a new secret: a held server does not decrypt it, so do that by hand, as the server would:

  ```bash
  export SOPS_AGE_KEY_FILE=/opt/tropicalthink/secrets/age.key
  sops -d secrets.sops.env > .env.new && chmod 0600 .env.new && mv .env.new .env
  ```

- [ ] `docker compose pull` finishes.
- [ ] `docker compose run --rm --no-deps -e RUN_MIGRATIONS_ON_STARTUP=false backend -check-config` says `config ok` (on anansi `./preflight.sh` does it).

## 3. First server (fuwuqier)

Take it out of the tunnel. The other one carries everyone.

```bash
docker compose stop -t 40 connector
```

- [ ] https://app.mitlist.me and https://api.mitlist.me/healthz still answer.

If there are new migrations, run them in a container of their own:

```bash
docker compose run -d --name mitlist-migrate -e RUN_MIGRATIONS_ON_STARTUP=true backend
until docker exec mitlist-migrate wget -qO- http://localhost:8000/healthz; do sleep 2; done
docker logs mitlist-migrate          # no error
docker stop -t 40 mitlist-migrate && docker rm mitlist-migrate
```

"Trying the migration again" is normal for a while: it waits for its turn without holding people up. If it goes on, look for a backup or a long query.

- [ ] `SELECT version, dirty FROM schema_migrations` says the new version and `false`.
- [ ] The live app still works. `OLD` now runs on the new database.

Start the new version and look at it before anyone else does:

```bash
docker compose up -d backend
docker compose ps
docker compose exec backend wget -qO- http://localhost:8000/readyz && echo ready
docker compose exec backend wget -qO- http://localhost:8000/api/v1/oauth/providers
docker compose exec backend wget -qO- http://127.0.0.1/ | grep -c '/js/'
```

- [ ] Healthy, `providers` lists today's sign-in methods, and the last command prints more than 0.
- [ ] `docker compose logs --since 5m backend` has no errors.

## 4. Move everyone over

Start this server's connector, and as soon as it is registered stop the other's:

```bash
# fuwuqier
docker compose up -d connector
docker compose logs -f connector      # "Registered tunnel connection"
# anansi, right then
docker compose stop -t 40 connector
```

For these seconds old and new answer side by side. That is safe for data; a page loaded just then can miss its icons until it is reloaded.

- [ ] In a private window, app.mitlist.me opens and a list takes a new line.
- [ ] A tab that was open before still works, and after a reload is still signed in.
- [ ] A phone with the store app adds a line, and it shows in the tab.
- [ ] No new errors in GlitchTip for ten minutes.

Stop and think here. Going back is still one step (section 7).

## 5. Second server (anansi)

```bash
docker compose up -d backend
```

- [ ] The same checks as on the first, then `docker compose up -d connector`.
- [ ] `rm .disabled` on both. After two minutes the same containers run, not restarted.
- [ ] Both run `NEW`: `docker inspect -f '{{.Config.Image}}' mitlist-backend-1`.

The push relay has its own stack, `push-relay`, with its own image tag. Move it along when `internal/pushrelay` changed: fuwuqier, then anansi.

Then the store builds can go out.

## 6. Self-hosters and the website

- [ ] `version:` in `frontend/pubspec.yaml` is new; pushing that makes the tag `vX.Y.Z` on Forgejo. The build number goes up with every store build.
- [ ] `CHANGELOG.md` has a part for the version. The release page takes its text from there.
- [ ] The tag is pushed to GitHub. That builds the image for `ghcr.io`, copies it to Docker Hub and makes the release with `install.sh`, `compose.yaml` and `mitlist`.
- [ ] The workflow is green, and the install command from the [guide](SELF_HOSTING.md) works on a clean machine.
- [ ] Only then publish the website, if it changed.

## 7. The way back

The database stays as it is: `OLD` runs on it. Do not migrate down, and keep `RUN_MIGRATIONS_ON_STARTUP` at `"false"`: with it on, `OLD` meets a migration it does not know and does not start.

- **Before section 4:** nobody saw anything. Put the old `compose.yml` back on the first server, `docker compose up -d backend`, start its connector.
- **After section 4:** anansi still runs `OLD`. Start its connector, stop fuwuqier's, then set fuwuqier back.
- **After section 5:** `touch .disabled` on both, revert the infra commit, and go through sections 3 to 5 again without the migration.

Browsers go back on their next load, with their data and sign-in. Phones that updated keep working.

### Back past 1.2.0

Until 1.2.0 (`0f7927b9f`) production ran two images, and the last of those versions is `b50f0517a`. Its `backend` has nothing on port 80, where the tunnel now sends app.mitlist.me. So, before section 3:

1. `touch .disabled` on both servers.
2. In the infra repo revert `ea98463`, but keep the push.mitlist.me route in `cloudflare/tunnels/mitlist-ha/routes.json`. The app's line there says `http://frontend:80` again.
3. `./cloudflare/tunnel-sync.sh mitlist-ha`. The version that is running answers to `frontend` too, so nobody notices.
4. Then sections 3 to 5, with `docker compose up -d backend frontend` each time.

This route change is newer than the last rehearsal.

## 8. The app saved in browsers, and the way out

A browser that visited once keeps the app (about 18 MB) and opens it without a connection. With one, the page always comes from the server, so a release reaches everyone on their next load. If the server takes more than three seconds, they see the saved version first.

Should that ever go wrong, this makes every browser drop what it saved:

```yaml
environment:
  MITLIST_WEB_OFFLINE: "off"
```

- [ ] `docker compose up -d backend`, server by server as in sections 3 to 5.
- [ ] `curl -s https://app.mitlist.me/service_worker.js | grep -c "way out"` prints 1.

Browsers take it on their next load; the load after that comes from the server. Data and sign-in stay. Leave it until the fix is released.

To try all of this against two images before a release: `node frontend/tool/first_visit_journey.mjs --offline 1 --base <NEW, locally> --next <OLD, locally>`, and once more with `--next` the new image under `MITLIST_WEB_OFFLINE=off`.

### Back to Flutter's own drawing engine

In a browser the app is drawn by an engine of our own (`frontend/web_engine/README.md`), a fortieth of the size of the one Flutter comes with. If a browser update makes it draw something wrong, this puts everyone back on Flutter's, without a new build:

```yaml
environment:
  MITLIST_WEB_ENGINE: "canvaskit"
```

- [ ] `docker compose up -d backend`, server by server as in sections 3 to 5.
- [ ] `curl -s https://app.mitlist.me/ | grep -c mitlist-engine` prints 1.

Browsers take it on their next load, the app they saved included. A first visit then costs 1.5 MB more. Leave it until the fix is released.

## 9. If something looks wrong

| You see | It is |
| --- | --- |
| Words or pictures drawn wrong in one browser, right in another | Our own drawing engine and that browser. [Back to Flutter's own](#back-to-flutters-own-drawing-engine) |
| 502 for a moment | A backend was replaced while its connector was running. Stop the connector first. Apps keep changes and send them later |
| 502 on app.mitlist.me that stays | The tunnel points at a service that is not there. See [Back past 1.2.0](#back-past-120) |
| `dirty: true` | A migration stopped half way. Do not force it: the log names the database's own error |
| Saving fails, reading works | The database is moving to the other server; that takes about a minute. Longer: every change waits for a copy on the other server, and that one is full or cannot be reached. See the infrastructure repository, "Nobody can save anything" |
| `GET /internal/outages` answers 503 (HTTP Basic with `ADMIN_USER`/`ADMIN_PASS`) | Something outside, a job or a way in is down on either server; the answer names it, why and since when. `/healthz` and `/readyz` stay green on purpose. It clears a few minutes after the cause is gone; no restart needed |
| "email cannot be sent right now" in the app | The mail provider refuses us. Replace the key or setting; sign-up opens by itself, at the latest 15 minutes after. Codes still wanted go out, old tips do not |
| An error line "half set" or "a name nothing reads" at start | A setting under a wrong or missing name switches something off. The line names it |
| Icons shown as boxes | A page loaded while both versions answered. Reload |

## 10. Outages

Something we depend on turns us away. The server notices by itself (`internal/watch`), tells the error tracker once when it starts and once when it is over, and `mitlist outages` in the container lists what is down now (`--json` for a script). `mitlist doctor` asks every service again. When the cause is gone it heals without a restart, at the latest after 15 minutes.

What people have done is never lost to any of these: the app keeps it and sends it when it can.

| Down | What the app shows | What waits and is sent later | What is lost | Heard after | What to do |
| --- | --- | --- | --- | --- | --- |
| **Mail** (refused key, account paused, allowance used up) | Sign-up, a new password and keeping a guest account by email say that email cannot be sent right now, and offer Google, Apple or going on as a guest. Everything else works | Codes for 12 hours, a new password for 2, news that must arrive for 6 days | Tips and the check-in mail | the first mail refused, or 10 minutes | `mitlist doctor` names the reason. A paused account: the provider's console says why, mostly too many bounces. With a second provider set up, mail goes there by itself |
| **Mails that bounce** | Nothing: the provider took the mail | Nothing | That mail | not at all | Look at the provider's bounce rate once a month. Few proven codes show as "proving an email address with its code" |
| **Notifications** (Firebase, the push relay, browsers) | The inbox in the app and live changes in an open app go on | "Moved out" and other news that must arrive goes by mail | The others' ringing: a push is tried twice, at once, and then stays only in the inbox | the first push refused, or 30 minutes | Renew the service account or key |
| **Sign-in with Google or Apple** | Signing in that way fails with a sentence; whoever is signed in stays so | Nothing | Nothing | the first refused sign-in, or an hour | Someone locked out can ask for a new password with the same email |
| **The guest checks** (Turnstile, App Check) | A new guest cannot start and is asked to try again; an account can be made | The lines typed before | Nothing | the first check that cannot be asked | If it lasts, take the check's setting out and restart: guests are still counted per address |
| **Photo storage** | Photos already on the phone show, others stay empty. A new one says that it did not go up, with Retry | The photo, while the app stays open | A photo not sent when the app is closed: the picture is still in the phone's gallery | 15 minutes | The key, or the provider's status page |
| **Our address** (tunnel, DNS, a certificate) | As without a connection: the saved copy, and changes kept | Everything | Nothing | from outside only: the server itself is well | The provider's status page, then the connectors |
| **A disk** | Under 300 MB free on a server with photos on its own disk, new photos are refused so that the database can go on. Full: everything can be read, saving waits | Everything | Nothing (`TestAFullDiskLosesNothing`) | 10 minutes, while there is room | Make room; the database starts again by itself |
| **Error reports** | Nothing | Nothing | Reports from that time | only `mitlist outages` and the log: the messenger is what is down | Look there when it has been quiet for long |

Drills: `MITLIST_FAULTS=1 TEST_DATABASE_URL=... go test ./internal/faults -run 'TestADeadMailKey|TestACodeOutlives' -v` and `MITLIST_FAULTS=1 MITLIST_FULL_DISK=1 TEST_DATABASE_URL=- go test ./internal/faults -run TestAFullDisk -v` (from `backend/`).
