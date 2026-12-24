# The server

Go, chi and PostgreSQL 16. It serves the API, live updates, background jobs, email and push. To run it for a household, use the [self-hosting guide](../docs/SELF_HOSTING.md) instead.

## Run it

```bash
docker compose up -d                 # PostgreSQL
cp .env.example .env                 # then fill in the three values under "Required"
go run ./cmd/api                     # migrates the database and listens on port 8000
```

Or `docker compose --profile dev up` in the repository root: the database and the server, reloading as you edit.

[`.env.example`](.env.example) describes every setting.

## Check it

```bash
go build ./...
go test ./internal/services/...      # or whichever package you touched
```

`go run ./cmd/smoke -base-url https://api.example.com` checks a running server without writing to it. `-mode full -allow-writes` makes a throwaway account and household, tries sign-in, a list and an upload, and cleans up.

## Where things are

| | |
| --- | --- |
| `cmd/api/main.go` | every route |
| `internal/api/handlers/` | HTTP |
| `internal/services/` | the rules |
| `internal/repositories/` | SQL |
| `internal/jobs/` | what runs by the clock |
| `internal/sse/` | live updates |
| `internal/selfhost/` | backups, doctor and keys for a self-hosted server |
| `internal/pushrelay/` | the relay that brings notifications to phones of self-hosted servers |
| `migrations/` | the database, step by step |

Sign-ins live in PostgreSQL. Rate limits and revoked access tokens are kept per process, so several servers side by side should also limit at their proxy.

[AGENTS.md](../AGENTS.md) explains the parts in detail.
