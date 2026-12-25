-- What is on a list now, newest first. The feed reads the newest lines of
-- every list; through 000088's index it walked past everything ever cleared
-- away to find them (18,000 pages in a household that clears its lists).
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_live
    ON list_items (list_id, created_at DESC, id) WHERE deleted_at IS NULL;
