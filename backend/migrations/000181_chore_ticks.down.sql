ALTER TABLE chore_assignments DROP COLUMN IF EXISTS ticks;
ALTER TABLE chore_subtasks DROP COLUMN IF EXISTS ticked_at;
ALTER TABLE chore_subtasks DROP COLUMN IF EXISTS ticked_by;
