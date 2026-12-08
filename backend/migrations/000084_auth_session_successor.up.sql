-- The session a rotation replaced this one with, so a retry of the token the
-- rotation just consumed can be told from a replay of an older one.
ALTER TABLE auth_sessions ADD COLUMN replaced_by TEXT;
