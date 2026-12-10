package fx

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// frankfurterLike answers like https://api.frankfurter.dev: rates live under
// /v1 and every other path is a 404.
func frankfurterLike(t *testing.T) *httptest.Server {
	t.Helper()
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/latest", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprintf(w, `{"amount":1.0,"base":%q,"date":"2026-12-08","rates":{%q:1.08}}`, r.URL.Query().Get("from"), r.URL.Query().Get("to"))
	})
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusNotFound)
		fmt.Fprint(w, `{"message":"not found"}`)
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	return srv
}

// A feed URL that serves no rates is reported with what it answered, so a
// wrong FX_RATE_API_URL reaches the server log instead of every rate quietly
// reading as unavailable. The documented URL, with its /v1, passes.
func TestCheckProviderReportsAURLThatServesNoRates(t *testing.T) {
	srv := frankfurterLike(t)
	ctx := context.Background()

	err := NewRateService(NewFrankfurterProvider(srv.URL, ""), true).CheckProvider(ctx)
	if err == nil || !strings.Contains(err.Error(), "404") {
		t.Fatalf("a base URL without /v1 must be reported with its 404, got %v", err)
	}
	if err := NewRateService(NewFrankfurterProvider(srv.URL+"/v1", ""), true).CheckProvider(ctx); err != nil {
		t.Fatalf("the documented URL shape serves rates, got %v", err)
	}
	if err := NewRateService(nil, false).CheckProvider(ctx); err != nil {
		t.Fatalf("a disabled feed has nothing to check, got %v", err)
	}
}
