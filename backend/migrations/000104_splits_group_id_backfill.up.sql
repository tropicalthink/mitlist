-- Was a PL/pgSQL block that filled splits.group_id in batches. The API now
-- does that itself when it starts (db.BackfillSplitsGroupID), which also
-- covers splits an older API wrote during a rolling deploy.
SELECT 1;
