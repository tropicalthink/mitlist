package handlers

import (
	"bytes"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/rs/zerolog"
	"github.com/rs/zerolog/log"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	appcheckservice "github.com/mitlist-app/mitlist/internal/services/appcheck"
	turnstileservice "github.com/mitlist-app/mitlist/internal/services/turnstile"
)

// answers is an HTTP client that never leaves the test.
type answers func(*http.Request) (*http.Response, error)

func (f answers) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// Who gets in as a guest where browsers prove themselves to Turnstile and
// phones to App Check: the proof that does not hold is a 401, a check that
// cannot be asked is a 503 the app tries again, and the log says which.
func TestCreateGuest_WhatTheCheckSays(t *testing.T) {
	clearTables(t)
	away := &http.Client{Transport: answers(func(*http.Request) (*http.Response, error) {
		return nil, errors.New("no route")
	})}
	cloudflare := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = r.ParseForm()
		_ = json.NewEncoder(w).Encode(map[string]any{"success": r.PostForm.Get("response") == "good"})
	}))
	defer cloudflare.Close()
	browsers := turnstileservice.NewForTesting("s", cloudflare.URL, cloudflare.Client())
	phones := appcheckservice.NewForTesting("1", "https://keys.test", away)

	for _, tc := range []struct {
		name          string
		turnstile     *turnstileservice.Verifier
		appCheck      *appcheckservice.Verifier
		header, value string
		want          int
		logged        string
	}{
		{"a browser with its proof", browsers, phones, "X-Mitlist-Turnstile", "good", http.StatusCreated, ""},
		{"a browser without", browsers, phones, "X-Mitlist-Turnstile", "bad", http.StatusUnauthorized, `"check":"turnstile"`},
		{"a phone where phones are not checked", browsers, nil, "X-Firebase-AppCheck", "token", http.StatusUnauthorized, `"sent_app_check":true`},
		{"Google cannot be asked", browsers, phones, "X-Firebase-AppCheck", "token", http.StatusServiceUnavailable, `"unavailable":true`},
		{"Cloudflare cannot be asked", turnstileservice.NewForTesting("s", "https://cf.test", away), nil, "X-Mitlist-Turnstile", "good", http.StatusServiceUnavailable, `"unavailable":true`},
		{"no proof where only phones are checked", nil, phones, "", "", http.StatusUnauthorized, "token is missing"},
		{"a server that checks nobody", nil, nil, "", "", http.StatusCreated, ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			router, h, _ := newAuthRouterWithConfig(t, testCfg)
			h.turnstile, h.appCheck = tc.turnstile, tc.appCheck
			req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/guest", nil)
			if tc.header != "" {
				req.Header.Set(tc.header, tc.value)
			}
			rec := httptest.NewRecorder()
			var logs bytes.Buffer
			before := log.Logger
			log.Logger = zerolog.New(&logs)
			router.ServeHTTP(rec, req)
			log.Logger = before
			require.Equal(t, tc.want, rec.Code, rec.Body.String())
			if tc.logged != "" {
				assert.Contains(t, logs.String(), "guest refused")
				assert.Contains(t, logs.String(), tc.logged)
				assert.NotContains(t, logs.String(), "192.0.2.1", "no address in the log")
			}
			if tc.want == http.StatusServiceUnavailable {
				assert.NotEmpty(t, rec.Header().Get("Retry-After"))
			}
		})
	}
}
