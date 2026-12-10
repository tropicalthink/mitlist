-- A split carries its household, so a household's balances sum its splits
-- from one index (GET /finance/summary, every widget snapshot) instead of
-- probing the splits of each of its expenses. An expense never changes
-- household; a trigger sets a split's household from its expense when the
-- split is written, so no writer has to.
-- Only the column and the trigger here: this file runs as one transaction
-- holding an exclusive lock on splits. 000104 fills the existing rows in
-- small batches and 000105 builds the index concurrently (plans/056).
ALTER TABLE splits ADD COLUMN group_id UUID;

CREATE FUNCTION splits_set_group_id() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    SELECT e.group_id INTO NEW.group_id FROM expenses e WHERE e.id = NEW.expense_id;
    RETURN NEW;
END
$$;

CREATE TRIGGER splits_group_id BEFORE INSERT OR UPDATE OF expense_id ON splits
    FOR EACH ROW EXECUTE FUNCTION splits_set_group_id();
