-- Someone who leaves lets go of the items they said they would get
-- (releaseFormerMembersHolds). Few items are ever claimed: this holds only
-- those, and 000156 drops the index that listed every item.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_list_items_claimed
    ON list_items (claimed_by) WHERE claimed_by IS NOT NULL;
