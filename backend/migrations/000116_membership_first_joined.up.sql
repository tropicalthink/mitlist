-- A member who left and came back keeps the day they first joined (D-55):
-- joined_at stays the current stay (chore turns, the admin hand-over and the
-- feed count from it), first_joined_at is set on a rejoin. NULL means the
-- current stay is the first.
ALTER TABLE group_memberships ADD COLUMN IF NOT EXISTS first_joined_at TIMESTAMPTZ;
