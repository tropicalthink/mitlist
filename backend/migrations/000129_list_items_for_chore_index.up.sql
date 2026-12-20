-- Deleting a chore frees its supply lines (000127's ON DELETE SET NULL):
-- this index finds them. Built concurrently, in a file of its own.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_for_chore
    ON list_items (for_chore_id) WHERE for_chore_id IS NOT NULL;
