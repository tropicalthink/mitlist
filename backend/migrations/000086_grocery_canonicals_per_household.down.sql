ALTER TABLE item_aliases DROP CONSTRAINT item_aliases_canonical_item_fkey;
ALTER TABLE store_aisles DROP CONSTRAINT store_aisles_canonical_item_fkey;
ALTER TABLE item_cooccurrence
    DROP CONSTRAINT item_cooccurrence_item_a_fkey,
    DROP CONSTRAINT item_cooccurrence_item_b_fkey;
ALTER TABLE purchase_history DROP CONSTRAINT purchase_history_canonical_item_fkey;
ALTER TABLE corrections DROP CONSTRAINT corrections_resolved_canonical_item_fkey;

-- Keep the oldest row per id; the other households' references point at it again.
DELETE FROM canonical_items a
USING canonical_items b
WHERE a.id = b.id
  AND (a.created_at, a.group_id) > (b.created_at, b.group_id);

ALTER TABLE canonical_items DROP CONSTRAINT canonical_items_pkey;
ALTER TABLE canonical_items ADD PRIMARY KEY (id);

UPDATE list_items SET canonical_item_id = NULL
WHERE canonical_item_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM canonical_items c WHERE c.id = list_items.canonical_item_id);

ALTER TABLE item_aliases ADD CONSTRAINT item_aliases_canonical_item_id_fkey
    FOREIGN KEY (canonical_item_id) REFERENCES canonical_items(id) ON DELETE CASCADE;
ALTER TABLE store_aisles ADD CONSTRAINT store_aisles_canonical_item_id_fkey
    FOREIGN KEY (canonical_item_id) REFERENCES canonical_items(id) ON DELETE CASCADE;
ALTER TABLE item_cooccurrence
    ADD CONSTRAINT item_cooccurrence_item_a_id_fkey
        FOREIGN KEY (item_a_id) REFERENCES canonical_items(id) ON DELETE CASCADE,
    ADD CONSTRAINT item_cooccurrence_item_b_id_fkey
        FOREIGN KEY (item_b_id) REFERENCES canonical_items(id) ON DELETE CASCADE;
ALTER TABLE purchase_history ADD CONSTRAINT purchase_history_canonical_item_id_fkey
    FOREIGN KEY (canonical_item_id) REFERENCES canonical_items(id) ON DELETE SET NULL;
ALTER TABLE corrections ADD CONSTRAINT corrections_resolved_canonical_item_id_fkey
    FOREIGN KEY (resolved_canonical_item_id) REFERENCES canonical_items(id) ON DELETE SET NULL;
ALTER TABLE list_items ADD CONSTRAINT list_items_canonical_item_id_fkey
    FOREIGN KEY (canonical_item_id) REFERENCES canonical_items(id) ON DELETE SET NULL;
