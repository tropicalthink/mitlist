-- Deleting an expense frees the list items it charged (000121's ON DELETE
-- SET NULL): this index finds them instead of reading every list item.
-- Built concurrently, in a file of its own, so list writes go on meanwhile.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_generated_expense
    ON list_items (generated_expense_id) WHERE generated_expense_id IS NOT NULL;
