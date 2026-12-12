-- People who left a household used to keep their claims on its list items
-- and the dinners they were down to cook. Leaving lets go of both now
-- (releaseFormerMembersHolds in group_repo.go); these statements do the same
-- for everyone who left before: a claim on an item still to buy, and a
-- dinner from the household's today on, held by someone who is no longer a
-- member.
UPDATE list_items li
SET claimed_by = NULL, claimed_at = NULL, updated_at = now()
FROM lists l
WHERE li.list_id = l.id AND li.claimed_by IS NOT NULL
  AND NOT li.checked AND li.deleted_at IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM group_memberships gm
    WHERE gm.group_id = l.group_id AND gm.user_id = li.claimed_by AND gm.left_at IS NULL
  );

UPDATE meal_plans mp
SET cook_user_id = NULL, updated_at = now()
WHERE mp.cook_user_id IS NOT NULL
  AND mp.date >= (now() AT TIME ZONE household_time_zone(mp.group_id))::date
  AND NOT EXISTS (
    SELECT 1 FROM group_memberships gm
    WHERE gm.group_id = mp.group_id AND gm.user_id = mp.cook_user_id AND gm.left_at IS NULL
  );
