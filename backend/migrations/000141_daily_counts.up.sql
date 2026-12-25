-- What the server did on each day, for the owner's numbers (internal/watch,
-- daily.go lists every "what" and "outcome"). Days are UTC. Both servers add
-- to the same rows. Only counts: nothing here is about a person. Kept for
-- good: a few dozen rows a day.
CREATE TABLE IF NOT EXISTS daily_counts (
    day     DATE NOT NULL,
    what    TEXT NOT NULL,
    outcome TEXT NOT NULL,
    count   BIGINT NOT NULL DEFAULT 0,
    PRIMARY KEY (day, what, outcome)
);
