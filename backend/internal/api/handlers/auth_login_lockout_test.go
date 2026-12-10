package handlers

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
)

// loginFrom signs in through the server's rate limiter as a client at ip.
func loginFrom(t *testing.T, router http.Handler, ip, email, password string) int {
	t.Helper()
	req := buildRequest(t, "POST", "/api/v1/auth/login", map[string]any{"email": email, "password": password}, "")
	req.RemoteAddr = ip + ":40000"
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	return rec.Code
}

// A stranger who knows an address spends the failed sign-ins it is allowed.
// The owner, signing in from their own connection, still gets in with the
// right password, while the stranger stays throttled.
// Checked through the server's in-process rate limiter and, without it,
// against the service's own durable budget: neither may lock the owner out.
func TestAuth_StrangersFailedSignInsDoNotLockTheOwnerOut(t *testing.T) {
	t.Run("through the rate limiter", func(t *testing.T) {
		auth, _ := newAuthRouter(t)
		router := chi.NewRouter()
		router.Use(middleware.RateLimit(testCfg.APIPrefix))
		router.Mount("/", auth)
		strangersCannotLockOut(t, router, "lockout-limiter@example.com")
	})
	t.Run("the service budget", func(t *testing.T) {
		router, _ := newAuthRouter(t)
		strangersCannotLockOut(t, router, "lockout-service@example.com")
	})
}

func strangersCannotLockOut(t *testing.T, router http.Handler, email string) {
	clearTables(t)
	createTestUser(t, email, "OwnerPass1!")

	const stranger, owner = "203.0.113.10", "198.51.100.20"
	for i := 0; i < 5; i++ {
		require.Equal(t, http.StatusBadRequest, loginFrom(t, router, stranger, email, "Guess"+string(rune('A'+i))+"1!"))
	}

	require.Equal(t, http.StatusOK, loginFrom(t, router, owner, email, "OwnerPass1!"),
		"a stranger's failed guesses must not stop the owner's correct password")
	require.NotEqual(t, http.StatusOK, loginFrom(t, router, stranger, email, "OwnerPass1!"),
		"the stranger's connection stays throttled, even with the right password")
}
