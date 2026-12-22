package api

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/require"
)

// The database's trouble asks the phone to try again; the server's own bugs
// and the request's faults do not.
func TestDatabaseTroubleIsAnswered503(t *testing.T) {
	refused := func() error {
		_, err := pgconn.Connect(context.Background(), "postgres://x:x@127.0.0.1:1/x?sslmode=disable&connect_timeout=1")
		return err
	}()
	require.Error(t, refused)
	pg := func(code string) error { return &pgconn.PgError{Code: code} }
	for name, err := range map[string]error{
		"refused": refused, "too many connections": pg("53300"), "shutting down": pg("57P01"), "starting": pg("57P03"),
		"statement timeout": pg("57014"), "deadlock": pg("40P01"), "serialization": pg("40001"),
		"demoted to standby": pg("25006"), "disk full": pg("53100"), "deadline": context.DeadlineExceeded,
	} {
		rec := httptest.NewRecorder()
		WriteError(rec, fmt.Errorf("create expense: %w", err))
		require.Equal(t, http.StatusServiceUnavailable, rec.Code, name)
		require.NotEmpty(t, rec.Header().Get("Retry-After"), name)
		require.Contains(t, rec.Body.String(), `"error":"unavailable"`, name)
	}
	for name, want := range map[error]int{
		pg("23505"): 409, pg("42703"): 500, pg("23503"): 500, errors.New("nil map"): 500, ErrUnauthorized: 401,
	} {
		rec := httptest.NewRecorder()
		WriteError(rec, name)
		require.Equal(t, want, rec.Code, "%v", name)
	}
}
