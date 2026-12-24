package api

import (
	"net/http"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/assert"
)

// An item added to a list a housemate has just deleted is answered as the
// list being gone, not as the server failing. Deleting what something still
// needs stays the server's own mistake.
func TestWriteUnderAJustDeletedParentIsNotFound(t *testing.T) {
	gone := &pgconn.PgError{Code: "23503", Detail: `Key (list_id)=(1) is not present in table "lists".`}
	assert.Equal(t, http.StatusNotFound, HTTPStatusForError(gone))
	assert.Equal(t, "not_found", CodeForError(gone))
	needed := &pgconn.PgError{Code: "23503", Detail: `Key (id)=(1) is still referenced from table "list_items".`}
	assert.Equal(t, http.StatusInternalServerError, HTTPStatusForError(needed))
}
