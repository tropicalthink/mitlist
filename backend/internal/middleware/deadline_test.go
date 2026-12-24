package middleware

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
)

// A phone that hangs up ends what it was reading, and nothing it was saving:
// the change was saved without its notification or the next turn, and its
// next try left those out as already done.
func TestDeadline_AChangeOutlivesThePhoneThatSentIt(t *testing.T) {
	for method, goesOn := range map[string]bool{
		http.MethodGet: false, http.MethodPost: true, http.MethodPut: true, http.MethodPatch: true, http.MethodDelete: true,
	} {
		phone, hangUp := context.WithCancel(context.Background())
		var still error
		handler := Deadline(time.Minute)(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
			hangUp()
			still = r.Context().Err()
			_, bounded := r.Context().Deadline()
			assert.True(t, bounded, method)
		}))
		handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(method, "/api/v1/expenses", nil).WithContext(phone))
		assert.Equal(t, goesOn, still == nil, method)
	}
}
