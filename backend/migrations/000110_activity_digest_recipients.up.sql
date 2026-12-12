-- An activity digest can be meant for some of the household only: an
-- expense notifies the people in it (payer and splits), not everyone. NULL
-- keeps the digest for the whole household, as every batch was before.
ALTER TABLE activity_notification_batches ADD COLUMN IF NOT EXISTS recipient_ids UUID[];
