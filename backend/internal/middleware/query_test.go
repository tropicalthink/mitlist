package middleware

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRejectNULQuery(t *testing.T) {
	ok := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusNoContent) })
	h := RejectNULQuery(ok)
	for target, want := range map[string]int{
		"/api/v1/recipes?q=%00":        http.StatusBadRequest,
		"/api/v1/recipes?q=soup%00":    http.StatusBadRequest,
		"/api/v1/products?%00=x":       http.StatusBadRequest,
		"/api/v1/recipes?q=soup":       http.StatusNoContent,
		"/api/v1/recipes?q=100%25":     http.StatusNoContent,
		"/api/v1/recipes?note=%2500ok": http.StatusNoContent,
		"/api/v1/recipes":              http.StatusNoContent,
	} {
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, httptest.NewRequest("GET", target, nil))
		if rec.Code != want {
			t.Errorf("%s: status %d, want %d", target, rec.Code, want)
		}
	}
}
