-- Mails and pushes that must reach someone (services/letters.go): written
-- down before anyone is told they are on their way, so an outage, a crash or
-- a restart of either server loses none. Never holds a code, and an address
-- only until the letter is first worked on.
CREATE TABLE IF NOT EXISTS letters (
    id           UUID PRIMARY KEY,
    kind         TEXT NOT NULL CHECK (kind IN
        ('signup', 'resend', 'upgrade', 'reset', 'moved_out', 'claim_told', 'push', 'email')),
    -- The sign-up claim or the notification it is about.
    subject_id   UUID,
    user_id      UUID REFERENCES users(id) ON DELETE CASCADE,
    group_id     UUID REFERENCES groups(id) ON DELETE CASCADE,
    language     TEXT NOT NULL DEFAULT '',
    data         JSONB NOT NULL DEFAULT '{}',
    state        TEXT NOT NULL DEFAULT 'waiting' CHECK (state IN ('waiting', 'sent', 'dropped')),
    -- Why it is still waiting or was dropped, in one word.
    trouble      TEXT NOT NULL DEFAULT '',
    attempts     INTEGER NOT NULL DEFAULT 0,
    -- Which code of this letter's own series is out, and since when.
    generation   INTEGER NOT NULL DEFAULT 0,
    code_at      TIMESTAMPTZ,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    due_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    useful_until TIMESTAMPTZ NOT NULL,
    -- One server works on a letter at a time; a lease that runs out is a
    -- server that died.
    lease        UUID,
    leased_until TIMESTAMPTZ,
    done_at      TIMESTAMPTZ,
    -- Whether its sign-up was looked at for the share of codes that work.
    judged       BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE INDEX IF NOT EXISTS idx_letters_due ON letters (due_at) WHERE state = 'waiting';
CREATE INDEX IF NOT EXISTS idx_letters_subject ON letters (subject_id) WHERE state = 'waiting';
CREATE INDEX IF NOT EXISTS idx_letters_done ON letters (done_at) WHERE done_at IS NOT NULL;
