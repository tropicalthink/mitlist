package api

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/getsentry/sentry-go"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/rs/zerolog/log"
)

// Common domain errors used across the application.
var (
	ErrNotFound         = errors.New("resource not found")
	ErrPermissionDenied = errors.New("permission denied")
	ErrValidation       = errors.New("validation failed")
	ErrConflict         = errors.New("resource conflict")
	ErrUnauthorized     = errors.New("unauthorized")
	ErrPaymentRequired  = errors.New("payment required")
	ErrEmailUnverified  = errors.New("email not verified")
	ErrEmailUnavailable = errors.New("email delivery unavailable")
	// ErrTooManyRequests refuses a request over a budget a service keeps
	// (spoken invite code guesses): 429, code "rate_limited".
	ErrTooManyRequests = errors.New("too many attempts; try again later")
)

// EmailUnavailableError refuses an action that only works by sending an
// email (a password reset code) on a server with no email provider. Clients
// branch on its code to say so plainly instead of claiming a code was sent.
type EmailUnavailableError struct {
	Message string
}

func (e *EmailUnavailableError) Error() string {
	if e.Message != "" {
		return e.Message
	}
	return "this server cannot send email"
}

func (e *EmailUnavailableError) Unwrap() error { return ErrEmailUnavailable }

// EmailDownError refuses an action that only works by sending an email while
// none can be sent: the provider refuses or does not answer. It is the same
// for every address and says nothing about one. 503 with the code clients
// already know (email_unavailable) and the reason "right_now", which tells
// it from a server that has no email at all.
type EmailDownError struct{}

func (*EmailDownError) Error() string {
	return "we can't send email right now; try again later or use another way to sign in"
}

func (*EmailDownError) Unwrap() error { return ErrEmailUnavailable }

// EmailUnverifiedError is the one refusal a client should act on rather than
// display: the credentials were right, the address just has not been proven
// yet. Clients open the verification step instead of showing an error.
// Claim names the pending sign-up the credentials matched, so that step's
// resend and code apply to it alone.
type EmailUnverifiedError struct {
	Claim string
}

func (e *EmailUnverifiedError) Error() string { return "account is not verified" }

func (e *EmailUnverifiedError) Unwrap() error { return ErrEmailUnverified }

// NotFoundError indicates a requested resource does not exist.
type NotFoundError struct {
	Resource string
	ID       string
}

func (e *NotFoundError) Error() string {
	if e.Resource != "" && e.ID != "" {
		return fmt.Sprintf("%s %s not found", e.Resource, e.ID)
	}
	if e.Resource != "" {
		return fmt.Sprintf("%s not found", e.Resource)
	}
	return "not found"
}

func (e *NotFoundError) Unwrap() error {
	return ErrNotFound
}

// PermissionDeniedError indicates the user lacks required permissions.
// Reason, when set, is sent as the answer's "reason" for a client to branch
// on (moved_in_before_you: ask "Moved out" instead).
type PermissionDeniedError struct {
	Action  string
	Message string
	Reason  string
}

func (e *PermissionDeniedError) Error() string {
	if e.Message != "" {
		return e.Message
	}
	if e.Action != "" {
		return fmt.Sprintf("permission denied: %s", e.Action)
	}
	return "permission denied"
}

func (e *PermissionDeniedError) Unwrap() error {
	return ErrPermissionDenied
}

// ValidationError wraps field-level validation failures.
type ValidationError struct {
	Field   string
	Message string
}

func (e *ValidationError) Error() string {
	if e.Field != "" && e.Message != "" {
		return fmt.Sprintf("validation error on %s: %s", e.Field, e.Message)
	}
	if e.Message != "" {
		return e.Message
	}
	return "validation error"
}

func (e *ValidationError) Unwrap() error {
	return ErrValidation
}

// ConflictError indicates a resource conflict such as a duplicate. Reason,
// when set, is sent as the answer's "reason" for a client to branch on.
type ConflictError struct {
	Resource string
	Message  string
	Reason   string
}

func (e *ConflictError) Error() string {
	if e.Message != "" {
		return e.Message
	}
	if e.Resource != "" {
		return fmt.Sprintf("%s already exists", e.Resource)
	}
	return "conflict"
}

func (e *ConflictError) Unwrap() error {
	return ErrConflict
}

// GoneError refuses a route that no longer does anything (410, code
// "gone"): changing a member's role, now that a household has none (D-82).
type GoneError struct {
	Message string
}

func (e *GoneError) Error() string {
	if e.Message != "" {
		return e.Message
	}
	return "gone"
}

