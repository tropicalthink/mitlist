package handlers

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/repositories"
	userservice "github.com/mitlist-app/mitlist/internal/services"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// SSEHandler serves Server-Sent Events for real-time group updates.
type SSEHandler struct {
	hub               *sse.Hub
	jwtService        *jwtservice.Service
	userSvc           *userservice.UserService
	groupRepo         repositories.GroupRepo
	credentialService *userservice.IntegrationCredentialService
	// keepAlive is how often an open stream sends a keep-alive comment.
	keepAlive time.Duration
	// accessCheck is how often an open stream re-proves its access.
	accessCheck time.Duration
	// replayLimit is the most events a reconnect is replayed; a client that
	// missed more is told to start over (409 cursor_expired).
	replayLimit int
}

// NewSSEHandler creates a new SSEHandler.
func NewSSEHandler(hub *sse.Hub, jwtService *jwtservice.Service, userSvc *userservice.UserService, groupRepo repositories.GroupRepo, credentialService ...*userservice.IntegrationCredentialService) *SSEHandler {
	var credentials *userservice.IntegrationCredentialService
	if len(credentialService) > 0 {
		credentials = credentialService[0]
	}
	return &SSEHandler{
		hub:               hub,
		jwtService:        jwtService,
		userSvc:           userSvc,
		groupRepo:         groupRepo,
		credentialService: credentials,
		keepAlive:         25 * time.Second,
		accessCheck:       5 * time.Minute,
		replayLimit:       1000,
	}
}

// RegisterRoutes mounts the SSE endpoint.
func (h *SSEHandler) RegisterRoutes(r chi.Router) {
	r.Group(func(r chi.Router) {
		r.Use(middleware.AuthWithCredentials(h.jwtService, h.userSvc, h.credentialService))
		r.Get("/events", h.Events)
	})
}

