package middleware

import (
	"compress/gzip"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestGzip(t *testing.T) {
	long := `{"items":"` + strings.Repeat("milk ", 1000) + `"}`
	json := func(status int, parts ...string) http.HandlerFunc {
		return func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(status)
			for _, part := range parts {
				_, _ = io.WriteString(w, part)
			}
		}
	}
	for _, c := range []struct {
		name, accept string
		handler      http.HandlerFunc
		status       int
		body         string
		packed       bool
	}{
		{"long", "gzip", json(201, long), 201, long, true},
		{"in small pieces", "br, gzip;q=0.8", json(200, strings.SplitAfter(long, " ")...), 200, long, true},
		{"fits in a packet", "gzip", json(404, `{"error":"not_found"}`), 404, `{"error":"not_found"}`, false},
		{"not asked for", "", json(200, long), 200, long, false},
		{"refused", "gzip;q=0", json(200, long), 200, long, false},
		{"nothing in it", "gzip", json(204), 204, "", false},
		{"unchanged", "gzip", json(304), 304, "", false},
		{"only a status", "gzip", json(202), 202, "", false},
		{"not JSON", "gzip", func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "text/calendar")
			_, _ = io.WriteString(w, long)
		}, 200, long, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodGet, "/", nil)
			r.Header.Set("Accept-Encoding", c.accept)
			rec := httptest.NewRecorder()
			Gzip(c.handler).ServeHTTP(rec, r)
			assert.Equal(t, c.status, rec.Code)
			body := io.Reader(rec.Body)
			if c.packed {
				assert.Equal(t, "gzip", rec.Header().Get("Content-Encoding"))
				assert.Equal(t, "Accept-Encoding", rec.Header().Get("Vary"))
				assert.Less(t, rec.Body.Len(), 200)
				var err error
				body, err = gzip.NewReader(rec.Body)
				require.NoError(t, err)
			} else {
				assert.Empty(t, rec.Header().Get("Content-Encoding"))
			}
			got, err := io.ReadAll(body)
			require.NoError(t, err)
			assert.Equal(t, c.body, string(got))
		})
	}
}

// A handler that panics after it began its answer: the answer is the error,
// not a 200 with half of what it meant to say.
func TestGzipDropsAnAnswerThatPanicked(t *testing.T) {
	r := httptest.NewRequest(http.MethodGet, "/", nil)
	r.Header.Set("Accept-Encoding", "gzip")
	rec := httptest.NewRecorder()
	Recovery(Gzip(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"half":`)
		panic("boom")
	}))).ServeHTTP(rec, r)
	assert.Equal(t, http.StatusInternalServerError, rec.Code)
	assert.NotContains(t, rec.Body.String(), "half")
}
