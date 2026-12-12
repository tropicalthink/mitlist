-- D-62: a repeating expense split equally between everyone follows the
-- household: whoever lives there when it runs shares it. split_everyone
-- marks such a rule; the app sets nothing, the server works it out as a rule
-- is saved (an equal split naming everyone living there).
ALTER TABLE recurring_expenses ADD COLUMN IF NOT EXISTS split_everyone BOOLEAN NOT NULL DEFAULT false;

-- Existing rules: an equal split naming everyone who lived there when the
-- rule was made. Someone who moved in later does not count against it;
-- someone living there then and left out was left out on purpose.
UPDATE recurring_expenses r
SET split_everyone = true
WHERE r.split_mode IN ('equal', 'evenly')
  AND jsonb_array_length(r.split_inputs) > 0
  AND NOT EXISTS (
      SELECT 1 FROM group_memberships gm
      WHERE gm.group_id = r.group_id
        AND gm.role IN ('admin', 'member')
        AND gm.joined_at <= r.created_at
        AND (gm.left_at IS NULL OR gm.left_at > r.created_at)
        AND NOT r.split_inputs @> jsonb_build_array(jsonb_build_object('user_id', gm.user_id::text))
  );
