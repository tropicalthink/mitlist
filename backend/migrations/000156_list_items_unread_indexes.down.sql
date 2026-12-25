CREATE INDEX IF NOT EXISTS idx_list_items_list_id ON list_items (list_id);
CREATE INDEX IF NOT EXISTS idx_list_items_active_checked ON list_items (list_id, checked) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_list_items_active_name_unit ON list_items (list_id, lower(trim(name)), lower(trim(unit))) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_list_items_added_by ON list_items (added_by);
CREATE INDEX IF NOT EXISTS idx_list_items_canonical_item_id ON list_items (canonical_item_id);
CREATE INDEX IF NOT EXISTS idx_list_items_claimed_by ON list_items (claimed_by);
CREATE INDEX IF NOT EXISTS idx_list_items_deleted_at ON list_items (deleted_at);
CREATE INDEX IF NOT EXISTS idx_list_items_price ON list_items (list_id, price_cents) WHERE price_cents IS NOT NULL;
