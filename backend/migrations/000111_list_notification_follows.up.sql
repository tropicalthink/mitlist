-- Big households (plans/067, D-59): past eight members a list's digests go
-- once an hour at most, and only to the members who follow the list. A
-- member follows a list they have opened or added to (opened_at), unless they
-- set "Notify me" themselves (notify: true or false wins).
CREATE TABLE IF NOT EXISTS list_notification_follows (
    list_id UUID NOT NULL REFERENCES lists(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    opened_at TIMESTAMPTZ,
    notify BOOLEAN,
    PRIMARY KEY (list_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_list_notification_follows_user
    ON list_notification_follows (user_id);

-- When a big house's list last had a digest, so the next waits an hour.
ALTER TABLE lists ADD COLUMN IF NOT EXISTS digest_sent_at TIMESTAMPTZ;
