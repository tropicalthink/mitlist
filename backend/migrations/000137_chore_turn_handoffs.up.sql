-- Away handoffs (plans/072, thread 6): a turn passed on because its holder
-- is away (or leaving) says who it came from and why, so the housemate who
-- got it reads "Sam's away, this one's yours till Thursday." and Sam, back,
-- reads "Your turns are yours again." Written by the pass-on, cleared when
-- the turn changes hands another way; a deleted account drops it. The
-- foreign key is added NOT VALID: the columns are new and empty.
SET lock_timeout = '60s';
ALTER TABLE chore_assignments ADD COLUMN IF NOT EXISTS handed_from UUID;
ALTER TABLE chore_assignments ADD COLUMN IF NOT EXISTS handed_reason TEXT;
ALTER TABLE chore_assignments DROP CONSTRAINT IF EXISTS chore_assignments_handed_from_fkey;
ALTER TABLE chore_assignments ADD CONSTRAINT chore_assignments_handed_from_fkey
    FOREIGN KEY (handed_from) REFERENCES users(id) ON DELETE SET NULL NOT VALID;
ALTER TABLE chore_assignments DROP CONSTRAINT IF EXISTS chore_assignments_handed_reason_check;
ALTER TABLE chore_assignments ADD CONSTRAINT chore_assignments_handed_reason_check
    CHECK (handed_reason IN ('away', 'leaving')) NOT VALID;
