-- The grocery delta reads global canonical items in version order on every
-- page. Kept as a one-statement migration because the pgx migration driver
-- sends a whole file in one batch and PostgreSQL forbids concurrent index
-- creation in a transaction block.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_canonical_items_global_version
    ON canonical_items (version) WHERE is_global;
