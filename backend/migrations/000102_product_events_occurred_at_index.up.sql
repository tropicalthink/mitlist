-- The nightly retention job deletes product events older than 13 months by
-- occurred_at alone; the existing indexes lead with name or user_id, so
-- without this one every batch would scan the table.
-- One statement: the pgx migration driver sends a whole file in one batch and
-- PostgreSQL forbids concurrent index creation in a transaction block.
CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_product_events_occurred_at
    ON product_events (occurred_at);
