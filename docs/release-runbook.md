# Release runbook

How a version goes to the two production servers (anansi and fuwuqier, behind
one Cloudflare tunnel), with a check after each step and the way back. It was
rehearsed with `scripts/rehearsal` for the release after `b50f0517a`
(migration 137 to 138).

That release is also the one that turns production's two images into one
(`mitlist-backend` and `mitlist-frontend` into `mitlist`). Its container keeps the
service name `backend` and answers as `frontend` too, so the tunnel's routes stay.

Order: server and web first, store apps after. New apps send fields an older
server refuses.

Below, `NEW` is the full commit being released and `OLD` the one that is live.

## 1. Before

- [ ] `scripts/rehearsal/run.sh` passes on `NEW`.
- [ ] Write `OLD` down: the image tag in the infra repo's
      `hosts/<node>/stacks/mitlist/compose.yml` (`origin/main`, not a local copy).
- [ ] The `prod` branch is at `NEW`, `build-prod` is green, and the image
      `git.tropicalthink.com/tropicalthink/mitlist` exists with that tag.
- [ ] A database backup finished today, and none is running or about to start: a
      long read holds the migration back.
- [ ] Both databases are up and the standby is synchronous.
- [ ] Each node has at least 5 GB free (`df -h /`). The image needs about 200 MB.
- [ ] Secrets are in each node's `secrets.sops.env`. A value typed into `.env` on
      the host is overwritten within two minutes. For this release check
      `YOUTUBE_API_KEY`: it was in neither file on 21 December.
- [ ] Prepare one infra commit, not pushed yet, for both nodes: the image at `NEW`
      and `RUN_MIGRATIONS_ON_STARTUP` left at `"false"`. For this release the
      `frontend` service goes and `backend` becomes this (what is not shown stays):

      ```yaml
      backend:
        image: git.tropicalthink.com/tropicalthink/mitlist:NEW
        environment:
          # The web server in the same container, and the Docker networks.
          TRUSTED_PROXIES: 127.0.0.0/8,172.16.0.0/12
        networks:
          default: {}
          edge:
            aliases: [frontend] # app.mitlist.me goes to frontend:80
        # Without it Docker cuts requests off after 10 seconds.
        stop_grace_period: 40s
        healthcheck:
          # Through the web server to the API, so it covers both.
          test: ["CMD", "wget", "-qO-", "http://127.0.0.1/healthz"]
      ```

- [ ] In the same infra commit, `cloudflare/tunnels/mitlist-ha/routes.json` sends
      app.mitlist.me to `http://backend:80` instead of `http://frontend:80`. The
      live routes do not change with the commit and need not. But
      `tunnel-sync.sh` leaves out a route whose service no stack defines, so with
      the old line its next run, for whatever reason, takes the app off the air.
      Do not run `tunnel-sync.sh mitlist-ha` before section 5 is done, nor while
      any node runs `OLD`: its `backend` has nothing on port 80.

Pick a quiet hour, and not a Monday before noon: a server that starts then sends
the weekly summary to households that missed it at nine, and to those where
everyone has already dismissed theirs. The whole thing takes about 15 minutes.

## 2. Hold both nodes

The reconcile timer applies infra commits on both nodes within two minutes, so
they would change at the same time. On **both** nodes:

```bash
touch .disabled      # in the mitlist stack's directory, as all commands below
```

Push the infra commit. After two minutes, on both nodes:

- [ ] `grep image: compose.yml` shows `NEW`, and `docker compose ps` still shows `OLD`.
- [ ] `docker compose pull` finishes.

## 3. First node (fuwuqier)

Take it out of the tunnel, so nobody is on it while it changes. The other node
carries everything.

```bash
docker compose stop -t 40 connector
```

- [ ] https://app.mitlist.me and https://api.mitlist.me/healthz still answer.

Migrate, with a container of its own. This way the setting in the compose file
stays off, which the way back needs:

```bash
docker compose run -d --name mitlist-migrate -e RUN_MIGRATIONS_ON_STARTUP=true backend
until docker exec mitlist-migrate wget -qO- http://localhost:8000/healthz; do sleep 2; done
docker logs mitlist-migrate          # no error
docker stop -t 40 mitlist-migrate && docker rm mitlist-migrate
```

A migration waits at most two seconds for a table and then tries again every
five seconds, for up to 30 minutes. "Trying the migration again" in the log is normal while
something reads for long; people are not held up. If it keeps going, look for a
backup or a long query.

- [ ] `SELECT version, dirty FROM schema_migrations` says `138, false`.
- [ ] The live app still works. `OLD` runs on the new database.

Start the new version and look at it before anyone else does:

```bash
docker compose up -d --remove-orphans backend     # takes the old frontend away
docker compose ps
docker compose exec backend wget -qO- http://localhost:8000/readyz && echo ready
docker compose exec backend wget -qO- http://localhost:8000/api/v1/oauth/providers
docker compose exec backend wget -qO- http://127.0.0.1/ | grep -c '/js/'
```

- [ ] Backend is healthy, `frontend` is gone, `providers` lists the sign-in methods it
      lists today, and the last command prints a number above 0.
