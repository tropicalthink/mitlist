package handlers

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"slices"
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
	// openingReplay is how far back a stream is told what the household did:
	// from now without a cursor, else from the cursor (see Events).
	openingReplay time.Duration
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
		openingReplay:     15 * time.Second,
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
	if app := r.Header.Get(listOpsClientHeader); validListOpsClientID.MatchString(app) {
		subscribeOpts.App = app
	}
	var wants func(string) bool
	if subscribeOpts.Unseen {
		wants = credentialEvents(r.Context())
	}
	stream := sse.NewStream(user.ID.String(), wants)
	if !h.hub.Join(groupID, user.ID.String(), middleware.LimitAddress(r), subscribeOpts, stream) {
		w.Header().Set("Retry-After", "30")
		api.RespondJSON(w, http.StatusTooManyRequests, map[string]string{
			"error":   "too many active event streams",
			"message": "close another live connection and try again shortly",
		})
		return
	}

	// Subscribe before loading the replay. Events arriving while the query is
	// running wait in stream; the sent-ID set below removes the overlap and
	// guarantees that no mutation falls between the replay and live stream.
	// Where the log stands, read before the replay: every event of this
	// household at or below it is in the replay, and every later one is in
	// the replay or waiting in stream. A cursor read after the replay could
	// pass an event still waiting there, and a client dropping right after it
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
	// A stream without a cursor is an app that has just opened. It read the
	// household's things a moment ago, on other connections, and nothing says
	// whether each of those reads came before this stream joined or after:
	// what a housemate did in between would be in neither, and the app would
	// show the older state until something else changed. So the stream starts
	// with what the household did in the last moments (since they moved in,
	// if that was later). An app hears again what its reads already hold, and
	// takes it as it takes any replay.
	// A stream may have ended between two events that came in the wrong order:
	// the cursor is then past one the app never heard, and nothing would ever
	// bring that. So a replay starts a moment before the cursor, and the app
	// leaves out what it heard already. Not for connections: an automation
	// would run twice.
	var before []sse.Event
	if lastEventID != "" && replayErr == nil && !subscribeOpts.Unseen {
		before, replayErr = h.hub.UpTo(r.Context(), groupID, lastEventID, h.openingReplay, membership.JoinedAt, openingReplayMost)
	}
	if lastEventID == "" && replayErr == nil {
		if recent, err := h.hub.Recent(r.Context(), groupID, h.openingReplay, membership.JoinedAt, openingReplayMost); err == nil {
			replay = recent
		}
	}
	if replayErr != nil {
		h.hub.Leave(groupID, stream)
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

	replay = withoutUndoneGoing(append(before, replay...), user.ID.String())
	replay = slices.DeleteFunc(replay, func(event sse.Event) bool {
		// An app too old to leave out what it heard (1.2.0 and before) would
		// say a second time that somebody joined.
		again := subscribeOpts.App == "" && event.Type == "member:joined" &&
			slices.ContainsFunc(before, func(b sse.Event) bool { return b.ID == event.ID })
		return again || event.ID != "" && event.ID == lastEventID
	})

	if !subscribeOpts.Unseen {
		h.hub.Describe(r.Context(), replay, func(_, writer string) bool { return writer == "" || writer != subscribeOpts.App })
	}

	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no") // disable nginx buffering

	// Everything the stream starts with goes in one write. First a ping, so the
	// client knows the stream is live, then the replay.
	var opening bytes.Buffer
	opening.WriteString(": ping\n\n")
	replayed := make(map[string]struct{}, len(replay))
	for _, event := range replay {
		if event.ID != "" {
			replayed[event.ID] = struct{}{}
		}
		if wants != nil && !wants(event.Type) {
			continue
		}
		if frame, err := sse.NewFrame(event); err == nil {
			opening.Write(frame.Wire)
		}
	}

	// An id-only frame with the head, so the client has a replay cursor even
	// before this household's first event and a reconnect replays the gap
	// instead of refetching everything. Skipped when the replay already
	// ended at or past it. Old clients skip a frame without data.
	if headErr == nil && head != "" && headAhead(head, replay) {
		opening.WriteString("id: " + head + "\n\n")
	}

	// A stream that takes deltas starts from the whole set.
	if subscribeOpts.PresenceDelta {
		if frame, err := h.hub.PresenceFrame(groupID); err == nil {
			opening.Write(frame.Wire)
		}
	}

	// The connection is the stream's from here on, and the request is over: an
	// open app would otherwise keep all that serving a request takes (its
	// buffers, its contexts and a goroutine as deep as the middleware) while
	// it says nothing.
	conn, err := takeOver(w)
	if err != nil {
		h.hub.Leave(groupID, stream)
		api.RespondError(w, fmt.Errorf("sse: take over the connection: %w", err))
		return
	}
	open := &openStream{
		SSEHandler: h, stream: stream, group: parsedGroupID, user: user.ID,
		signedIn: signedIn, wholePresence: !subscribeOpts.PresenceDelta,
	}
	open.timer = time.AfterFunc(time.Hour, open.tick)
	chunked := r.ProtoAtLeast(1, 1)
	stream.Open(conn, chunked, responseHead(w.Header(), chunked), opening.Bytes(), replayed, open.gone)
	open.timer.Reset(h.keepAlive)
	// Announce presence now that this client is subscribed; the broadcast also
	// delivers the current roster to the just-connected viewer.
	h.hub.BroadcastPresence(groupID)

	// Who is out shopping right now, for a viewer who connects mid-trip. Sent
	// only while someone is, so most streams never carry it.
	if len(h.hub.Shoppers(groupID)) > 0 && (wants == nil || wants(sse.ShoppingEventType)) {
		if ev, err := h.hub.ShoppingEvent(groupID); err == nil {
			if frame, err := sse.NewFrame(ev); err == nil {
				stream.Say(frame.Wire)
			}
		}
	}
}

