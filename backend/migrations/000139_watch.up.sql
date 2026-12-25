-- What mitlist needs from outside, and whether people still get in
-- (internal/watch). No address, token, name or message is ever kept here.

-- Each server's own view of each service it uses; rewritten every minute or
-- two, so an old row is a server that is gone.
CREATE TABLE IF NOT EXISTS service_states (
    service      TEXT NOT NULL,
    node         TEXT NOT NULL,
    down         BOOLEAN NOT NULL DEFAULT FALSE,
    kind         TEXT NOT NULL DEFAULT '',
    failures     INTEGER NOT NULL DEFAULT 0,
    last_ok_at   TIMESTAMPTZ,
    last_fail_at TIMESTAMPTZ,
    seen_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (service, node)
);

-- One row per outage, however many servers see it. The two reports wait here
-- until they are sent, so a restart loses neither.
CREATE TABLE IF NOT EXISTS outages (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    service         TEXT NOT NULL,
    kind            TEXT NOT NULL,
    opened_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_fail_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    closed_at       TIMESTAMPTZ,
    reported_at     TIMESTAMPTZ,
    end_reported_at TIMESTAMPTZ,
    report_lease    TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_outages_open ON outages (service) WHERE closed_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_outages_unreported ON outages (opened_at)
    WHERE reported_at IS NULL OR (closed_at IS NOT NULL AND end_reported_at IS NULL);

-- How many people tried a way in and how many got through, by the hour.
CREATE TABLE IF NOT EXISTS gate_counts (
    gate   TEXT NOT NULL,
    hour   TIMESTAMPTZ NOT NULL,
    passed INTEGER NOT NULL DEFAULT 0,
    failed INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (gate, hour)
);

-- How far each way in has moved from what is usual there.
CREATE TABLE IF NOT EXISTS gate_states (
    gate           TEXT PRIMARY KEY,
    score          DOUBLE PRECISION NOT NULL DEFAULT 0,
    last_tried_at  TIMESTAMPTZ,
    last_passed_at TIMESTAMPTZ
);
