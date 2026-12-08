-- The day of the month a monthly, quarterly or yearly recurring expense keeps
-- to. next_due forgets it once a short month clamps the date (the 31st becomes
-- the 28th of February), so the recurring job records it here. NULL until the
-- job first writes the rule, and again after someone sets a new next_due: the
-- job then takes the day from next_due.
ALTER TABLE recurring_expenses
    ADD COLUMN anchor_day SMALLINT CHECK (anchor_day BETWEEN 1 AND 31);
