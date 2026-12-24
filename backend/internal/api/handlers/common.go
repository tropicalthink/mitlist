package handlers

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
	"reflect"
	"strconv"
	"strings"
	"unicode"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
)

// ---------------------------------------------------------------------------
// Context helpers
// ---------------------------------------------------------------------------

type contextKey int

const userContextKey contextKey = iota

// WithUser stores a user in the request context.
func WithUser(r *http.Request, user *models.User) *http.Request {
	return r.WithContext(WithUserContext(r.Context(), user))
}

// WithUserContext stores a user in a context.
func WithUserContext(ctx context.Context, user *models.User) context.Context {
	return context.WithValue(ctx, userContextKey, user)
}

// UserFromContext retrieves the current user from context.
func UserFromContext(ctx context.Context) *models.User {
	u, _ := ctx.Value(userContextKey).(*models.User)
	return u
}

// RequireUser returns the authenticated user ID or responds with 401 if missing.
func RequireUser(w http.ResponseWriter, r *http.Request) uuid.UUID {
	id, err := getUserID(r)
	if err != nil {
		api.RespondError(w, api.ErrUnauthorized)
		return uuid.Nil
	}
	return id
}

// getUserID extracts the user ID from the request context (set by auth middleware).
func getUserID(r *http.Request) (uuid.UUID, error) {
	if !middleware.Settled(r) {
		return uuid.Nil, api.ErrUnauthorized
	}
	idStr := middleware.UserIDFromContext(r.Context())
	if idStr == "" {
		return uuid.Nil, api.ErrUnauthorized
	}
	return uuid.Parse(idStr)
}

// ---------------------------------------------------------------------------
// Request helpers
// ---------------------------------------------------------------------------

// decodeOptionalJSON is decodeJSON for a body that may be left out: an
// empty body leaves v as it is.
func decodeOptionalJSON(r *http.Request, v any) error {
	if r.Body == nil || r.Body == http.NoBody {
		return nil
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 1<<20))
	_ = r.Body.Close()
	if err != nil {
		return &api.ValidationError{Message: "invalid JSON body"}
	}
	if len(bytes.TrimSpace(body)) == 0 {
		return nil
	}
	r.Body = io.NopCloser(bytes.NewReader(body))
	return decodeJSON(r, v)
}

func decodeJSON(r *http.Request, v any) error {
	defer r.Body.Close()
	dec := json.NewDecoder(io.LimitReader(r.Body, 1<<20))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		return &api.ValidationError{Message: "invalid JSON body"}
	}
	// PostgreSQL text cannot hold U+0000: a body carrying one would fail at
	// the database, possibly after part of the request had been written.
	if holdsNUL(reflect.ValueOf(v)) {
		return &api.ValidationError{Message: "text must not contain NUL characters"}
	}
	emptyInvisible(reflect.ValueOf(v))
	return nil
}

// emptyInvisible makes every text of v that shows as nothing (zero-width
// characters, text direction marks) the empty text it looks like, so the
// checks for a missing name see it: a housemate would otherwise be a blank.
func emptyInvisible(v reflect.Value) {
	switch v.Kind() {
	case reflect.String:
		if v.CanSet() && v.String() != "" && strings.IndexFunc(v.String(), func(r rune) bool {
			return !unicode.IsSpace(r) && !unicode.Is(unicode.Cf, r)
		}) < 0 {
			v.SetString("")
		}
	case reflect.Pointer:
		if !v.IsNil() {
			emptyInvisible(v.Elem())
		}
	case reflect.Struct:
		for i := 0; i < v.NumField(); i++ {
			if v.Type().Field(i).IsExported() {
				emptyInvisible(v.Field(i))
			}
		}
	case reflect.Slice, reflect.Array:
		if v.Type().Elem().Kind() != reflect.Uint8 {
			for i := 0; i < v.Len(); i++ {
				emptyInvisible(v.Index(i))
			}
		}
	}
}

// holdsNUL reports whether any string reachable from v contains U+0000.
func holdsNUL(v reflect.Value) bool {
	switch v.Kind() {
	case reflect.String:
		return strings.IndexByte(v.String(), 0) >= 0
	case reflect.Pointer, reflect.Interface:
		return !v.IsNil() && holdsNUL(v.Elem())
	case reflect.Struct:
		for i := 0; i < v.NumField(); i++ {
			if v.Type().Field(i).IsExported() && holdsNUL(v.Field(i)) {
				return true
			}
		}
	case reflect.Slice, reflect.Array:
		if v.Type().Elem().Kind() == reflect.Uint8 {
			// Raw JSON (an op's body) is decoded, and checked, by its own handler.
			return false
		}
		for i := 0; i < v.Len(); i++ {
			if holdsNUL(v.Index(i)) {
				return true
			}
		}
	case reflect.Map:
		iter := v.MapRange()
		for iter.Next() {
			if holdsNUL(iter.Key()) || holdsNUL(iter.Value()) {
				return true
			}
		}
	}
	return false
}

func parseUUIDParam(r *http.Request, key string) (uuid.UUID, error) {
	raw := chi.URLParam(r, key)
	id, err := uuid.Parse(raw)
	if err != nil {
		return uuid.Nil, &api.ValidationError{Field: key, Message: "invalid UUID"}
	}
	return id, nil
}

func parsePagination(r *http.Request) (limit, offset int) {
	limitStr := r.URL.Query().Get("limit")
	offsetStr := r.URL.Query().Get("offset")

	limit, _ = strconv.Atoi(limitStr)
	offset, _ = strconv.Atoi(offsetStr)

	if limit <= 0 {
		limit = 50
	}
	if limit > 500 {
		limit = 500
	}
	if offset < 0 {
		offset = 0
	}
	return limit, offset
}

// ---------------------------------------------------------------------------
// Response helpers (delegated to api.WriteError / api.RespondError in api/errors.go)
// ---------------------------------------------------------------------------

// respondJSONUnlessUnchanged writes data like api.RespondJSON with an ETag
// of its bytes, or only 304 Not Modified when the request's If-None-Match
// names that ETag: the reader already holds this exact answer. A reader that
// sends none gets the full answer.
func respondJSONUnlessUnchanged(w http.ResponseWriter, r *http.Request, data any) {
	var body bytes.Buffer
	if err := json.NewEncoder(&body).Encode(data); err != nil {
		api.RespondError(w, err)
		return
	}
	sum := sha256.Sum256(body.Bytes())
	etag := `"` + hex.EncodeToString(sum[:16]) + `"`
	w.Header().Set("ETag", etag)
	if r.Header.Get("If-None-Match") == etag {
		w.WriteHeader(http.StatusNotModified)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(body.Bytes())
}
