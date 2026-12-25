package services

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// The browser that fetches for us follows redirects on its own. A page it
// ended on that is not a public one is not read.
func TestFlareSolverrPageMustBePublic(t *testing.T) {
	ended := ""
	solver := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode(map[string]any{
			"status": "ok",
			"solution": map[string]any{
				"url": ended, "status": 200,
				"response": "<html><head><title>Soup</title></head><body>2 carrots</body></html>",
			},
		})
	}))
	defer solver.Close()
	svc := NewRecipeScrapingService()
	svc.flareSolverURL = solver.URL

	for _, where := range []string{
		"http://169.254.169.254/latest/meta-data/",
		"http://127.0.0.1:8000/internal/debug",
		"http://10.0.0.7/admin",
		"http://[::1]/",
		"http://[64:ff9b::a00:1]/",
		"http://localhost/",
		"file:///etc/hostname",
		"view-source:http://93.184.216.34/",
	} {
		ended = where
		body, _, err := svc.fetchViaFlareSolverr(context.Background(), "https://93.184.216.34/recipe")
		assert.Error(t, err, where)
		assert.Empty(t, body, where)
	}

	ended = "https://93.184.216.34/recipe/soup"
	body, final, err := svc.fetchViaFlareSolverr(context.Background(), "https://93.184.216.34/recipe")
	require.NoError(t, err)
	assert.Contains(t, body, "Soup")
	assert.Equal(t, ended, final)

	// No address in the answer: it is the page that was asked for.
	ended = ""
	_, final, err = svc.fetchViaFlareSolverr(context.Background(), "https://93.184.216.34/recipe")
	require.NoError(t, err)
	assert.Equal(t, "https://93.184.216.34/recipe", final)
}
