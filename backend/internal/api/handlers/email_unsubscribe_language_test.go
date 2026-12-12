package handlers

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/onboarding"
)

// The unsubscribe page speaks the language of the email it came from (the
// link names it), else the browser's, else English. It used to be English
// for everyone, under emails written in German, Spanish, French and Dutch.
func TestEmailUnsubscribe_PageInTheEmailsLanguage(t *testing.T) {
	r, cfg := newUnsubscribeRouter(&fakeTipsStore{})
	token := onboarding.UnsubscribeToken([]byte(cfg.SecretKey), uuid.New())

	for _, tc := range []struct {
		name, query, acceptLanguage string
		status                      int
		wantLang, want, notWant     string
	}{
		{"link names German", "token=" + token + "&lang=de", "en-US,en;q=0.9", http.StatusOK, "de", "Du bist abgemeldet", "unsubscribed"},
		{"old link, German browser", "token=" + token, "de-DE,de;q=0.9,en;q=0.8", http.StatusOK, "de", "Du bist abgemeldet", "unsubscribed"},
		{"broken link in German", "token=garbage&lang=de", "", http.StatusBadRequest, "de", "Dieser Link hat nicht funktioniert", "did not work"},
		{"unknown language", "token=" + token + "&lang=xx", "", http.StatusOK, "en", "unsubscribed", "abgemeldet"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodGet, "/email/unsubscribe?"+tc.query, nil)
			req.RemoteAddr = "203.0.113.30:1234"
			if tc.acceptLanguage != "" {
				req.Header.Set("Accept-Language", tc.acceptLanguage)
			}
			rec := httptest.NewRecorder()
			r.ServeHTTP(rec, req)
			body := rec.Body.String()
			if rec.Code != tc.status {
				t.Fatalf("status = %d, want %d: %s", rec.Code, tc.status, body)
			}
			if !strings.Contains(body, `<html lang="`+tc.wantLang+`">`) {
				t.Errorf("page not marked lang=%q: %s", tc.wantLang, body)
			}
			if !strings.Contains(body, tc.want) {
				t.Errorf("page lacks %q: %s", tc.want, body)
			}
			if strings.Contains(body, tc.notWant) {
				t.Errorf("page still says %q: %s", tc.notWant, body)
			}
		})
	}
}
