-- What the studio's back office may ask about people, and the daily counts it
-- is sent (internal/people). Empty, and never written, on a server that has
-- neither switched on.

-- What a person of the team says about somebody ("ours", "test"); it wins
-- over the rules and goes with the account.
CREATE TABLE IF NOT EXISTS people_labels (
    user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    label   TEXT NOT NULL CHECK (label IN ('real', 'test', 'spam', 'ours')),
    note    TEXT NOT NULL DEFAULT '' CHECK (char_length(note) <= 500),
    set_by  TEXT NOT NULL,
    set_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Who of the team looked at or did what, to whom and why. person_id is an
-- account or a sign-up still waiting for its code, so it references neither.
CREATE TABLE IF NOT EXISTS people_log (
    id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    asker     TEXT NOT NULL,
    action    TEXT NOT NULL,
    person_id UUID,
    why       TEXT NOT NULL DEFAULT '',
    outcome   TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS idx_people_log_person ON people_log (person_id, at DESC) WHERE person_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_people_log_at ON people_log (at);

-- One-time numbers of signed requests already answered, by either server.
CREATE TABLE IF NOT EXISTS people_nonces (
    nonce      TEXT PRIMARY KEY,
    expires_at TIMESTAMPTZ NOT NULL
);

-- Days whose counts arrived, so a day missed while down is sent later.
CREATE TABLE IF NOT EXISTS numbers_sent (
    day     DATE PRIMARY KEY,
    sent_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
