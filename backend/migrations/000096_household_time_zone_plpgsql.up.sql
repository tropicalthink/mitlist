-- Was: household_time_zone rewritten in PL/pgSQL (a plan-caching speedup with
-- the same answers). It failed on production on 2026-12-11 and left the
-- database dirty at 96; it is a no-op now so the release can migrate past it.
-- household_time_zone stays the SQL function 000090 created. A database that
-- already ran the PL/pgSQL version keeps it: both give the same answer.
SELECT 1;
