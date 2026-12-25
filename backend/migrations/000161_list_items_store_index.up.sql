-- It only ever served to find the live items of a list (nothing asks for a
-- shop's items), which 000160's index does too.
SET lock_timeout = '2s';
DROP INDEX IF EXISTS idx_list_items_store;
