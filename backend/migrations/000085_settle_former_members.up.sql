-- Deleting an account, or retiring a locked guest, used to leave its
-- household memberships active: the tombstone stayed on the roster, counted
-- toward the member limit, kept chore turns, and a household whose only admin
-- it was could no longer be renamed, managed or deleted. End those
-- memberships as of the deletion, then give every household left without an
-- admin to its longest-standing remaining member, as leaving does now.
UPDATE group_memberships gm
SET left_at = u.deleted_at
FROM users u
WHERE u.id = gm.user_id AND u.deleted_at IS NOT NULL AND gm.left_at IS NULL;

UPDATE group_memberships gm SET role = 'admin'
FROM (
    SELECT DISTINCT ON (group_id) id, group_id
    FROM group_memberships
    WHERE left_at IS NULL
    ORDER BY group_id, joined_at, user_id
) heir
WHERE gm.id = heir.id
  AND NOT EXISTS (
    SELECT 1 FROM group_memberships a
    WHERE a.group_id = heir.group_id AND a.left_at IS NULL AND a.role = 'admin'
  );
