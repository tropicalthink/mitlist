-- An expense's shares are found through splits_expense_id_user_id_key and a
-- household's through idx_splits_group_user; nothing asks for a person's
-- shares across households without naming the household (plans/074).
SET lock_timeout = '2s';
DROP INDEX IF EXISTS idx_splits_expense_id,
    idx_splits_user_id;
