-- A household's expenses are read through idx_expenses_group_created and
-- idx_expenses_group_date, and who paid is only asked within a household
-- (plans/074).
SET lock_timeout = '2s';
DROP INDEX IF EXISTS idx_expenses_group_id,
    idx_expenses_payer_id;