- [ ] `docker compose logs --since 5m backend` has no errors.

## 4. Move everyone over

Start this node's connector, and as soon as it is registered stop the other's:

```bash
# fuwuqier
docker compose up -d connector
docker compose logs -f connector      # "Registered tunnel connection"
# anansi, right then
docker compose stop -t 40 connector
```

Old and new answer side by side for only these seconds. That is safe for
people's data, but a page loaded in them can miss its icons until it is
reloaded.

- [ ] In a private window, app.mitlist.me opens and a list takes a new line.
- [ ] A tab that was open before still works. After a reload it has the new version
      and is still signed in.
- [ ] A phone with the store app opens, adds a line, and the line shows in the tab.
- [ ] No new errors in GlitchTip for ten minutes.

This is the point to stop and think. Going back is still one step (section 7).

## 5. Second node (anansi)

Its connector is stopped. No migration this time.

```bash
docker compose up -d --remove-orphans backend
```

- [ ] The same checks as the first node, then `docker compose up -d connector`.
- [ ] `rm .disabled` on both nodes. After two minutes `docker compose ps` shows the
      same containers, not restarted.
- [ ] Both nodes run `NEW`: `docker inspect -f '{{.Config.Image}}' mitlist-backend-1`.

Then the store builds can go out.

## 6. Self-hosts and the website

Self-hosts run `ghcr.io/tropicalthink/mitlist`, the same image as production with
other web settings. Pushing the tag `vX.Y.Z` to the GitHub mirror builds it.

- [ ] The workflow is green, and the release has `install.sh`, `compose.yaml` and
      `mitlist` attached.
- [ ] First time only: make that one package public on GitHub. Until then
      `docker pull ghcr.io/tropicalthink/mitlist:X.Y.Z` fails for everyone else;
      check it signed out.
- [ ] The install command from `docs/SELF_HOSTING.md` works on a clean machine.
- [ ] Only then publish the website (`landing/`): its quick start shows that
      command.

## 7. The way back

The database stays as it is: `OLD` runs on it. Do not migrate down.

`OLD` is two images for this release, so going back means the whole old
`compose.yml` (revert the infra commit; on a held node, `git show` it into place),
not only another tag.

- **Before section 4:** nothing reached anyone. On the first node put
  the old `compose.yml` back, `docker compose up -d backend frontend`, start its
  connector.
- **After section 4, before section 5:** anansi still runs `OLD`. Start its
  connector, stop fuwuqier's, then set fuwuqier back.
- **After section 5:** touch `.disabled` on both, revert the infra commit, and
  go through sections 3 to 5 again without the migration. `OLD` needs both its
  services: where those sections say `up -d --remove-orphans backend`, run
  `docker compose up -d backend frontend`, and look at the page with
  `docker compose exec frontend wget -qO- http://127.0.0.1/`. With `backend`
  alone, app.mitlist.me answers 502 as soon as the connector is back.

Always keep `RUN_MIGRATIONS_ON_STARTUP` at `"false"` with `OLD`: with it on, the
old server finds a migration it does not know and does not start.

Browsers that already loaded the new web app go back on their next load, with
their data and sign-in. If `OLD` is from before the app opened without a
connection, that load also throws away what the browser had saved of the app.
Phones that updated keep working with `OLD`.

If the migration itself must go (only to run it again), its down file is safe
while the servers run. It drops who planned each meal, nothing else.

## 8. The app saved in browsers, and the way out

Since the release after `b50f0517a` a browser that visited once keeps the app
(about 18 MB) and opens it without a connection. With one, the page always comes
from the server, so a deploy reaches everyone on their next load, and a load
never mixes two builds. Someone on a line that answers after more than three
seconds sees the saved version, and the new one as soon as it has come down,
which goes on from visit to visit.

Should that ever go wrong, one setting on the web server makes every browser
drop what it saved:

```yaml
environment:
  MITLIST_WEB_OFFLINE: "off"
```

- [ ] `docker compose up -d backend`, node by node as in sections 3 to 5.
- [ ] `curl -s https://app.mitlist.me/service_worker.js | grep -c "way out"`
      prints 1.

Each browser takes it on its next load, whatever the worker it has does: the
browser asks for `service_worker.js` past the worker. That one load can still
show the saved app; the one after comes from the server. Notifications, data and
sign-in stay. Leave the setting until the cause is fixed and released, then take
it away: browsers save the app again.

Before a release, walk through it against the image, in each engine, with the
image that is live as the other version:
`node frontend/tool/first_visit_journey.mjs --offline 1 --base <NEW, locally> --next <OLD, locally>`.
Once more with `--next` the new image under `MITLIST_WEB_OFFLINE=off` tries the
way out.

## 9. If something looks wrong

| What you see | What it is |
|--------------|------------|
| 502 for a moment | A node's backend was replaced while its connector was running. Stop the connector first. Apps show the offline bar, keep changes and send them after |
| `dirty: true` | A migration stopped half way. Do not force it. The log now names the database's own error |
| Saving fails, reading works | The database is moving to the other machine. In the rehearsal saving came back within seconds of the standby taking over |
| Icons shown as boxes | A page loaded while both versions answered. Reload |
