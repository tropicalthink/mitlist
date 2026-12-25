package handlers

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// maxReads bounds one POST /reads.
const maxReads = 40

// ReadsHandler serves POST /reads: what an app wants to know at one moment, in
// one request (contracts/live). Opening the app took two dozen: each with
// its own headers, its own look at the session and its own answer to unpack.
//
// Each read is the GET it would be on its own and is answered by the same
// handler, behind this request's session. One whose answer the app holds
// already (its ETag) is answered 304, without a body.
type ReadsHandler struct {
	routes chi.Router
	prefix string
}

// NewReadsHandler serves the GET routes of routes, which are to be mounted
// without what this request goes through itself; prefix is the API's.
func NewReadsHandler(routes chi.Router, prefix string) *ReadsHandler {
	return &ReadsHandler{routes: routes, prefix: prefix}
}

// RegisterRoutes mounts POST /reads.
func (h *ReadsHandler) RegisterRoutes(r chi.Router) { r.Post("/reads", h.Read) }

type readRequest struct {
	Path string `json:"path"`
	ETag string `json:"etag,omitempty"`
}

type readAnswer struct {
	Status     int             `json:"status"`
	ETag       string          `json:"etag,omitempty"`
	RetryAfter string          `json:"retry_after,omitempty"`
	Body       json.RawMessage `json:"body,omitempty"`
}

// Read answers {"answers": [...]}, one for each of {"reads": [...]}, in their
// order.
func (h *ReadsHandler) Read(w http.ResponseWriter, r *http.Request) {
	if _, ok := readerFromContext(r); !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	// A connection's scopes are checked on the way to each route.
	if middleware.IsIntegrationCredential(r.Context()) {
		api.RespondError(w, fmt.Errorf("reads in one request need an interactive session: %w", api.ErrPermissionDenied))
		return
	}
	var req struct {
		Reads []readRequest `json:"reads"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	if len(req.Reads) == 0 || len(req.Reads) > maxReads {
		api.RespondError(w, &api.ValidationError{Field: "reads", Message: fmt.Sprintf("send 1 to %d reads", maxReads)})
		return
	}
	// It counts as what it stands for.
	if !middleware.AllowUser(r.Context(), len(req.Reads)-1) {
		w.Header().Set("Retry-After", "1")
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{"error": "rate limit exceeded"})
		return
	}
	answers := make([]readAnswer, len(req.Reads))
	reads := make([]func(context.Context) error, len(req.Reads))
	for i, read := range req.Reads {
		reads[i] = func(ctx context.Context) error {
			answers[i] = readAnswer{Status: http.StatusInternalServerError} // should it panic
			answers[i] = h.read(ctx, r, read)
			return nil
		}
	}
	// What they ask the database goes there together, too.
	_ = trip.Together(r.Context(), reads...)
	api.RespondJSON(w, http.StatusOK, map[string]any{"answers": answers})
}

func (h *ReadsHandler) read(ctx context.Context, r *http.Request, read readRequest) readAnswer {
	path, _, _ := strings.Cut(read.Path, "?")
	if !strings.HasPrefix(path, "/") || strings.Contains(read.Path, "#") {
		return readAnswer{Status: http.StatusBadRequest}
	}
	rctx := chi.NewRouteContext()
	rctx.RoutePath = path
	sub, err := http.NewRequestWithContext(context.WithValue(ctx, chi.RouteCtxKey, rctx), http.MethodGet, h.prefix+read.Path, http.NoBody)
	if err != nil {
		return readAnswer{Status: http.StatusBadRequest}
	}
	// What a handler may look at beside its path: the language, the app.
	sub.Header = r.Header.Clone()
	for _, own := range []string{"Content-Type", "Content-Length", "Idempotency-Key", "If-None-Match", "Range"} {
		sub.Header.Del(own)
	}
	sub.RemoteAddr = r.RemoteAddr

	rec := &opRecorder{header: make(http.Header)}
	h.routes.ServeHTTP(rec, sub)
	answer := readAnswer{Status: rec.status, RetryAfter: rec.header.Get("Retry-After")}
	if answer.Status == 0 {
		answer.Status = http.StatusOK
	}
	out := bytes.TrimSpace(rec.body.Bytes())
	if len(out) == 0 {
		return answer
	}
	if !json.Valid(out) {
		if answer.Status == http.StatusOK {
			// A file, a feed: to be fetched on its own.
			answer.Status = http.StatusNotAcceptable
		}
		return answer
	}
	if answer.Status == http.StatusOK {
		sum := sha256.Sum256(out)
		answer.ETag = `"` + hex.EncodeToString(sum[:16]) + `"`
		if read.ETag == answer.ETag {
			return readAnswer{Status: http.StatusNotModified, ETag: answer.ETag}
		}
	}
	answer.Body = out
	return answer
}
