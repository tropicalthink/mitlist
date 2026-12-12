package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/services"
)

// maxListOpsPerBatch bounds one POST /lists/ops. The app sends one drain pass
// (at most 50 ops) per request.
const maxListOpsPerBatch = 100

// listOpsClientHeader names the app install a batch comes from (see
// services.WithWriter).
const listOpsClientHeader = "X-Mitlist-Client-Id"

var validListOpsClientID = regexp.MustCompile(`^[A-Za-z0-9-]{8,64}$`)

// listOp is one queued list write exactly as the app would send it alone.
type listOp struct {
	Method         string          `json:"method"`
	Path           string          `json:"path"`
	IdempotencyKey string          `json:"idempotency_key,omitempty"`
	Body           json.RawMessage `json:"body,omitempty"`
}

// listOpResult is what that request would have answered: its status, its
// JSON body (a non-JSON body as a JSON string) and its Retry-After.
type listOpResult struct {
	Status     int             `json:"status"`
	Body       json.RawMessage `json:"body,omitempty"`
	RetryAfter string          `json:"retry_after,omitempty"`
}

// ListOpsHandler serves POST /lists/ops: the app's queued list item writes in
// one request instead of one round trip each. Each op is the request it would
// be on its own (method, path below the API prefix, body, Idempotency-Key) and
// runs through the same handler and the same idempotency record, so an op
// already run, alone or in an earlier batch, is answered from that run.
type ListOpsHandler struct {
	ops    chi.Router
	prefix string
}

// NewListOpsHandler serves list's item writes in batches. prefix is the API
// prefix the single routes are mounted under (`/api/v1`), so an op's
// idempotency record matches the one its single request makes; perOp wraps
// every op (the idempotency middleware).
func NewListOpsHandler(list *ListHandler, prefix string, perOp ...func(http.Handler) http.Handler) *ListOpsHandler {
	ops := chi.NewRouter()
	ops.Use(perOp...)
	ops.Post("/lists/{id}/items", list.CreateItem)
	ops.Post("/lists/{id}/items/add", list.AddItemAmount)
	ops.Post("/lists/{id}/items/clear", list.ClearItems)
	ops.Patch("/lists/{id}/items/{item_id}", list.UpdateItem)
	ops.Delete("/lists/{id}/items/{item_id}", list.DeleteItem)
	ops.Post("/lists/{id}/reorder", list.ReorderItems)
	return &ListOpsHandler{ops: ops, prefix: prefix}
}

// RegisterRoutes mounts POST /lists/ops.
func (h *ListOpsHandler) RegisterRoutes(r chi.Router) {
	r.Post("/lists/ops", h.RunOps)
}

// RunOps runs the ops in order and answers {"results": [...]}, one result per
// op that ran. One op's failure does not stop the others, except one the app
// will retry (a 5xx, or a Retry-After): it keeps its queue in order, so the
// ops behind it (later edits of the same item) are not run before it.
func (h *ListOpsHandler) RunOps(w http.ResponseWriter, r *http.Request) {
	if _, ok := userFromContext(r); !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}
	// Ops run behind this request's authentication, past the per-route
	// checks a scoped credential (a home screen widget) gets.
	if middleware.IsIntegrationCredential(r.Context()) {
		api.RespondError(w, fmt.Errorf("list op batches need an interactive session: %w", api.ErrPermissionDenied))
		return
	}
	var req struct {
		Ops []listOp `json:"ops"`
	}
	if err := decodeJSON(r, &req); err != nil {
		api.RespondError(w, &api.ValidationError{Message: "invalid request body"})
		return
	}
	if len(req.Ops) == 0 || len(req.Ops) > maxListOpsPerBatch {
		api.RespondError(w, &api.ValidationError{Field: "ops", Message: fmt.Sprintf("send 1 to %d ops", maxListOpsPerBatch)})
		return
	}

	ctx := services.WithMembershipMemo(r.Context())
	if clientID := r.Header.Get(listOpsClientHeader); validListOpsClientID.MatchString(clientID) {
		ctx = services.WithWriter(ctx, clientID)
	}
	// The batch's events are stored in one write when it ends, not one each
	// (and still go out if an op panics).
	ctx, publishEvents := services.WithDeferredEvents(ctx)
	defer publishEvents()
	results := make([]listOpResult, 0, len(req.Ops))
	for _, op := range req.Ops {
		result := h.run(ctx, op)
		results = append(results, result)
		if result.Status >= http.StatusInternalServerError || result.RetryAfter != "" {
			break
		}
	}
	publishEvents()
	api.RespondJSON(w, http.StatusOK, map[string]any{"results": results})
}

func (h *ListOpsHandler) run(ctx context.Context, op listOp) listOpResult {
	if !strings.HasPrefix(op.Path, "/") || strings.ContainsAny(op.Path, "?#") {
		return listOpResult{Status: http.StatusBadRequest}
	}
	var body io.Reader = http.NoBody
	if len(op.Body) > 0 && string(op.Body) != "null" {
		body = bytes.NewReader(op.Body)
	}
	// A fresh route context routes the op on its own path; the URL keeps the
	// API prefix, as the idempotency record of the single request has it.
	rctx := chi.NewRouteContext()
	rctx.RoutePath = op.Path
	sub, err := http.NewRequestWithContext(context.WithValue(ctx, chi.RouteCtxKey, rctx), op.Method, h.prefix+op.Path, body)
	if err != nil {
		return listOpResult{Status: http.StatusBadRequest}
	}
	sub.Header.Set("Content-Type", "application/json")
	if op.IdempotencyKey != "" {
		sub.Header.Set("Idempotency-Key", op.IdempotencyKey)
	}

	rec := &opRecorder{header: make(http.Header)}
	h.ops.ServeHTTP(rec, sub)
	result := listOpResult{Status: rec.status, RetryAfter: rec.header.Get("Retry-After")}
	if result.Status == 0 {
		result.Status = http.StatusOK
	}
	if out := bytes.TrimSpace(rec.body.Bytes()); len(out) > 0 {
		if json.Valid(out) {
			result.Body = out
		} else {
			result.Body, _ = json.Marshal(string(out))
		}
	}
	return result
}

// opRecorder keeps one op's response.
type opRecorder struct {
	header http.Header
	status int
	body   bytes.Buffer
}

func (r *opRecorder) Header() http.Header { return r.header }

func (r *opRecorder) WriteHeader(status int) {
	if r.status == 0 {
		r.status = status
	}
}

func (r *opRecorder) Write(b []byte) (int, error) {
	if r.status == 0 {
		r.status = http.StatusOK
	}
	return r.body.Write(b)
}
