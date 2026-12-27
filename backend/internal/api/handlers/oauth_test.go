package handlers

import (
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
)

func TestOAuth_GoogleCallback_MissingStateCookie(t *testing.T) {
	clearTables(t)
	h := NewOAuthHandler(testCfg, nil)
	r := chi.NewRouter()
	r.Post("/api/v1/auth/oauth/google/callback", h.PostGoogleCallback)

	rec := httptest.NewRecorder()
	req := httptest.NewRequest("POST", "/api/v1/auth/oauth/google/callback", strings.NewReader(`{"code":"c","redirect_uri":"http://localhost","state":"s"}`))
	req.Header.Set("Content-Type", "application/json")
	r.ServeHTTP(rec, req)

	require.Equal(t, http.StatusBadRequest, rec.Code)
	assert.Contains(t, rec.Body.String(), "invalid oauth state")

	cookies := rec.Result().Cookies()
	found := false
	for _, c := range cookies {
		if c.Name == "oauth_state" && c.MaxAge == -1 {
			found = true
			break
		}
	}
	assert.True(t, found, "oauth_state cookie should be cleared")
}

func TestOAuth_GoogleCallback_MismatchedState(t *testing.T) {
	clearTables(t)
	h := NewOAuthHandler(testCfg, nil)
	r := chi.NewRouter()
	r.Post("/api/v1/auth/oauth/google/callback", h.PostGoogleCallback)

	rec := httptest.NewRecorder()
	req := httptest.NewRequest("POST", "/api/v1/auth/oauth/google/callback", strings.NewReader(`{"code":"c","redirect_uri":"http://localhost","state":"request_state"}`))
	req.Header.Set("Content-Type", "application/json")
	req.AddCookie(&http.Cookie{Name: "oauth_state", Value: "cookie_state"})
	r.ServeHTTP(rec, req)

	require.Equal(t, http.StatusBadRequest, rec.Code)
	assert.Contains(t, rec.Body.String(), "invalid oauth state")
}

func TestOAuth_AppleCallback_MissingStateCookie(t *testing.T) {
	clearTables(t)
	h := NewOAuthHandler(testCfg, nil)
	r := chi.NewRouter()
	r.Post("/api/v1/auth/oauth/apple/callback", h.PostAppleCallback)

	rec := httptest.NewRecorder()
	req := httptest.NewRequest("POST", "/api/v1/auth/oauth/apple/callback", strings.NewReader(`{"code":"c","redirect_uri":"http://localhost","id_token":"i","state":"s"}`))
	req.Header.Set("Content-Type", "application/json")
	r.ServeHTTP(rec, req)

	require.Equal(t, http.StatusBadRequest, rec.Code)
	assert.Contains(t, rec.Body.String(), "invalid oauth state")

	cookies := rec.Result().Cookies()
	found := false
	for _, c := range cookies {
		if c.Name == "oauth_state" && c.MaxAge == -1 {
			found = true
			break
		}
	}
	assert.True(t, found, "oauth_state cookie should be cleared")
}

func TestOAuth_AppleCallback_MismatchedState(t *testing.T) {
	clearTables(t)
	h := NewOAuthHandler(testCfg, nil)
	r := chi.NewRouter()
	r.Post("/api/v1/auth/oauth/apple/callback", h.PostAppleCallback)

	rec := httptest.NewRecorder()
	req := httptest.NewRequest("POST", "/api/v1/auth/oauth/apple/callback", strings.NewReader(`{"code":"c","redirect_uri":"http://localhost","id_token":"i","state":"request_state"}`))
	req.Header.Set("Content-Type", "application/json")
	req.AddCookie(&http.Cookie{Name: "oauth_state", Value: "cookie_state"})
	r.ServeHTTP(rec, req)

	require.Equal(t, http.StatusBadRequest, rec.Code)
	assert.Contains(t, rec.Body.String(), "invalid oauth state")
}

// TestOAuth_AppleCallback_FormPost_UsesServerRedirectFlow verifies that Apple's
// response_mode=form_post callback (a form-encoded, cross-site POST) is routed
// through the server-side redirect flow rather than the JSON/SPA path: on a state
// mismatch it 302-redirects back to the client callback with an error, instead of
// returning a JSON 400.
func TestOAuth_AppleCallback_FormPost_UsesServerRedirectFlow(t *testing.T) {
	h := NewOAuthHandler(testCfg, nil)
	r := chi.NewRouter()
	r.Post("/api/v1/oauth/apple/callback", h.PostAppleCallback)

	form := url.Values{}
	form.Set("code", "c")
	form.Set("state", "request_state")

	rec := httptest.NewRecorder()
	req := httptest.NewRequest("POST", "/api/v1/oauth/apple/callback", strings.NewReader(form.Encode()))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	// The server-side flow needs the redirect cookie; a mismatched state cookie
	// forces the pre-login redirect-with-error branch (no service call).
	back := "mitlist:///auth/callback"
	req.AddCookie(&http.Cookie{
		Name:  "oauth_redirect_uri",
		Value: base64.URLEncoding.EncodeToString([]byte(back)),
	})
	req.AddCookie(&http.Cookie{Name: "oauth_state", Value: "cookie_state"})
	r.ServeHTTP(rec, req)

	require.Equal(t, http.StatusFound, rec.Code)
	loc := rec.Header().Get("Location")
	assert.Contains(t, loc, back)
	assert.Contains(t, loc, "error=invalid+oauth+state")
}

