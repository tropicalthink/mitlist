-- Every tick, add and edit of a list item wrote an entry into each of these
-- (plans/074), and nothing asks for them: no query looks an item up by who
-- added it, by the thing it is or by when it was deleted, lists are read by
-- list_id through idx_list_items_store (the live items) and
-- idx_list_items_list_created (all of them), claims through
-- idx_list_items_claimed, and a list's priced items are few.
SET lock_timeout = '2s';
DROP INDEX IF EXISTS idx_list_items_list_id,
    idx_list_items_active_checked,
    idx_list_items_active_name_unit,
    idx_list_items_added_by,
    idx_list_items_canonical_item_id,
    idx_list_items_claimed_by,
    idx_list_items_deleted_at,
    idx_list_items_price;
