-- The inbox is read through idx_notifications_user_created and the badge
-- through idx_notifications_user_id_read, which both begin with the person
-- (plans/074). One change in a big household writes a row for each housemate.
SET lock_timeout = '2s';
DROP INDEX IF EXISTS idx_notifications_user_id,
    idx_notifications_user_group_created;
