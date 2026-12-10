-- A split carries its household, so a household's balances sum its splits
-- from one index (GET /finance/summary, every widget snapshot) instead of
-- probing the splits of each of its expenses. An expense never changes
-- household; a trigger sets a split's household from its expense when the
-- split is written, so no writer has to.
ALTER TABLE splits ADD COLUMN group_id UUID;
UPDATE splits s SET group_id = e.group_id FROM expenses e WHERE e.id = s.expense_id;

CREATE FUNCTION splits_set_group_id() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    SELECT e.group_id INTO NEW.group_id FROM expenses e WHERE e.id = NEW.expense_id;
    RETURN NEW;
END
$$;

CREATE TRIGGER splits_group_id BEFORE INSERT OR UPDATE OF expense_id ON splits
    FOR EACH ROW EXECUTE FUNCTION splits_set_group_id();

CREATE INDEX idx_splits_group_user ON splits (group_id, user_id) INCLUDE (amount);