// The address a sign-in round trip ends on comes back in a cookie. One that
// is not on the allowlist is never redirected to, whatever else the request
// says: not with an error, and not with a sign-in.
func TestOAuth_Callback_OnlyRedirectsToAllowedAddresses(t *testing.T) {
	h := NewOAuthHandler(testCfg, nil)
	r := chi.NewRouter()
	r.Get("/api/v1/oauth/google/callback", h.GetGoogleCallback)
	r.Get("/api/v1/oauth/apple/callback", h.GetAppleCallback)
	r.Post("/api/v1/oauth/apple/callback", h.PostAppleCallback)

	for _, elsewhere := range []string{
		"https://elsewhere.example/auth/callback",
		strings.TrimRight(testCfg.FrontendURL, "/") + ".elsewhere.example/auth/callback",
		strings.TrimRight(testCfg.FrontendURL, "/") + "/auth/callback/../../elsewhere",
		"mitlist://elsewhere/auth/callback",
		"javascript:alert(1)",
	} {
		for _, query := range []string{"?state=s&error=access_denied", "?state=other&code=c", "?state=s&code=c"} {
			for _, path := range []string{"/api/v1/oauth/google/callback", "/api/v1/oauth/apple/callback"} {
				rec := httptest.NewRecorder()
				req := httptest.NewRequest("GET", path+query, nil)
				req.AddCookie(&http.Cookie{Name: "oauth_redirect_uri", Value: base64.URLEncoding.EncodeToString([]byte(elsewhere))})
				req.AddCookie(&http.Cookie{Name: "oauth_state", Value: "s"})
				r.ServeHTTP(rec, req)
				assert.Equal(t, http.StatusBadRequest, rec.Code, "%s %s%s", elsewhere, path, query)
				assert.Empty(t, rec.Header().Get("Location"), "%s %s%s", elsewhere, path, query)
			}
		}
	}
}