// Events streams SSE for the authenticated user's requested group.
//
// GET /api/v1/events?group_id=<uuid>
func (h *SSEHandler) Events(w http.ResponseWriter, r *http.Request) {
	user, ok := userFromContext(r)
	if !ok {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	rawGroupID := r.URL.Query().Get("group_id")
	if rawGroupID == "" {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "group_id is required"})
		return
	}

	parsedGroupID, err := uuid.Parse(rawGroupID)
	if err != nil {
		api.RespondError(w, &api.ValidationError{Field: "group_id", Message: "invalid group_id"})
		return
	}

	membership, err := h.groupRepo.GetMembership(r.Context(), parsedGroupID, user.ID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// Not a member (any more): the app stops asking.
			api.RespondError(w, api.ErrPermissionDenied)
		} else {
			// The database's trouble: the app backs off and tries again.
			api.RespondError(w, fmt.Errorf("sse membership: %w", err))
		}
		return
	}
	signedIn, err := h.sessionCheck(r, user.ID)
	if err != nil {
		api.RespondError(w, api.ErrUnauthorized)
		return
	}

	groupID := parsedGroupID.String()
	lastEventID := r.Header.Get("Last-Event-ID")
	if lastEventID != "" {
		if cursor, parseErr := strconv.ParseInt(lastEventID, 10, 64); parseErr != nil || cursor < 0 {
			api.RespondError(w, &api.ValidationError{Field: "Last-Event-ID", Message: "invalid event cursor"})
			return
		}
	}

	if _, ok := w.(http.Flusher); !ok {
		http.Error(w, "streaming unsupported", http.StatusInternalServerError)
		return
	}

	// Reserve the stream before writing any bytes. The hub tracks both the
	// authenticated user and the client address, so reconnect storms and a
	// single browser opening many tabs cannot consume unbounded goroutines.
	// presence=delta: the app applies who came or went to the whole set it
	// got on connecting, so it is not sent everyone online on every change.
	// An integration's stream is not its person being here.
	subscribeOpts := sse.SubscribeOptions{
		PresenceDelta: r.URL.Query().Get("presence") == "delta",
		Unseen:        middleware.IsIntegrationCredential(r.Context()),
	}
	ch, accepted := h.hub.TrySubscribeWith(groupID, user.ID.String(), middleware.ExtractIP(r), subscribeOpts)
	if !accepted {
		w.Header().Set("Retry-After", "30")
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{
			"error":   "too many active event streams",
			"message": "close another live connection and try again shortly",
		})
		return
	}

	// Subscribe before loading the replay. Events arriving while the query is
	// running are buffered in ch; the sent-ID set below removes the overlap and
	// guarantees that no mutation falls between the replay and live stream.
	// Where the log stands, read before the replay: every event of this
	// household at or below it is in the replay, and every later one is in
	// the replay or buffered in ch. A cursor read after the replay could pass
	// an event still waiting in ch, and a client dropping right after it
	// would never get that event.
	head, headErr := h.hub.Head(r.Context())
	replay, replayErr := h.hub.Replay(r.Context(), groupID, lastEventID, h.replayLimit+1)
	if replayErr == nil && len(replay) > h.replayLimit {
		// More than one replay holds: sending the first part would lose the
		// rest without telling the client.
		replayErr = sse.ErrCursorExpired
	}
	// A cursor from before this stay (someone who left and came back)
	// would replay what the household did while they were gone: they start
	// over instead, as from an expired cursor.
	if replayErr == nil && replaysBefore(replay, membership.JoinedAt) {
		replayErr = sse.ErrCursorExpired
	}
	if replayErr != nil {
		h.hub.Unsubscribe(groupID, ch)
		if errors.Is(replayErr, sse.ErrCursorExpired) {
			w.Header().Set("X-SSE-Cursor-Reset", "true")
			api.RespondJSON(w, http.StatusConflict, map[string]any{
				"error":          "cursor_expired",
				"reset_required": true,
			})
			return
		}
		api.RespondError(w, replayErr)
		return
	}

	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no") // disable nginx buffering

	rc := http.NewResponseController(w)

	// write emits one SSE frame with a bounded per-write deadline. A half-open
	// connection's stuck write fails after the budget instead of parking this
	// goroutine forever (the global server WriteTimeout doesn't apply here —
	// SSE is long-lived — so we bound each write individually).
	const writeBudget = 15 * time.Second
	write := func(frame string) bool {
		if err := rc.SetWriteDeadline(time.Now().Add(writeBudget)); err != nil {
			return false
		}
		if _, err := fmt.Fprint(w, frame); err != nil {
			return false
		}
		if err := rc.Flush(); err != nil {
			return false
		}
		return true
	}

	defer func() {
		h.hub.Unsubscribe(groupID, ch)
		// Tell everyone still on the board that this viewer left.
		h.hub.BroadcastPresence(groupID)
	}()
	// What the replay sent may be waiting in ch as well. After that the hub
	// hands on each event once.
	sentIDs := make(map[string]struct{}, len(replay))
	for _, event := range replay {
		if event.ID != "" {
			sentIDs[event.ID] = struct{}{}
		}
	}

	// Send an initial ping so the client knows the stream is live.
	if !write(": ping\n\n") {
		return
	}
	for _, event := range replay {
		if !integrationMayReceiveEvent(r, event.Type) {
			continue
		}
		data, marshalErr := json.Marshal(event)
		if marshalErr != nil || !write(sseFrame(event.ID, data)) {
			return
		}
	}

	// An id-only frame with the head, so the client has a replay cursor even
	// before this household's first event and a reconnect replays the gap
	// instead of refetching everything. Skipped when the replay already
	// ended at or past it. Old clients skip a frame without data.
	if headErr == nil && head != "" && headAhead(head, replay) {
		if !write("id: " + head + "\n\n") {
			return
		}
	}

	// A stream that takes deltas starts from the whole set.
	writePresence := func() bool {
		ev, err := h.hub.PresenceEvent(groupID)
		if err != nil {
			return true
		}
		data, err := json.Marshal(ev)
		if err != nil {
			return true
		}
		return write(fmt.Sprintf("data: %s\n\n", data))
	}
	if subscribeOpts.PresenceDelta && !writePresence() {
		return
	}
	// Announce presence now that this client is subscribed; the broadcast also
	// delivers the current roster to the just-connected viewer.
	h.hub.BroadcastPresence(groupID)

	// Who is out shopping right now, for a viewer who connects mid-trip. Sent
	// only while someone is, so most streams never carry it.
	if len(h.hub.Shoppers(groupID)) > 0 && integrationMayReceiveEvent(r, sse.ShoppingEventType) {
		if ev, err := h.hub.ShoppingEvent(groupID); err == nil {
			if data, err := json.Marshal(ev); err == nil && !write(sseFrame("", data)) {
				return
			}
		}
	}

	ticker := time.NewTicker(h.keepAlive)
	defer ticker.Stop()
	var sinceAccessCheck time.Duration
	// A delta stream gets the whole set again every presenceResyncTicks
	// keep-alives, which mends a delta lost to a full channel.
	ticks := 0

	for {
		select {
		case <-r.Context().Done():
			return
		case <-ticker.C:
			// Every accessCheck the stream re-proves its access, so a revoked
			// session or credential, a deleted account or a membership that
			// ended without an event loses the stream within that interval.
			// A failed lookup keeps it; the next check asks again.
			sinceAccessCheck += h.keepAlive
			if sinceAccessCheck >= h.accessCheck {
				sinceAccessCheck = 0
				if !signedIn(r.Context()) {
					return
				}
				if _, err := h.groupRepo.GetMembership(r.Context(), parsedGroupID, user.ID); errors.Is(err, pgx.ErrNoRows) {
					return
				}
			}
			// Keep-alive comment to prevent proxy timeouts.
			if !write(": keep-alive\n\n") {
				return
			}
			ticks++
			if subscribeOpts.PresenceDelta {
				if ticks%presenceResyncTicks == 0 && !writePresence() {
					return
				}
			} else if !writePresence() {
				return
			}
		case event, open := <-ch:
			if !open {
				return
			}
			var envelope struct {
				ID      string `json:"id"`
				Type    string `json:"type"`
				Payload struct {
					UserID string `json:"user_id"`
				} `json:"payload"`
			}
			_ = json.Unmarshal(event, &envelope)
			// The household's own events say when this person stops being a
			// member. The stream sends that event, which moves their app off
			// the household, and ends there rather than at the next tick.
			membershipEnded := envelope.Type == "group:deleted" ||
				(envelope.Type == "member:removed" || envelope.Type == "member:left") &&
					envelope.Payload.UserID == user.ID.String()
			_, duplicate := sentIDs[envelope.ID]
			if !duplicate && integrationMayReceiveEvent(r, envelope.Type) {
				if !write(sseFrame(envelope.ID, event)) {
					return
				}
			}
			if membershipEnded {
				return
			}
		}
	}
}

