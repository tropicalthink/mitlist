-- A split carries its household, so a household's balances sum its splits
-- from one index (GET /finance/summary, every widget snapshot) instead of
-- probing the splits of each of its expenses. An expense never changes
-- household. Only the column here: every split insert writes it
-- (finance_repo.go, recurring_expense.go) and the API fills older rows in
-- batches when it starts (db.BackfillSplitsGroupID), so the release needs no
-- PL/pgSQL. A trigger written in PL/pgSQL failed on production on 2026-12-11.
-- 000105 builds the index concurrently.
SET lock_timeout = '60s';
ALTER TABLE splits ADD COLUMN IF NOT EXISTS group_id UUID;
