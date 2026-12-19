-- When the guest cleanup retired a guest (locked 180 days, then anonymized).
-- Once anonymized such an account looks like any deleted one; the abandoned
-- household cleanup deletes only households whose every member, past and
-- present, is a guest retired here. Guests retired before this column
-- existed stay unmarked, so their households are kept.
ALTER TABLE users ADD COLUMN guest_retired_at TIMESTAMPTZ;
