# Release rehearsal

Tries a release on a build server before it happens: the images production will
run, the live version and the new one side by side, the way back, the apps that
stay in the stores, and an open browser tab. It never touches production.

```bash
scripts/rehearsal/run.sh                 # everything, about an hour on a quiet machine
scripts/rehearsal/run.sh ship pair wayback failover   # only these, in this order
scripts/rehearsal/run.sh clean           # takes everything away again
```

It rehearses the last commit of this checkout against `origin/prod`. Each step
ends in `ok` or `FAIL`, with a list at the end; the exit code is 1 when one
failed. Full logs stay on the server in `~/mitlist-build/reh/out`.

| Step | What it shows |
|------|---------------|
| `ship` | Sends the sources of the four versions (`LIVE`, `NEW`, `STORE`, `SELF`) and these scripts |
| `images` | Both `Dockerfile.prod` files build, for the live and the new version, and go together into the one image production runs |
| `pair` | A Postgres 17 primary with a synchronous standby, like production's |
| `release` | People use the app while old and new servers share the database, forward and back: nothing lost, doubled or refused, nobody signed out |
| `migrate` | The new migrations on a big household database under load (`REHEARSAL_PEOPLE`, default 4000). The heaviest step |
| `wayback` | The live version runs on the migrated database, and the down migration works |
| `failover` | The database moves to the other machine under load |
| `nodes` | Starts the images as the live compose file does. `files`, `apps` and `tab` need it |
| `files` | What the web image answers for its files, for those an old tab asks for, and for ones that are gone |
| `apps` | The code of the store app, the live app and the new app sends 40 changes of 24 kinds, with every third answer lost; updates with unsent changes; the store and the live app hear the same live news twice; the new app on the live server and on a self-host that stayed on v1.0.5 |
| `tab` | A browser tab stays open over the release, the way back and a gap without a server |

Needs `ssh` to the build server (`REHEARSAL_HOST`, default `ada`), and for `tab`
a chromium and playwright-core on this machine. The `go.sh` steps are the tests
in `backend/internal/faults`.

The server is shared. Everything made here is called `mitlist-build-reh-*`, is
capped, takes one of mitlist's build slots, and is stopped when `run.sh` ends.
On a busy day leave out `images`, `release` and `migrate` unless the change
needs them, and compare old with new instead of trusting a time. When it is
overloaded, `failover` can report one or two live updates that open apps never
heard. The saved changes are the part that must be right.

Not covered: installing the update on a real phone (`docs/two-phone-check.md`),
iOS, the tunnel itself, and the store builds.
