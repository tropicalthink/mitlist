package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/go-chi/chi/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/trip"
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

	// As the single request would have sent it, for the idempotency record.
	contentType string
	raw         []byte
}

// ListOpsHandler serves POST /lists/ops: the app's queued list item writes in
// one request instead of one round trip each. Each op is the request it would
// be on its own (method, path below the API prefix, body, Idempotency-Key) and
// runs through the same handler and the same idempotency record, so an op
// already run, alone or in an earlier batch, is answered from that run.
type ListOpsHandler struct {
	ops    chi.Router
	prefix string
	// db and bare (the routes without perOp) are for ops saved as one.
	db   *trip.DB
	bare chi.Router
}

// NewListOpsHandler serves list's item writes in batches. prefix is the API
// prefix the single routes are mounted under (`/api/v1`), so an op's
// idempotency record matches the one its single request makes; perOp wraps
// every op (the idempotency middleware). db is what list's repository asks.
func NewListOpsHandler(list *ListHandler, prefix string, db *trip.DB, perOp ...func(http.Handler) http.Handler) *ListOpsHandler {
	return &ListOpsHandler{ops: listOpRoutes(list, perOp...), prefix: prefix, db: db, bare: listOpRoutes(list)}
}

func listOpRoutes(list *ListHandler, perOp ...func(http.Handler) http.Handler) chi.Router {
	ops := chi.NewRouter()
	ops.Use(perOp...)
	ops.Post("/lists/{id}/items", middleware.Hasty(list.CreateItem))
	ops.Post("/lists/{id}/items/add", middleware.Hasty(list.AddItemAmount))
	ops.Post("/lists/{id}/items/clear", middleware.Hasty(list.ClearItems))
	ops.Patch("/lists/{id}/items/{item_id}", middleware.Hasty(list.UpdateItem))
	ops.Delete("/lists/{id}/items/{item_id}", middleware.Hasty(list.DeleteItem))
	ops.Post("/lists/{id}/reorder", middleware.Hasty(list.ReorderItems))
	return ops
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
	// It counts as the requests it stands for (as POST /reads does): a batch
	// is a visit's changes in one request, not a hundred times the budget.
	if ok, wait := middleware.AllowUserOrWait(r.Context(), len(req.Ops)-1); !ok {
		w.Header().Set("Retry-After", strconv.Itoa(int(wait.Seconds())))
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{"error": "rate limit exceeded"})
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
	// Nothing has waited for the session's check yet: this neither, as it
	// carries its own proof. Everything else does.
	results := h.runAhead(ctx, req.Ops)
	if len(results) == 0 {
		if _, ok := userFromContext(r); !ok {
			api.RespondError(w, api.ErrUnauthorized)
			return
		}
	}
	oneByOne := 0 // so many of the next ones do not go together
	for ops := req.Ops[len(results):]; len(ops) > 0; {
		if oneByOne == 0 {
			var follows []int
			oneByOne, follows = itemOps(ops)
			if together, ok := h.runAsOne(ctx, ops[:oneByOne], follows); ok {
				results, ops, oneByOne = append(results, together...), ops[oneByOne:], 0
				continue
			}
		}
		result := h.run(ctx, h.ops, ops[0])
		results, ops, oneByOne = append(results, result), ops[1:], oneByOne-1
		if result.toRetry() {
			break
		}
	}
	publishEvents()
	api.RespondJSON(w, http.StatusOK, map[string]any{"results": results})
}

// toRetry says that the app will send the op again.
func (r listOpResult) toRetry() bool {
	return r.Status >= http.StatusInternalServerError || r.RetryAfter != ""
}

// oneItemOp is the path of an op on one item: a new one, or one that is there.
var oneItemOp = regexp.MustCompile(`^/lists/[0-9a-fA-F-]{36}/items(?:/([0-9a-fA-F-]{36}))?$`)

// itemOps counts the ops ops starts with that can be saved together: items
// added, and changes and deletions of one item each. Such an op needs nothing
// of the others but of the one before it on the same item: follows says which
// that is, or -1. n is 1 at least, whatever the first op is.
func itemOps(ops []listOp) (n int, follows []int) {
	last := map[string]int{}
	for i, op := range ops {
		path := oneItemOp.FindStringSubmatch(op.Path)
		if path == nil || (op.Method == http.MethodPost) != (path[1] == "") {
			return max(i, 1), follows
		}
		before := -1
		if item := strings.ToLower(path[1]); item != "" {
			if earlier, ok := last[item]; ok {
				before = earlier
			}
			last[item] = i
		}
		follows = append(follows, before)
	}
	return len(ops), follows
}

