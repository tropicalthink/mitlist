-- The expense "Generate expense" last recorded for a list and the priced
-- items it was made from (a digest of their ids and prices), so a second
-- generate of the same shopping, from another phone, answers that expense
-- instead of charging the shopping again. Deleting the expense frees it.
SET lock_timeout = '60s';
ALTER TABLE lists
    ADD COLUMN IF NOT EXISTS generated_expense_id UUID REFERENCES expenses(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS generated_items TEXT;
