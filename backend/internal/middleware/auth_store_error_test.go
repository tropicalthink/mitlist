package middleware

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	jwt "github.com/golang-jwt/jwt/v5"

	"github.com/google/uuid"
	"github.com/stretchr/testify/mock"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/repositories/mocks"
	"github.com/mitlist-app/mitlist/internal/services"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
)

// A session check the database cannot answer is the server's failure: the
// request fails with a 5xx, never a 401 that would sign the person out.
func TestAuth_SessionStoreFailureIsNotUnauthorized(t *testing.T) {
	const secret = "test-secret-key-min-32-chars-long!!!"
	cfg := &config.Config{SecretKey: secret, AccessTokenExpireMinutes: 60}
	jwtSvc := jwtservice.New(cfg, nil)
	users := new(mocks.MockUserRepo)
	users.On("GetByAccessToken", mock.Anything, mock.Anything, mock.Anything, mock.Anything).
		Return(nil, false, errors.New("timeout: context deadline exceeded"))
	userSvc := services.NewUserService(users, nil, nil, nil, nil)

	next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusOK) })
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	claims := jwt.MapClaims{
		"typ": jwtservice.TokenTypeAccess, "sub": uuid.NewString(), "jti": uuid.NewString(),
		"iss": "mitlist", "aud": "mitlist-api",
		"iat": time.Now().Add(-time.Minute).Unix(), "exp": time.Now().Add(time.Hour).Unix(),
	}
	access, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(secret))
	require.NoError(t, err)
	req.Header.Set("Authorization", "Bearer "+access)
	rec := httptest.NewRecorder()
	Auth(jwtSvc, userSvc)(next).ServeHTTP(rec, req)

	require.GreaterOrEqual(t, rec.Code, 500, rec.Body.String())
}
