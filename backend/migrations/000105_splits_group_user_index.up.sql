-- The index balances read a household's splits from (000097). Built
-- concurrently so writes to splits go on meanwhile; one statement, as
-- concurrent index creation may not run in a transaction block.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_splits_group_user
    ON splits (group_id, user_id) INCLUDE (amount);
