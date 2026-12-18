-- The expense "Generate expense" charged each priced list item in, so a
-- second generate after new items charges only the new ones, never the
-- shopping already in an expense (000118 kept only the list's last expense
-- and a digest of all its items, so one new item charged the whole list
-- again). Deleting the expense frees its items. The foreign key is added
-- NOT VALID: the column is new and empty, so there is nothing to check,
-- and a validating scan would hold list_items locked meanwhile.
SET lock_timeout = '60s';
ALTER TABLE list_items ADD COLUMN IF NOT EXISTS generated_expense_id UUID;
ALTER TABLE list_items DROP CONSTRAINT IF EXISTS list_items_generated_expense_id_fkey;
ALTER TABLE list_items ADD CONSTRAINT list_items_generated_expense_id_fkey
    FOREIGN KEY (generated_expense_id) REFERENCES expenses(id) ON DELETE SET NULL NOT VALID;

-- Lists generated since 000118: their items added before that expense was
-- made are the ones it charged. Only lists with a generated expense, a few.
UPDATE list_items li
SET generated_expense_id = l.generated_expense_id
FROM lists l
JOIN expenses e ON e.id = l.generated_expense_id
WHERE li.list_id = l.id
  AND li.generated_expense_id IS NULL
  AND li.deleted_at IS NULL
  AND li.price_cents IS NOT NULL
  AND li.created_at <= e.created_at;
