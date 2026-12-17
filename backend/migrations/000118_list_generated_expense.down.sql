ALTER TABLE lists
    DROP COLUMN IF EXISTS generated_items,
    DROP COLUMN IF EXISTS generated_expense_id;
