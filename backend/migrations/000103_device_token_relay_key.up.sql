-- A device's own key for pushes sent through the push relay (plans/056 2c).
-- The app makes a random 256-bit key per install and gives it only to its
-- own server, with its push token; the server seals each notification with
-- it, so the relay forwards text it cannot read. NULL: the app sent no key
-- (an older build), and the relay shows its placeholder only.
ALTER TABLE device_tokens
    ADD COLUMN IF NOT EXISTS relay_key BYTEA
        CHECK (relay_key IS NULL OR octet_length(relay_key) = 32);
