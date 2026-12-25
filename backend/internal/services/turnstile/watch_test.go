package turnstile

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/mitlist-app/mitlist/internal/watch"
)

// A secret Cloudflare does not know turned every browser away as if each had
// brought no proof. It is our fault, said as "try again" and noticed.
func TestAWrongSecretIsNotThePersonsFault(t *testing.T) {
	answer := `{"success":false,"error-codes":["invalid-input-secret"]}`
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(answer))
	}))
	defer srv.Close()
	v := NewForTesting("old", srv.URL, srv.Client())
	if _, news, err := v.verify(context.Background(), "token", ""); err != ErrUnavailable || watch.KindOf(news) != watch.Credentials {
		t.Fatalf("got %v, news %v", err, news)
	}
	answer = `{"success":false,"error-codes":["timeout-or-duplicate"]}`
	if _, news, err := v.verify(context.Background(), "token", ""); err != ErrInvalid || news != nil {
		t.Fatalf("a used-up token: got %v, news %v", err, news)
	}
}
