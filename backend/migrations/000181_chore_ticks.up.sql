-- The parts of a chore are to do again with each turn: a turn that ends keeps
-- which of them were ticked (ticks; empty for none, NULL for a turn that ended
-- before this), so that taking it back brings them back. And a tick says who
-- made it and when, which tells the household who is on a chore right now.
SET lock_timeout = '60s';
ALTER TABLE chore_subtasks ADD COLUMN IF NOT EXISTS ticked_by UUID REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE chore_subtasks ADD COLUMN IF NOT EXISTS ticked_at TIMESTAMPTZ;
ALTER TABLE chore_assignments ADD COLUMN IF NOT EXISTS ticks UUID[];
-- Ticks left standing from a turn that has ended since.
UPDATE chore_subtasks s SET completed = FALSE, updated_at = NOW()
WHERE s.completed AND EXISTS (
    SELECT 1 FROM chore_assignments a
    WHERE a.chore_id = s.chore_id AND a.status IN ('completed', 'skipped') AND a.completed_at > s.updated_at);