// PaymentRequiredError indicates the action needs a premium subscription.
// It is not a permission problem: the caller may retry after paying.
type PaymentRequiredError struct {
	Message string
}

func (e *PaymentRequiredError) Error() string {
	if e.Message != "" {
		return e.Message
	}
	return "payment required"
}

func (e *PaymentRequiredError) Unwrap() error {
	return ErrPaymentRequired
}

// ErrorResponse is the standard JSON shape returned for errors.
type ErrorResponse struct {
	Error   string `json:"error"`
	Message string `json:"message,omitempty"`
	Field   string `json:"field,omitempty"`
	Claim   string `json:"claim,omitempty"`
	// Reason narrows the code for a client to branch on (see
	// PermissionDeniedError and ConflictError).
	Reason string `json:"reason,omitempty"`
}

// CodeForError maps domain errors to stable error codes.
// These codes are intended for clients to branch on.
func CodeForError(err error) string {
	if err == nil {
		return "ok"
	}
	var nf *NotFoundError
	if errors.As(err, &nf) || errors.Is(err, ErrNotFound) {
		return "not_found"
	}
	var pd *PermissionDeniedError
	if errors.As(err, &pd) || errors.Is(err, ErrPermissionDenied) {
		return "permission_denied"
	}
	var ve *ValidationError
	if errors.As(err, &ve) || errors.Is(err, ErrValidation) {
		return "validation_error"
	}
	var ce *ConflictError
	if errors.As(err, &ce) || errors.Is(err, ErrConflict) {
		return "conflict"
	}
	var pr *PaymentRequiredError
	if errors.As(err, &pr) || errors.Is(err, ErrPaymentRequired) {
		return "payment_required"
	}
	var gone *GoneError
	if errors.As(err, &gone) {
		return "gone"
	}
	if errors.Is(err, ErrEmailUnverified) {
		return "email_unverified"
	}
	if errors.Is(err, ErrEmailUnavailable) {
		return "email_unavailable"
	}
	if errors.Is(err, ErrUnauthorized) {
		return "unauthorized"
	}
	if errors.Is(err, ErrTooManyRequests) {
		return "rate_limited"
	}
	if errors.Is(err, pgx.ErrNoRows) {
		return "not_found"
	}
	if uniqueViolation(err) {
		return "conflict"
	}
	if parentGone(err) {
		return "not_found"
	}
	if Unavailable(err) {
		return "unavailable"
	}
	return "internal_error"
}

// HTTPStatusForError maps domain errors to HTTP status codes.
func HTTPStatusForError(err error) int {
	if err == nil {
		return http.StatusOK
	}
	var nf *NotFoundError
	if errors.As(err, &nf) || errors.Is(err, ErrNotFound) {
		return http.StatusNotFound
	}
	var pd *PermissionDeniedError
	if errors.As(err, &pd) || errors.Is(err, ErrPermissionDenied) {
		return http.StatusForbidden
	}
	var emailDown *EmailDownError
	if errors.As(err, &emailDown) {
		return http.StatusServiceUnavailable
	}
	if errors.Is(err, ErrEmailUnverified) || errors.Is(err, ErrEmailUnavailable) {
		return http.StatusForbidden
	}
	var ve *ValidationError
	if errors.As(err, &ve) || errors.Is(err, ErrValidation) {
		return http.StatusBadRequest
	}
	var ce *ConflictError
	if errors.As(err, &ce) || errors.Is(err, ErrConflict) {
		return http.StatusConflict
	}
	var pr *PaymentRequiredError
	if errors.As(err, &pr) || errors.Is(err, ErrPaymentRequired) {
		return http.StatusPaymentRequired
	}
	var gone *GoneError
	if errors.As(err, &gone) {
		return http.StatusGone
	}
	if errors.Is(err, ErrUnauthorized) {
		return http.StatusUnauthorized
	}
	if errors.Is(err, ErrTooManyRequests) {
		return http.StatusTooManyRequests
	}
	if errors.Is(err, pgx.ErrNoRows) {
		return http.StatusNotFound
	}
	if uniqueViolation(err) {
		return http.StatusConflict
	}
	if parentGone(err) {
		return http.StatusNotFound
	}
	if Unavailable(err) {
		return http.StatusServiceUnavailable
	}
	return http.StatusInternalServerError
}

// uniqueViolation reports a write the database refused because what it would
// create already exists: two people adding the same product, planning a meal
// in a slot a housemate filled a moment before, or a client sending the same
// thing twice. That is the request's conflict with the household's data, not
// a server failure.
func uniqueViolation(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == pgerrcode.UniqueViolation
}

