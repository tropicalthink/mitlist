-- Deleting a planned meal frees the lines bought for it (000127's ON DELETE
-- SET NULL): this index finds them instead of reading every list item.
-- Built concurrently, in a file of its own, so list writes go on meanwhile.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_for_meal_plan
    ON list_items (for_meal_plan_id) WHERE for_meal_plan_id IS NOT NULL;
