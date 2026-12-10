package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"
)

// Every runtime profile the index links to answers, allocs included.
func TestPprof_ServesEveryProfile(t *testing.T) {
	t.Setenv("ADMIN_USER", "admin")
	t.Setenv("ADMIN_PASS", "secret")
	r := chi.NewRouter()
	r.Mount("/debug/pprof", NewPprofHandler())
	for _, profile := range []string{"allocs", "heap", "goroutine", "block", "mutex", "threadcreate"} {
		req := httptest.NewRequest(http.MethodGet, "/debug/pprof/"+profile+"?debug=1", nil)
		req.SetBasicAuth("admin", "secret")
		rec := httptest.NewRecorder()
		r.ServeHTTP(rec, req)
		require.Equal(t, http.StatusOK, rec.Code, profile)
	}
}
