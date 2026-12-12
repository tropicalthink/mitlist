-- How big a job a chore is, 1 (quick) to 3 (big): "whoever has done least"
-- and the household's split count effort points, not turns. Empty means
-- not said, counted as 2 (plans/064).
ALTER TABLE chores ADD COLUMN effort SMALLINT CHECK (effort BETWEEN 1 AND 3);
