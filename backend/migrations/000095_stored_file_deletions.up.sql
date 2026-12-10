-- Files to delete once nothing can still write them. A household delete
-- cascades its attachment rows, but an upload whose signed URL is still valid
-- can land its file afterwards; its key waits here until the URL has expired.
CREATE TABLE stored_file_deletions (
    object_key   TEXT PRIMARY KEY,
    delete_after TIMESTAMPTZ NOT NULL
);

CREATE INDEX idx_stored_file_deletions_delete_after ON stored_file_deletions (delete_after);