// parentGone reports a write the database refused because what it belongs to
// is no longer there: an item added to a list a housemate deleted while it was
// on its way. (A delete refused because something still needs the row is the
// other half of the same code, and is the server's own mistake.)
func parentGone(err error) bool {
	var pgErr *pgconn.PgError
	return errors.As(err, &pgErr) && pgErr.Code == pgerrcode.ForeignKeyViolation &&
		strings.Contains(pgErr.Detail, "is not present in table")
}

// WriteError writes a JSON error response with the appropriate HTTP status.
func WriteError(w http.ResponseWriter, err error) {
	if uniqueViolation(err) {
		err = &ConflictError{Message: "it already exists"}
	}
	if parentGone(err) {
		err = ErrNotFound
	}
	status := HTTPStatusForError(err)
	if status == http.StatusServiceUnavailable {
		w.Header().Set("Retry-After", retryAfterSeconds)
	}
	// Internal errors are otherwise swallowed here (message replaced with a
	// generic string, never logged), so report them to Sentry/GlitchTip. This
	// is the single funnel for the ~600 handler error-response call sites.
	// Mail being down is reported once, by the watch, not once per person.
	var emailDown *EmailDownError
	mailDown := errors.As(err, &emailDown)
	if status >= http.StatusInternalServerError && err != nil && !mailDown {
		captureServerError(w, err)
	}
	resp := ErrorResponse{Error: CodeForError(err)}
	if mailDown {
		resp.Reason = "right_now"
	}
	var unverified *EmailUnverifiedError
	if errors.As(err, &unverified) {
		resp.Claim = unverified.Claim
	}
	var denied *PermissionDeniedError
	if errors.As(err, &denied) {
		resp.Reason = denied.Reason
	}
	var conflict *ConflictError
	if errors.As(err, &conflict) {
		resp.Reason = conflict.Reason
	}
	var ve *ValidationError
	if errors.As(err, &ve) {
		resp.Message = ve.Error()
		resp.Field = ve.Field
	} else if err != nil {
		if status == http.StatusInternalServerError {
			resp.Message = "internal server error"
		} else if status == http.StatusServiceUnavailable && !mailDown {
			resp.Message = "the server is busy; try again in a moment"
		} else {
			resp.Message = err.Error()
		}
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(resp)
}

// reportingWriter carries a request's Sentry hub down to WriteError, so a 5xx
// is reported with that request's scope: its request id, method and path.
type reportingWriter struct {
	http.ResponseWriter
	hub *sentry.Hub
}

func (w *reportingWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }

// Flush keeps event streams working through the wrapper.
func (w *reportingWriter) Flush() {
	if f, ok := w.ResponseWriter.(http.Flusher); ok {
		f.Flush()
	}
}

// ReportErrorsTo returns w carrying hub, so WriteError reports a 5xx written
// to it through that hub. A nil hub returns w unchanged.
func ReportErrorsTo(w http.ResponseWriter, hub *sentry.Hub) http.ResponseWriter {
	if hub == nil {
		return w
	}
	return &reportingWriter{ResponseWriter: w, hub: hub}
}

// ReportingHub is the hub ReportErrorsTo put on w or on a writer it wraps
// (followed through Unwrap), or nil.
func ReportingHub(w http.ResponseWriter) *sentry.Hub {
	for range 16 {
		if rw, ok := w.(*reportingWriter); ok {
			return rw.hub
		}
		u, ok := w.(interface{ Unwrap() http.ResponseWriter })
		if !ok {
			return nil
		}
		w = u.Unwrap()
	}
	return nil
}

// captureServerError reports an unexpected server-side error to Sentry/GlitchTip,
// grouped by the error value so distinct failures surface as distinct issues,
// through the request's hub when the response writer carries one. It is a
// no-op when Sentry is not configured. The attached stacktrace points at the
// handler that returned the error.
func captureServerError(w http.ResponseWriter, err error) {
	// Log first, and unconditionally. Sentry is the production destination, but
	// it has no client configured in tests, in CI, or on a dev machine — so
	// without this the cause of every 5xx is discarded and the only evidence
	// left is a bare "internal server error" body.
	// The hub reports it below, with the request's own scope.
	log.Error().Err(err).Bool("_sentry_skip", true).Msg("internal server error")
	if Unavailable(err) && !outageReports.due(time.Now()) {
		return
	}

	hub := ReportingHub(w)
	if hub == nil {
		hub = sentry.CurrentHub()
	}
	if hub.Client() == nil {
		return
	}
	hub.CaptureException(err)
}
