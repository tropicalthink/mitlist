# Release runbook

How a version goes to the two production servers (anansi and fuwuqier, behind
one Cloudflare tunnel), with a check after each step and the way back. It was
rehearsed with `scripts/rehearsal` for the release after `b50f0517a`
(migration 137 to 138).

Order: server and web first, store apps after. New apps send fields an older
server refuses.

Below, `NEW` is the full commit being released and `OLD` the one that is live.

## 1. Before

- [ ] `scripts/rehearsal/run.sh` passes on `NEW`.
- [ ] Write `OLD` down: the image tag in the infra repo's
      `hosts/<node>/stacks/mitlist/compose.yml` (`origin/main`, not a local copy).
- [ ] The `prod` branch is at `NEW`, `build-prod` is green, and both images exist
      with that tag.
- [ ] A database backup finished today, and none is running or about to start: a
      long read holds the migration back.
- [ ] Both databases are up and the standby is synchronous.
- [ ] Each node has at least 5 GB free (`df -h /`). The images need about 200 MB.
- [ ] Secrets are in each node's `secrets.sops.env`. A value typed into `.env` on
      the host is overwritten within two minutes. For this release check
      `YOUTUBE_API_KEY`: it was in neither file on 21 December.
- [ ] Prepare one infra commit, not pushed yet, for both nodes: both images at
      `NEW`, `RUN_MIGRATIONS_ON_STARTUP` left at `"false"`, and
      `stop_grace_period: 40s` on `backend` (without it Docker cuts requests off
      after 10 seconds).

Pick a quiet hour. The whole thing takes about 15 minutes.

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
docker compose up -d backend frontend
docker compose ps
docker compose exec backend wget -qO- http://localhost:8000/readyz && echo ready
docker compose exec backend wget -qO- http://localhost:8000/api/v1/oauth/providers
docker compose exec frontend wget -qO- http://127.0.0.1/ | grep -c '/js/'
```

- [ ] Backend and frontend are healthy, `providers` lists the sign-in methods it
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
docker compose up -d backend frontend
```

- [ ] The same checks as the first node, then `docker compose up -d connector`.
- [ ] `rm .disabled` on both nodes. After two minutes `docker compose ps` shows the
      same containers, not restarted.
- [ ] Both nodes run `NEW`: `docker inspect -f '{{.Config.Image}}' mitlist-backend-1`.

Then the store builds can go out.

## 6. Self-hosts and the website

Self-hosts run one image, `ghcr.io/tropicalthink/mitlist`, made from the same two
images as production. Pushing the tag `vX.Y.Z` to the GitHub mirror builds it.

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

- **Before section 4:** nothing reached anyone. On the first node set the images
  back to `OLD`, `docker compose up -d backend frontend`, start its connector.
- **After section 4, before section 5:** anansi still runs `OLD`. Start its
  connector, stop fuwuqier's, then set fuwuqier back.
- **After section 5:** touch `.disabled` on both, put `OLD` in the infra repo, and
  go through sections 3 to 5 again without the migration.

Always keep `RUN_MIGRATIONS_ON_STARTUP` at `"false"` with `OLD`: with it on, the
old server finds a migration it does not know and does not start.

Browsers that already loaded the new web app go back on their next load, with
their data and sign-in. Phones that updated keep working with `OLD`.

If the migration itself must go (only to run it again), its down file is safe
while the servers run. It drops who planned each meal, nothing else.

## 8. If something looks wrong

| What you see | What it is |
|--------------|------------|
| 502 for a moment | A node's backend was replaced while its connector was running. Stop the connector first. Apps show the offline bar, keep changes and send them after |
| `dirty: true` | A migration stopped half way. Do not force it. The log now names the database's own error |
| Saving fails, reading works | The database is moving to the other machine. In the rehearsal saving came back within seconds of the standby taking over |
| Icons shown as boxes | A page loaded while both versions answered. Reload |