func TestOAuth_GetProviders_ReflectsConfiguration(t *testing.T) {
	cases := []struct {
		name string
		cfg  func() *config.Config
		want string
	}{
		{
			name: "none configured",
			cfg:  func() *config.Config { return &config.Config{} },
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "google only",
			cfg: func() *config.Config {
				return &config.Config{GoogleClientID: "id", GoogleClientSecret: "secret"}
			},
			want: `{"apple":false,"google":true,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "google secret missing",
			cfg: func() *config.Config {
				return &config.Config{GoogleClientID: "id"}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "both configured",
			cfg: func() *config.Config {
				return &config.Config{
					GoogleClientID:     "id",
					GoogleClientSecret: "secret",
					AppleClientID:      "me.mitlist",
					AppleTeamID:        "TEAM",
					AppleKeyID:         "KEY",
					ApplePrivateKey:    "pem",
				}
			},
			want: `{"apple":true,"google":true,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "apple partially configured",
			cfg: func() *config.Config {
				return &config.Config{AppleClientID: "me.mitlist", AppleTeamID: "TEAM"}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "password only, the self-hosted default",
			cfg: func() *config.Config {
				return &config.Config{PasswordAuthEnabled: true}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":true,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "password with an email provider offers reset",
			cfg: func() *config.Config {
				return &config.Config{PasswordAuthEnabled: true, SMTPHost: "mail.example.org"}
			},
			want: `{"apple":false,"google":false,"email":true,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":true,"password_reset":true,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "email provider without password auth offers no reset",
			cfg: func() *config.Config {
				return &config.Config{SESRegion: "eu-central-1"}
			},
			want: `{"apple":false,"google":false,"email":true,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "guests opted in",
			cfg: func() *config.Config {
				return &config.Config{GuestAuthEnabled: true, GuestStartEnabled: true}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":true,"guest_start":true,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			name: "guests opted in without guest start",
			cfg: func() *config.Config {
				return &config.Config{GuestAuthEnabled: true}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":true,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"open"}`,
		},
		{
			// An invite-only server lets a guest in only with a working
			// invite, so it cannot start one cold.
			name: "guest start on an invite-only server",
			cfg: func() *config.Config {
				return &config.Config{GuestAuthEnabled: true, GuestStartEnabled: true, SignupMode: "invite"}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":true,"guest_start":false,"spoken_invites":true,"handover":true,"password":false,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"invite"}`,
		},
		{
			name: "invite-only sign-up",
			cfg: func() *config.Config {
				return &config.Config{PasswordAuthEnabled: true, SignupMode: "invite"}
			},
			want: `{"apple":false,"google":false,"email":false,"meal_plan_entries":true,"item_links":true,"guest":false,"guest_start":false,"spoken_invites":true,"handover":true,"password":true,"password_reset":false,"member_stay":true,"household_seniority":true,"member_merge":true,"pinwall_reminder_edit":true,"expense_split_edit":true,"recipe_content_edit":true,"recurring_anchor_day":true,"purchase_peer_links":2000,"sections":true,"receipt_ink":true,"away_handoffs":true,"chore_plan":true,"chore_note":true,"cleaning_plan":true,"trip_expense_lists":true,"api_level":1,"signup":"invite"}`,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			h := NewOAuthHandler(tc.cfg(), nil)
			r := chi.NewRouter()
			r.Get("/api/v1/auth/oauth/providers", h.GetProviders)

			rec := httptest.NewRecorder()
			req := httptest.NewRequest("GET", "/api/v1/auth/oauth/providers", nil)
			r.ServeHTTP(rec, req)

			require.Equal(t, http.StatusOK, rec.Code)
			assert.JSONEq(t, tc.want, rec.Body.String())
		})
	}
}

// A self-hosted server tells its apps where its web app is, so the invite
// links they share open that server and not the hosted one.
func TestOAuth_GetProviders_ReportsWebAppURL(t *testing.T) {
	h := NewOAuthHandler(&config.Config{FrontendURL: "https://lists.example.org"}, nil)
	rec := httptest.NewRecorder()
	h.GetProviders(rec, httptest.NewRequest("GET", "/api/v1/auth/oauth/providers", nil))

	require.Equal(t, http.StatusOK, rec.Code)
	var body map[string]any
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &body))
	assert.Equal(t, "https://lists.example.org", body["web_app_url"])
}

func TestOAuth_redirectWithHandoff_MitlistUsesQuery(t *testing.T) {
	h := NewOAuthHandler(testCfg, nil)
	got := h.redirectWithHandoff("mitlist:///auth/callback", "google", "one-time-code", callbackMarks{})

	u, err := url.Parse(got)
	require.NoError(t, err)
	assert.Equal(t, "google", u.Query().Get("provider"))
	assert.Equal(t, "one-time-code", u.Query().Get("handoff"))
	assert.Empty(t, u.Query().Get("access_token"))
	assert.Empty(t, u.Query().Get("refresh_token"))
	assert.Empty(t, u.Fragment)
}

func TestOAuth_redirectWithHandoff_MarksUpgrades(t *testing.T) {
	h := NewOAuthHandler(testCfg, nil)

	// The app keys off link=1 to return to the account page rather than
	// start onboarding; it travels with the handoff on both shapes.
	deep := h.redirectWithHandoff("mitlist:///auth/callback", "google", "code", callbackMarks{linked: true})
	u, err := url.Parse(deep)
	require.NoError(t, err)
	assert.Equal(t, "1", u.Query().Get("link"))

	web := h.redirectWithHandoff("https://app.mitlist.me/auth/callback", "apple", "code", callbackMarks{linked: true})
	u, err = url.Parse(web)
	require.NoError(t, err)
	frag, err := url.ParseQuery(u.Fragment)
	require.NoError(t, err)
	assert.Equal(t, "1", frag.Get("link"))

	// And a failed upgrade still says it was one.
	failed := h.redirectWithError("https://app.mitlist.me/auth/callback", "apple", "email is not available", callbackMarks{linked: true})
	u, err = url.Parse(failed)
	require.NoError(t, err)
	assert.Equal(t, "1", u.Query().Get("link"))
	assert.Equal(t, "email is not available", u.Query().Get("error"))
}

func TestOAuth_redirectWithHandoff_HttpsUsesFragment(t *testing.T) {
	h := NewOAuthHandler(testCfg, nil)
	got := h.redirectWithHandoff("https://app.mitlist.me/auth/callback", "google", "one-time-code", callbackMarks{})

	u, err := url.Parse(got)
	require.NoError(t, err)
	assert.Empty(t, u.Query().Get("access_token"))
	assert.Contains(t, u.Fragment, "handoff=one-time-code")
}
