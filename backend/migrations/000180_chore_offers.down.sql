SET lock_timeout = '60s';
UPDATE chore_assignments SET handed_from = NULL, handed_reason = NULL WHERE handed_reason IN ('given', 'taken');
ALTER TABLE chore_assignments DROP CONSTRAINT IF EXISTS chore_assignments_handed_reason_check;
ALTER TABLE chore_assignments ADD CONSTRAINT chore_assignments_handed_reason_check
    CHECK (handed_reason IN ('away', 'leaving')) NOT VALID;
ALTER TABLE chores DROP COLUMN IF EXISTS offer_answered_at;
ALTER TABLE chores DROP COLUMN IF EXISTS offers_declined;
