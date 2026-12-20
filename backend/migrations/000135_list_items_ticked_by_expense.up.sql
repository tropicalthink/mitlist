-- Receipt ink (plans/072, thread 3): the expense whose receipt ticked a
-- list line, so a housemate sees why it was ticked and can open the
-- receipt. Written by the receipt flow's tick, cleared by an untick and by
-- a tick by hand; deleting the expense drops it. The foreign key is added
-- NOT VALID: the column is new and empty, so there is nothing to check, and
-- a validating scan would hold list_items locked meanwhile. Its index is
-- 000136.
SET lock_timeout = '60s';
ALTER TABLE list_items ADD COLUMN IF NOT EXISTS ticked_by_expense_id UUID;
ALTER TABLE list_items DROP CONSTRAINT IF EXISTS list_items_ticked_by_expense_id_fkey;
ALTER TABLE list_items ADD CONSTRAINT list_items_ticked_by_expense_id_fkey
    FOREIGN KEY (ticked_by_expense_id) REFERENCES expenses(id) ON DELETE SET NULL NOT VALID;
