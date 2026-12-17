-- The feed's ticks read a list's newest ticked items from here (000119).
-- Built concurrently so writes to list_items go on meanwhile; one
-- statement, as concurrent index creation may not run in a transaction block.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_list_checked
    ON list_items (list_id, checked_at DESC, id) WHERE checked_at IS NOT NULL;
