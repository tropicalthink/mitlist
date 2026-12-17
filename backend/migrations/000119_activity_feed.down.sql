ALTER TABLE list_items
    DROP COLUMN IF EXISTS checked_by,
    DROP COLUMN IF EXISTS checked_at;

DROP TABLE IF EXISTS chore_turn_changes;

DELETE FROM expense_edits ee WHERE NOT EXISTS (SELECT 1 FROM expenses e WHERE e.id = ee.expense_id);
ALTER TABLE expense_edits
    ADD CONSTRAINT expense_edits_expense_id_fkey FOREIGN KEY (expense_id) REFERENCES expenses(id) ON DELETE CASCADE;

DROP TABLE IF EXISTS expense_deletions;
