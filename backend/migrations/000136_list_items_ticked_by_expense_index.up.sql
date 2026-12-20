-- Deleting an expense drops the receipt ink of the lines it ticked (000135's
-- ON DELETE SET NULL): this index finds them instead of reading every list
-- item. Built concurrently, in a file of its own, so list writes go on
-- meanwhile.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_ticked_by_expense
    ON list_items (ticked_by_expense_id) WHERE ticked_by_expense_id IS NOT NULL;