// errOpsBroke is what the ops of a batch are told when it broke off; nobody
// else hears it. It is no fault to report.
var errOpsBroke = fmt.Errorf("the batch runs op by op: %w", api.ErrPermissionDenied)

var errOpToRetry = errors.New("an op of the batch is to be retried")

// runAsOne runs ops (see itemOps) at the same time and saves them and their
// idempotency records in one transaction, so a visit's hundred changes wait
// for a few round trips and one commit. ok is false when
// anything at all went wrong: then nothing was saved and nobody told, and
// they are to be run one by one, each answered on its own.
func (h *ListOpsHandler) runAsOne(ctx context.Context, ops []listOp, follows []int) (results []listOpResult, ok bool) {
	if h.db == nil || len(ops) < 2 {
		return nil, false
	}
	b, ok := h.batchOf(ctx, ops)
	if !ok {
		return nil, false
	}
	runs := append(b.runs, func(ctx context.Context) error { return b.tries.New(ctx, h.db) })
	err := h.db.AsOne(ctx, errOpsBroke, func() []trip.Statement {
		b.answered()
		return b.tries.Records()
	}, follows, runs...)
	if err != nil {
		return nil, false
	}
	b.tell()
	return b.results, true
}

// aheadOp is the path of an op that may be saved ahead: an item added,
// changed or deleted, or an amount added to one.
var aheadOp = regexp.MustCompile(`^/lists/[0-9a-fA-F-]{36}/items(?:/(add|[0-9a-fA-F-]{36}))?$`)

// runAhead runs the ops ops starts with in one round trip (services.
// ItemsAhead), as nearly every visit's changes can: they need nothing looked
// up. It answers none when it cannot be done, or when any of them is refused:
// then nothing was saved and nobody told.
func (h *ListOpsHandler) runAhead(ctx context.Context, ops []listOp) []listOpResult {
	for i, op := range ops {
		path := aheadOp.FindStringSubmatch(op.Path)
		if path == nil || (op.Method == http.MethodPost) != (path[1] == "" || path[1] == "add") {
			ops = ops[:i]
			break
		}
	}
	if len(ops) == 0 {
		return nil
	}
	b, ok := h.batchOf(ctx, ops)
	if !ok {
		return nil
	}
	claims, ok := b.tries.Claims()
	if !ok {
		return nil
	}
	if err := services.ItemsAhead(ctx, claims, b.runs...); err != nil {
		if !errors.Is(err, trip.ErrWaits) {
			b.tries.Release(ctx)
		}
		return nil
	}
	b.answered()
	b.tries.Record(ctx)
	b.tell()
	return b.results
}

// opBatch is ops about to be run at the same time and saved as one.
type opBatch struct {
	ops     []listOp
	tries   *middleware.FirstTries
	runs    []func(context.Context) error
	results []listOpResult
	tells   []func()
}

// batchOf is false for ops whose keys cannot be used so.
func (h *ListOpsHandler) batchOf(ctx context.Context, ops []listOp) (*opBatch, bool) {
	tries, err := middleware.NewFirstTries(ctx)
	if err != nil {
		return nil, false
	}
	b := &opBatch{ops: ops, tries: tries, runs: make([]func(context.Context) error, len(ops)),
		results: make([]listOpResult, len(ops)), tells: make([]func(), len(ops))}
	for i, op := range ops {
		body := op.Body
		if string(body) == "null" {
			body = nil
		}
		named, ok := tries.Add(ctx, op.IdempotencyKey, op.Method, h.prefix+op.Path, body)
		if !ok {
			return nil, false
		}
		named, b.tells[i] = services.HoldNews(named)
		b.runs[i] = func(ctx context.Context) error {
			b.results[i] = h.run(services.SeatedIn(ctx, trip.In(ctx, named)), h.bare, op)
			if b.results[i].toRetry() {
				return errOpToRetry
			}
			return nil
		}
	}
	return b, true
}

// answered notes what the ops were answered for their idempotency records.
func (b *opBatch) answered() {
	for i, op := range b.ops {
		b.tries.Answered(op.IdempotencyKey, b.results[i].Status, b.results[i].contentType, b.results[i].raw)
	}
}

// tell has the household told what the ops did, in their order.
func (b *opBatch) tell() {
	for _, tell := range b.tells {
		tell()
	}
}

func (h *ListOpsHandler) run(ctx context.Context, routes chi.Router, op listOp) listOpResult {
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
	routes.ServeHTTP(rec, sub)
	result := listOpResult{
		Status: rec.status, RetryAfter: rec.header.Get("Retry-After"),
		contentType: rec.header.Get("Content-Type"), raw: rec.body.Bytes(),
	}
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
