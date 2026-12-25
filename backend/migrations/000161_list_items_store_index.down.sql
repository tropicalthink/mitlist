CREATE INDEX IF NOT EXISTS idx_list_items_store ON list_items (list_id, store_id) WHERE deleted_at IS NULL;
