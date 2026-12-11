-- A member away from home for a run of days (the household's dates, both
-- ends included). While away, chore rotations pass over them, their turns
-- due in the range go to a housemate, and reminders and the weekly summary
-- stay quiet for them. Past ranges are kept: "whoever has done least"
-- counts the days each member was home (plans/064).
CREATE TABLE member_away (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    group_id UUID NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    starts_on DATE NOT NULL,
    ends_on DATE NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT member_away_range CHECK (ends_on >= starts_on)
);

CREATE INDEX idx_member_away_group_ends ON member_away (group_id, ends_on);
