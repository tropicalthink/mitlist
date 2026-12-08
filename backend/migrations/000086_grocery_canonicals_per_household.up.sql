-- A canonical id names a grocery item, not a row. Catalog ids are a v5 UUID of
-- the item's slug and are the same in every household, so keyed by id alone the
-- first household to send one owned the row: every other household's aliases,
-- aisles and bought-together pairs hung on it, were left out of their graph
-- delta, and went with it when that household was deleted. Each household now
-- keeps its own row per canonical id it uses, catalog or locally minted, so the
-- server never has to tell the two apart and no household owns another's row.

ALTER TABLE item_aliases DROP CONSTRAINT item_aliases_canonical_item_id_fkey;
ALTER TABLE store_aisles DROP CONSTRAINT store_aisles_canonical_item_id_fkey;
ALTER TABLE item_cooccurrence
    DROP CONSTRAINT item_cooccurrence_item_a_id_fkey,
    DROP CONSTRAINT item_cooccurrence_item_b_id_fkey;
ALTER TABLE purchase_history DROP CONSTRAINT purchase_history_canonical_item_id_fkey;
ALTER TABLE corrections DROP CONSTRAINT corrections_resolved_canonical_item_id_fkey;
-- A list item has no household column to pair with its canonical id; the id
-- stays as the item's identity in the catalog or the household graph.
ALTER TABLE list_items DROP CONSTRAINT list_items_canonical_item_id_fkey;

ALTER TABLE canonical_items DROP CONSTRAINT canonical_items_pkey;
ALTER TABLE canonical_items ADD PRIMARY KEY (group_id, id);

-- Give each household its own copy of every canonical row it references that
-- another household owns, stamped with a new version so its devices pull it.
WITH refs AS (
    SELECT group_id, canonical_item_id AS id FROM item_aliases
    UNION SELECT group_id, canonical_item_id FROM store_aisles
    UNION SELECT group_id, item_a_id FROM item_cooccurrence
    UNION SELECT group_id, item_b_id FROM item_cooccurrence
    UNION SELECT group_id, canonical_item_id FROM purchase_history WHERE canonical_item_id IS NOT NULL
    UNION SELECT group_id, resolved_canonical_item_id FROM corrections WHERE resolved_canonical_item_id IS NOT NULL
), missing AS (
    SELECT r.group_id, r.id
    FROM refs r
    WHERE NOT EXISTS (SELECT 1 FROM canonical_items c WHERE c.group_id = r.group_id AND c.id = r.id)
), bumped AS (
    INSERT INTO grocery_versions (group_id, current_version)
    SELECT DISTINCT group_id, 1 FROM missing
    ON CONFLICT (group_id) DO UPDATE
        SET current_version = grocery_versions.current_version + 1,
            updated_at = now()
    RETURNING group_id, current_version
)
INSERT INTO canonical_items
    (id, group_id, name_de, name_en, category, default_unit, is_global, version, created_at, updated_at)
SELECT DISTINCT ON (m.group_id, m.id)
       m.id, m.group_id, c.name_de, c.name_en, c.category, c.default_unit, false, b.current_version, now(), now()
FROM missing m
JOIN canonical_items c ON c.id = m.id
JOIN bumped b ON b.group_id = m.group_id
ORDER BY m.group_id, m.id, c.created_at;

ALTER TABLE item_aliases ADD CONSTRAINT item_aliases_canonical_item_fkey
    FOREIGN KEY (group_id, canonical_item_id) REFERENCES canonical_items (group_id, id) ON DELETE CASCADE;
ALTER TABLE store_aisles ADD CONSTRAINT store_aisles_canonical_item_fkey
    FOREIGN KEY (group_id, canonical_item_id) REFERENCES canonical_items (group_id, id) ON DELETE CASCADE;
ALTER TABLE item_cooccurrence
    ADD CONSTRAINT item_cooccurrence_item_a_fkey
        FOREIGN KEY (group_id, item_a_id) REFERENCES canonical_items (group_id, id) ON DELETE CASCADE,
    ADD CONSTRAINT item_cooccurrence_item_b_fkey
        FOREIGN KEY (group_id, item_b_id) REFERENCES canonical_items (group_id, id) ON DELETE CASCADE;
-- Canonical rows go only with their household, which takes these rows too.
ALTER TABLE purchase_history ADD CONSTRAINT purchase_history_canonical_item_fkey
    FOREIGN KEY (group_id, canonical_item_id) REFERENCES canonical_items (group_id, id);
ALTER TABLE corrections ADD CONSTRAINT corrections_resolved_canonical_item_fkey
    FOREIGN KEY (group_id, resolved_canonical_item_id) REFERENCES canonical_items (group_id, id);
