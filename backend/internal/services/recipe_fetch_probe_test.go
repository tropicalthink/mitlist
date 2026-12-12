package services

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/mitlist-app/mitlist/internal/security"
)

// TestRecipeFetchProbe fetches every corpus URL once, live, the way the
// server's first attempt does (one browser identity, no retries), and records
// how long the page took and why it failed. It reaches public sites, so it
// only runs when RECIPE_FETCH_PROBE names the output file; run it rarely.
func TestRecipeFetchProbe(t *testing.T) {
	out := os.Getenv("RECIPE_FETCH_PROBE")
	if out == "" {
		t.Skip("live probe: set RECIPE_FETCH_PROBE=<output file>")
	}
	var entries []corpusEntry
	readJSONFile(t, filepath.Join("testdata", "recipes", "corpus.json"), &entries)
	svc := NewRecipeScrapingService()
	type row struct {
		ID      string `json:"id"`
		Site    string `json:"site"`
		Outcome string `json:"outcome"`
		FetchMS int64  `json:"fetch_ms"`
		ParseMS int64  `json:"parse_ms"`
		Bytes   int    `json:"bytes"`
		Detail  string `json:"detail,omitempty"`
	}
	var rows []row
	for _, e := range entries {
		r := row{ID: e.ID, Site: e.Site}
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		start := time.Now()
		validated, err := security.ValidateAndResolveURL(ctx, e.URL)
		var body, final string
		if err == nil {
			body, final, _, err = svc.fetchOnce(ctx, validated, scraperUserAgents[0])
		}
		r.FetchMS = time.Since(start).Milliseconds()
		cancel()
		switch {
		case err == nil:
			r.Bytes = len(body)
			ps := time.Now()
			got, perr := svc.scrapeHTML(body, final)
			r.ParseMS = time.Since(ps).Milliseconds()
			if perr != nil || got == nil || len(got.Ingredients) == 0 {
				r.Outcome = "no_recipe"
			} else {
				r.Outcome = "ok"
			}
		case strings.Contains(err.Error(), "http 403"), strings.Contains(err.Error(), "http 429"),
			strings.Contains(err.Error(), "http 503"), strings.Contains(err.Error(), "bot protection"):
			r.Outcome, r.Detail = "blocked", err.Error()
		case strings.Contains(err.Error(), "deadline"), strings.Contains(err.Error(), "Timeout"):
			r.Outcome, r.Detail = "timeout", err.Error()
		default:
			r.Outcome, r.Detail = "error", err.Error()
		}
		rows = append(rows, r)
		t.Logf("%-22s %-9s fetch %5dms parse %4dms %s", r.ID, r.Outcome, r.FetchMS, r.ParseMS, r.Detail)
		time.Sleep(time.Second)
	}
	b, _ := json.MarshalIndent(rows, "", " ")
	if err := os.WriteFile(out, b, 0o644); err != nil {
		t.Fatal(err)
	}
}
