package services

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"regexp"
	"sync"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/security"
)

// crawlerAgentRe matches the user agents of search-engine and link-preview
// crawlers.
var crawlerAgentRe = regexp.MustCompile(`(?i)bot\b|bot/|crawler|spider|slurp|facebookexternalhit|bingpreview|google|yandex|baidu`)

// A recipe page that refuses every fetch is asked again, but never by a
// fetcher that claims to be a search engine's crawler (D-44).
func TestRecipeFetch_NeverPosesAsACrawler(t *testing.T) {
	var mu sync.Mutex
	var agents []string
	page := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		agents = append(agents, r.UserAgent())
		mu.Unlock()
		w.WriteHeader(http.StatusForbidden)
	}))
	defer page.Close()
	u, err := url.Parse(page.URL + "/recipe")
	require.NoError(t, err)

	svc := NewRecipeScrapingService()
	svc.flareSolverURL = ""
	_, _, err = svc.fetchHTML(context.Background(), &security.ValidatedURL{URL: u, Port: u.Port()})
	require.Error(t, err)

	mu.Lock()
	defer mu.Unlock()
	require.NotEmpty(t, agents)
	for _, agent := range agents {
		assert.NotRegexp(t, crawlerAgentRe, agent)
	}
}