// presenceResyncTicks is how many keep-alives (25 s each) pass between the
// whole presence set a delta stream gets again: about five minutes.
const presenceResyncTicks = 12

// sessionCheck returns a check that the session or credential that opened
// the stream still stands: not signed out or revoked, and its account not
// deleted or deactivated. Only a definite refusal fails it.
func (h *SSEHandler) sessionCheck(r *http.Request, userID uuid.UUID) (func(context.Context) bool, error) {
	token := middleware.ExtractToken(r)
	if middleware.IsIntegrationCredential(r.Context()) {
		ip, agent := middleware.ExtractIP(r), r.UserAgent()
		return func(ctx context.Context) bool {
			_, err := h.credentialService.Authenticate(ctx, token, ip, agent)
			return !errors.Is(err, repositories.ErrIntegrationCredentialNotFound)
		}, nil
	}
	// The middleware has just accepted this token. Its expiry does not end
	// the stream; revocation does.
	claims, err := h.jwtService.ValidateAccessTokenClaims(token)
	if err != nil {
		return nil, err
	}
	issuedAt, err := claims.RevocationTime()
	if err != nil {
		return nil, err
	}
	return func(ctx context.Context) bool {
		_, err := h.userSvc.GetMeForAccessToken(ctx, userID, claims.ID, issuedAt)
		var inactive *api.ValidationError
		return !errors.Is(err, userservice.ErrAccessRevoked) && !errors.As(err, &inactive)
	}, nil
}

// integrationMayReceiveEvent applies the same least-privilege domain scopes
// to the shared event stream as to REST reads. Interactive app sessions are
// unrestricted; integration credentials fail closed for unknown event types.
func integrationMayReceiveEvent(r *http.Request, eventType string) bool {
	if !middleware.IsIntegrationCredential(r.Context()) {
		return true
	}
	domain := eventScopeDomain(eventType)
	if domain == "" {
		return false
	}
	return middleware.CredentialHasScope(r.Context(), domain+":read")
}

func eventScopeDomain(eventType string) string {
	prefix, _, _ := strings.Cut(eventType, ":")
	switch prefix {
	case "list", "shopping", "product", "store":
		return "lists"
	case "chore", "subtask", "chore_template":
		return "chores"
	case "settlement", "expense", "split", "recurring_expense":
		return "finance"
	case "recipe", "collection", "meal_plan":
		return "recipes"
	case "pinwall":
		return "pinwall"
	case "notification":
		return "notifications"
	case "grocery":
		return "groceries"
	case "attachment":
		return "attachments"
	case "group", "member", "presence":
		return "groups"
	default:
		return ""
	}
}

// sseFrame keeps the old data-only wire shape for transient and legacy
// events, while adding the standard id field for durable events. Existing
// clients ignore the additional line and continue parsing data as before.
func sseFrame(id string, data []byte) string {
	if id == "" {
		return fmt.Sprintf("data: %s\n\n", data)
	}
	return fmt.Sprintf("id: %s\ndata: %s\n\n", id, data)
}

// replaysBefore reports whether replay holds an event from before joined.
func replaysBefore(replay []sse.Event, joined time.Time) bool {
	for _, event := range replay {
		if !event.Time.IsZero() && event.Time.Before(joined) {
			return true
		}
	}
	return false
}

// headAhead reports whether head is past the last replayed event's id.
func headAhead(head string, replay []sse.Event) bool {
	if len(replay) == 0 {
		return true
	}
	h, err := strconv.ParseInt(head, 10, 64)
	if err != nil {
		return false
	}
	last, err := strconv.ParseInt(replay[len(replay)-1].ID, 10, 64)
	return err != nil || h > last
}
