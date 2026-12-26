-- The plan learns from what a household does: an offer about a chore is made
-- once, and one waved away is kept here so nobody is asked again; when one was
-- last answered keeps the next one waiting.
-- And a turn that was given to someone, or taken over, says so, beside those
-- passed on for time away (000137).
SET lock_timeout = '60s';
ALTER TABLE chores ADD COLUMN IF NOT EXISTS offers_declined TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE chores ADD COLUMN IF NOT EXISTS offer_answered_at TIMESTAMPTZ;
ALTER TABLE chore_assignments DROP CONSTRAINT IF EXISTS chore_assignments_handed_reason_check;
ALTER TABLE chore_assignments ADD CONSTRAINT chore_assignments_handed_reason_check
    CHECK (handed_reason IN ('away', 'leaving', 'given', 'taken')) NOT VALID;