// takeOver takes the connection out of the HTTP server's hands.
func takeOver(w http.ResponseWriter) (net.Conn, error) {
	// The server's own writer, under what the middleware put around it.
	for {
		around, ok := w.(interface{ Unwrap() http.ResponseWriter })
		if !ok {
			break
		}
		w = around.Unwrap()
	}
	server, ok := w.(http.Hijacker)
	if !ok {
		return nil, errors.New("streaming unsupported")
	}
	conn, _, err := server.Hijack()
	if err != nil {
		return nil, err
	}
	// The server's limits on reading a request and writing an answer.
	return conn, conn.SetDeadline(time.Time{})
}

// responseHead is the head of the answer, with what the middleware set.
func responseHead(header http.Header, chunked bool) []byte {
	var b bytes.Buffer
	b.WriteString("HTTP/1.1 200 OK\r\n")
	header.Set("Date", time.Now().UTC().Format(http.TimeFormat))
	header.Set("Connection", "close")
	if chunked {
		header.Set("Transfer-Encoding", "chunked")
	}
	_ = header.Write(&b)
	b.WriteString("\r\n")
	return b.Bytes()
}

// openStream keeps a stream alive, and its access checked.
type openStream struct {
	*SSEHandler
	stream      *sse.Stream
	group, user uuid.UUID
	signedIn    func(context.Context) bool
	// wholePresence: an app from before deltas, which is told everyone online
	// on every keep-alive.
	wholePresence bool
	timer         *time.Timer
	ticks         int
	unchecked     time.Duration // how long ago access was checked
}

var keepAliveFrame = []byte(": keep-alive\n\n")

// tick sends what keeps proxies from closing a quiet connection.
func (o *openStream) tick() {
	if o.stream.Ended() {
		return
	}
	o.ticks++
	o.stream.ForgetReplay()
	if o.unchecked += o.keepAlive; o.unchecked >= o.accessCheck {
		o.unchecked = 0
		if !o.mayStay() {
			o.stream.End()
			return
		}
	}
	say := keepAliveFrame
	// A delta stream gets the whole set again every presenceResyncTicks
	// keep-alives, which mends a delta lost to a stream that was behind.
	if o.wholePresence || o.ticks%presenceResyncTicks == 0 {
		if frame, err := o.hub.PresenceFrame(o.group.String()); err == nil {
			say = slices.Concat(keepAliveFrame, frame.Wire)
		}
	}
	if !o.stream.Say(say) {
		o.stream.End()
		return
	}
	o.timer.Reset(o.keepAlive)
}

// mayStay has the stream prove its access again, so a revoked session or
// credential, a deleted account or a membership that ended without an event
// loses the stream within accessCheck. A look-up that failed keeps it; the
// next one asks again.
func (o *openStream) mayStay() bool {
	ctx, cancel := context.WithTimeout(context.Background(), middleware.RequestDeadline)
	defer cancel()
	if !o.signedIn(ctx) {
		return false
	}
	_, err := o.groupRepo.GetMembership(ctx, o.group, o.user)
	return !errors.Is(err, pgx.ErrNoRows)
}

// gone tells everyone who is still there that this viewer left.
func (o *openStream) gone() {
	o.timer.Stop()
	o.hub.Leave(o.group.String(), o.stream)
	o.hub.BroadcastPresence(o.group.String())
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

// credentialEvents says which events ctx's integration may hear. It applies the same least-privilege domain scopes
// to the shared event stream as to REST reads, and fails closed for unknown
// event types. Interactive app sessions are unrestricted.
func credentialEvents(ctx context.Context) func(eventType string) bool {
	ctx = context.WithoutCancel(ctx)
	return func(eventType string) bool {
		domain := eventScopeDomain(eventType)
		return domain != "" && middleware.CredentialHasScope(ctx, domain+":read")
	}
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

// openingReplayMost is how many events openingReplay may bring.
const openingReplayMost = 500

// replaysBefore reports whether replay holds an event from before joined.
func replaysBefore(replay []sse.Event, joined time.Time) bool {
	for _, event := range replay {
		if !event.Time.IsZero() && event.Time.Before(joined) {
			return true
		}
	}
	return false
}

// withoutUndoneGoing is replay without the news that userID left or was
// removed, where it goes on to say that they are back (taken out by mistake,
// Undo): an app takes such news about its own person as the end of their
// living there, whatever comes after it, and leaves the household.
func withoutUndoneGoing(replay []sse.Event, userID string) []sse.Event {
	about := func(event sse.Event) bool {
		var who struct {
			UserID string `json:"user_id"`
		}
		return json.Unmarshal(event.Payload, &who) == nil && who.UserID == userID
	}
	back := -1
	for i, event := range replay {
		if event.Type == "member:joined" && about(event) {
			back = i
		}
	}
	kept := replay[:0:0]
	for i, event := range replay {
		if i < back && (event.Type == "member:removed" || event.Type == "member:left") && about(event) {
			continue
		}
		kept = append(kept, event)
	}
	return kept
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
