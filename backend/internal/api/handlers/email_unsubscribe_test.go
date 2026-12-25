package handlers

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/onboarding"
)

type fakeTipsStore struct {
	calls     []uuid.UUID
	languages map[uuid.UUID]string
}

func (f *fakeTipsStore) GetByID(_ context.Context, id uuid.UUID) (*models.User, error) {
	language, ok := f.languages[id]
	if !ok {
		return nil, errors.New("no such user")
	}
	user := &models.User{ID: id}
	if language != "" {
		user.Language = &language
	}
	return user, nil
}

func (f *fakeTipsStore) SetTipsEmailsEnabled(_ context.Context, id uuid.UUID, enabled bool) error {
	if enabled {
		panic("unsubscribe must only ever turn tips off")
	}
	f.calls = append(f.calls, id)
	return nil
}

func newUnsubscribeRouter(store *fakeTipsStore) (chi.Router, *config.Config) {
	cfg := &config.Config{SecretKey: "unit-test-secret-key-that-is-long-enough", FrontendURL: "https://app.example.test"}
	r := chi.NewRouter()
	NewEmailUnsubscribeHandler(cfg, store).RegisterRoutes(r)
	return r, cfg
}

func TestEmailUnsubscribe_ValidTokenTurnsTipsOff(t *testing.T) {
	store := &fakeTipsStore{}
	r, cfg := newUnsubscribeRouter(store)
	id := uuid.New()
	token := onboarding.UnsubscribeToken([]byte(cfg.SecretKey), id)

	for _, method := range []string{http.MethodGet, http.MethodPost} {
		req := httptest.NewRequest(method, "/email/unsubscribe?token="+token, strings.NewReader("List-Unsubscribe=One-Click"))
		req.RemoteAddr = "203.0.113.7:1234"
		rec := httptest.NewRecorder()
		r.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("%s: status = %d, body=%s", method, rec.Code, rec.Body.String())
		}
		if method == http.MethodGet && !strings.Contains(rec.Body.String(), "unsubscribed") {
			t.Errorf("GET page lacks confirmation: %s", rec.Body.String())
		}
		if method == http.MethodGet && !strings.Contains(rec.Body.String(), `<img src="https://app.example.test/icons/Icon-192.png" width="40" height="40" alt="">mitlist`) {
			t.Errorf("GET page lacks the squirrel beside the name: %s", rec.Body.String())
		}
	}
	if len(store.calls) != 2 || store.calls[0] != id || store.calls[1] != id {
		t.Errorf("store calls = %v, want [%s %s]", store.calls, id, id)
	}
}

func TestEmailUnsubscribe_BadTokenIsRejectedWithoutTouchingStore(t *testing.T) {
	store := &fakeTipsStore{}
	r, _ := newUnsubscribeRouter(store)
	for _, token := range []string{"", "garbage", onboarding.UnsubscribeToken([]byte("other-secret"), uuid.New())} {
		req := httptest.NewRequest(http.MethodGet, "/email/unsubscribe?token="+token, nil)
		req.RemoteAddr = "203.0.113.8:1234"
		rec := httptest.NewRecorder()
		r.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Errorf("token %q: status = %d, want 400", token, rec.Code)
		}
	}
	if len(store.calls) != 0 {
		t.Errorf("store touched for bad tokens: %v", store.calls)
	}
}

func TestEmailUnsubscribe_HeroIsPublicAndCacheable(t *testing.T) {
	r, _ := newUnsubscribeRouter(&fakeTipsStore{})
	req := httptest.NewRequest(http.MethodGet, "/email/assets/day1-household.jpg", nil)
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", w.Code)
	}
	if got := w.Header().Get("Content-Type"); got != "image/jpeg" {
		t.Errorf("Content-Type = %q", got)
	}
	if got := w.Header().Get("Cache-Control"); got != "public, max-age=31536000, immutable" {
		t.Errorf("Cache-Control = %q", got)
	}
	if body := w.Body.Bytes(); len(body) < 3 || body[0] != 0xff || body[1] != 0xd8 || body[2] != 0xff {
		t.Error("response is not an embedded JPEG")
	}
}

func TestEmailUnsubscribe_HeroRejectsUnknownAssets(t *testing.T) {
	r, _ := newUnsubscribeRouter(&fakeTipsStore{})
	req := httptest.NewRequest(http.MethodGet, "/email/assets/not-a-campaign-file.jpg", nil)
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	if w.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404", w.Code)
	}
}

// The page answers in the account's language, else the browser's.
func TestEmailUnsubscribe_PageIsInTheReadersLanguage(t *testing.T) {
	dutch, noLanguage := uuid.New(), uuid.New()
	store := &fakeTipsStore{languages: map[uuid.UUID]string{dutch: "nl", noLanguage: ""}}
	r, cfg := newUnsubscribeRouter(store)

	cases := []struct {
		name, token, acceptLanguage string
		status                      int
		lang, title, button         string
	}{
		{"stored language wins", onboarding.UnsubscribeToken([]byte(cfg.SecretKey), dutch), "de-DE,de;q=0.9", http.StatusOK, "nl", "Je bent afgemeld", "mitlist openen"},
		{"no stored language follows the browser", onboarding.UnsubscribeToken([]byte(cfg.SecretKey), noLanguage), "es-ES,es;q=0.9", http.StatusOK, "es", "Te has dado de baja", "Abrir mitlist"},
		{"a deleted account follows the browser", onboarding.UnsubscribeToken([]byte(cfg.SecretKey), uuid.New()), "de", http.StatusOK, "de", "Du bist abgemeldet", "mitlist öffnen"},
		{"a broken link follows the browser", "garbage", "fr-FR,fr;q=0.9", http.StatusBadRequest, "fr", "Ce lien n&#39;a pas marché", "Ouvrir mitlist"},
	}
	for _, c := range cases {
		req := httptest.NewRequest(http.MethodGet, "/email/unsubscribe?token="+c.token, nil)
		req.RemoteAddr = "203.0.113.9:1234"
		req.Header.Set("Accept-Language", c.acceptLanguage)
		rec := httptest.NewRecorder()
		r.ServeHTTP(rec, req)
		body := rec.Body.String()
		if rec.Code != c.status {
			t.Errorf("%s: status = %d, want %d", c.name, rec.Code, c.status)
		}
		for _, want := range []string{`<html lang="` + c.lang + `">`, c.title, c.button} {
			if !strings.Contains(body, want) {
				t.Errorf("%s: page lacks %q:\n%s", c.name, want, body)
			}
		}
		if strings.Contains(body, "Open mitlist") {
			t.Errorf("%s: English button on a %s page", c.name, c.lang)
		}
	}
}
