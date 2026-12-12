package handlers

import (
	"bufio"
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/middleware"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// streamServer serves the event stream next to the routes that end someone's
// access to it: removing a member, changing a password, signing out,
// deleting the account and revoking a credential.
type streamServer struct {
	*httptest.Server
	credentials *services.IntegrationCredentialService
}

// newStreamServer keeps the production keep-alive and access-check
// intervals when keepAlive is zero; otherwise every keep-alive re-checks
// access.
func newStreamServer(t *testing.T, keepAlive time.Duration) *streamServer {
	t.Helper()
	hub := sse.New()
	groupRepo, userRepo, authRepo := newTestGroupRepo(), newTestUserRepo(), newTestAuthRepo()
	mail := &captureMailService{}
	userSvc := services.NewUserService(userRepo, authRepo, testJWT, newTestPasswordService(), mail)
	credentials := services.NewIntegrationCredentialService(repositories.NewIntegrationCredentialRepository(testDB), groupRepo)
	groupSvc := services.NewGroupService(groupRepo, userRepo)
	groupSvc.SetHub(hub)
	stream := NewSSEHandler(hub, testJWT, userSvc, groupRepo, credentials)
	if keepAlive > 0 {
		stream.keepAlive = keepAlive
		stream.accessCheck = keepAlive
	}
	guestSvc := services.NewGuestServiceWithAuth(userRepo, testJWT, newTestPasswordService(), authRepo, mail)
	auth := NewAuthHandler(testCfg, userSvc, guestSvc, services.NewOAuthService(userRepo, authRepo, testJWT, nil, nil), testJWT)
	auth.SetIntegrationCredentialService(credentials)

	r := chi.NewRouter()
	r.Route("/api/v1", func(r chi.Router) {
		stream.RegisterRoutes(r)
		auth.RegisterRoutes(r)
		r.Group(func(r chi.Router) {
			r.Use(middleware.AuthWithCredentials(testJWT, userSvc, credentials))
			NewGroupHandler(groupSvc).RegisterRoutes(r)
		})
	})
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)
	return &streamServer{Server: srv, credentials: credentials}
}

// openStream opens the household's event stream and returns a channel that
// closes when the server ends it.
func (s *streamServer) openStream(t *testing.T, groupID uuid.UUID, token string) <-chan struct{} {
	t.Helper()
	said := s.openStreamSaying(t, groupID, token)
	ended := make(chan struct{})
	go func() {
		<-said
		close(ended)
	}()
	return ended
}

// openStreamSaying opens the household's event stream and returns a channel
// that receives everything the stream said after its first ping once the
// server ends it.
func (s *streamServer) openStreamSaying(t *testing.T, groupID uuid.UUID, token string) <-chan string {
	t.Helper()
	req, err := http.NewRequest(http.MethodGet, s.URL+"/api/v1/events?group_id="+groupID.String(), nil)
	require.NoError(t, err)
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := s.Client().Do(req)
	require.NoError(t, err)
	t.Cleanup(func() { _ = resp.Body.Close() })
	require.Equal(t, http.StatusOK, resp.StatusCode)
	body := bufio.NewReader(resp.Body)
	first, err := body.ReadString('\n')
	require.NoError(t, err)
	require.Equal(t, ": ping\n", first, "the stream is live")
	said := make(chan string, 1)
	go func() {
		rest, _ := io.ReadAll(body)
		said <- string(rest)
	}()
	return said
}

func (s *streamServer) do(t *testing.T, method, path, body, token string) (int, string) {
	t.Helper()
	req, err := http.NewRequest(method, s.URL+path, strings.NewReader(body))
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := s.Client().Do(req)
	require.NoError(t, err)
	defer resp.Body.Close()
	raw, err := io.ReadAll(resp.Body)
	require.NoError(t, err)
	return resp.StatusCode, string(raw)
}

func requireStreamEnds(t *testing.T, ended <-chan struct{}, within time.Duration) {
	t.Helper()
	select {
	case <-ended:
	case <-time.After(within):
		t.Fatalf("the event stream was still open %s later", within)
	}
}

func requireStreamOpen(t *testing.T, ended <-chan struct{}) {
	t.Helper()
	select {
	case <-ended:
		t.Fatal("the event stream ended")
	default:
	}
}

func newStreamHousehold(t *testing.T, admin *models.User) *models.Group {
	t.Helper()
	g := &models.Group{ID: uuid.New(), Name: "Flat", CreatedBy: admin.ID, Currency: "EUR"}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), g))
	addTestMembership(t, g.ID, admin.ID, "admin")
	return g
}

// A removed member's stream ends the moment they are removed, well before
// the stream's own periodic checks come round.
func TestEventStream_EndsWhenMemberRemoved(t *testing.T) {
	clearTables(t)
	srv := newStreamServer(t, 0)
	admin := createTestUser(t, "stream-admin@example.com", "Password123!")
	member := createTestUser(t, "stream-member@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	addTestMembership(t, group.ID, member.ID, "member")
	adminToken := generateTestToken(admin.ID)

	adminStream := srv.openStream(t, group.ID, adminToken)
	memberStream := srv.openStream(t, group.ID, generateTestToken(member.ID))

	code, body := srv.do(t, http.MethodDelete, "/api/v1/groups/"+group.ID.String()+"/members/"+member.ID.String(), "", adminToken)
	require.Equal(t, http.StatusNoContent, code, body)
	requireStreamEnds(t, memberStream, 2*time.Second)
	requireStreamOpen(t, adminStream)
}

// A person a household ends for hears why on their stream before it ends:
// that event is what moves their app off the household.
func TestEventStream_SaysWhyBeforeItEnds(t *testing.T) {
	clearTables(t)
	srv := newStreamServer(t, 0)
	admin := createTestUser(t, "stream-why-admin@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	adminToken := generateTestToken(admin.ID)
	member := func(t *testing.T, name string) (*models.User, string) {
		u := createTestUser(t, "stream-why-"+name+"@example.com", "Password123!")
		addTestMembership(t, group.ID, u.ID, "member")
		return u, generateTestToken(u.ID)
	}
	heard := func(t *testing.T, said <-chan string) string {
		t.Helper()
		select {
		case text := <-said:
			return text
		case <-time.After(2 * time.Second):
			t.Fatal("the event stream was still open 2s later")
			return ""
		}
	}

	t.Run("removed by an admin", func(t *testing.T) {
		u, token := member(t, "removed")
		said := srv.openStreamSaying(t, group.ID, token)
		code, body := srv.do(t, http.MethodDelete, "/api/v1/groups/"+group.ID.String()+"/members/"+u.ID.String(), "", adminToken)
		require.Equal(t, http.StatusNoContent, code, body)
		text := heard(t, said)
		require.Contains(t, text, `"type":"member:removed"`)
		require.Contains(t, text, `"user_id":"`+u.ID.String()+`"`)
	})
	t.Run("left on another device", func(t *testing.T) {
		u, token := member(t, "left")
		said := srv.openStreamSaying(t, group.ID, token)
		code, body := srv.do(t, http.MethodDelete, "/api/v1/groups/"+group.ID.String()+"/members/"+u.ID.String(), "", token)
		require.Equal(t, http.StatusNoContent, code, body)
		text := heard(t, said)
		require.Contains(t, text, `"type":"member:left"`)
		require.Contains(t, text, `"user_id":"`+u.ID.String()+`"`)
	})
	t.Run("household deleted", func(t *testing.T) {
		_, token := member(t, "housemate")
		housemate := srv.openStreamSaying(t, group.ID, token)
		own := srv.openStreamSaying(t, group.ID, adminToken)
		code, body := srv.do(t, http.MethodDelete, "/api/v1/groups/"+group.ID.String(), "", adminToken)
		require.Equal(t, http.StatusNoContent, code, body)
		require.Contains(t, heard(t, housemate), `"type":"group:deleted"`)
		require.Contains(t, heard(t, own), `"type":"group:deleted"`)
	})
}

// A stream ends at its next keep-alive once the session or credential that
// opened it is revoked or its account is deleted; a housemate's stream goes on.
func TestEventStream_EndsWhenAccessRevoked(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	_, _ = testDB.Exec(ctx, "DELETE FROM integration_credentials")
	t.Cleanup(func() { _, _ = testDB.Exec(context.Background(), "DELETE FROM integration_credentials") })
	srv := newStreamServer(t, 100*time.Millisecond)
	admin := createTestUser(t, "stream-owner@example.com", "Password123!")
	group := newStreamHousehold(t, admin)
	housemate := srv.openStream(t, group.ID, generateTestToken(admin.ID))

	member := func(t *testing.T, name string) (*models.User, string) {
		u := createTestUser(t, "stream-"+name+"@example.com", "Password123!")
		addTestMembership(t, group.ID, u.ID, "member")
		return u, generateTestToken(u.ID)
	}

	t.Run("password changed", func(t *testing.T) {
		_, token := member(t, "password")
		ended := srv.openStream(t, group.ID, token)
		code, body := srv.do(t, http.MethodPost, "/api/v1/auth/change-password", `{"old_password":"Password123!","new_password":"Another-Passw0rd!"}`, token)
		require.Equal(t, http.StatusOK, code, body)
		requireStreamEnds(t, ended, 2*time.Second)
	})
	t.Run("signed out", func(t *testing.T) {
		_, token := member(t, "logout")
		ended := srv.openStream(t, group.ID, token)
		code, body := srv.do(t, http.MethodPost, "/api/v1/auth/logout", `{}`, token)
		require.Equal(t, http.StatusNoContent, code, body)
		requireStreamEnds(t, ended, 2*time.Second)
	})
	t.Run("account deleted", func(t *testing.T) {
		_, token := member(t, "deleted")
		ended := srv.openStream(t, group.ID, token)
		code, body := srv.do(t, http.MethodDelete, "/api/v1/auth/me", "", token)
		require.Equal(t, http.StatusNoContent, code, body)
		requireStreamEnds(t, ended, 2*time.Second)
	})
	t.Run("credential revoked", func(t *testing.T) {
		u, session := member(t, "integration")
		credential, token, err := srv.credentials.Create(ctx, u.ID, services.CreateIntegrationCredentialInput{
			Name: "home assistant", GroupIDs: []uuid.UUID{group.ID}, Scopes: []string{"read"},
		})
		require.NoError(t, err)
		ended := srv.openStream(t, group.ID, token)
		code, body := srv.do(t, http.MethodDelete, "/api/v1/auth/integration-credentials/"+credential.ID.String(), "", session)
		require.Equal(t, http.StatusNoContent, code, body)
		requireStreamEnds(t, ended, 2*time.Second)
	})
	requireStreamOpen(t, housemate)
}

// countingGroupRepo counts the membership lookups an event stream makes.
type countingGroupRepo struct {
	repositories.GroupRepo
	lookups atomic.Int32
}

func (c *countingGroupRepo) GetMembership(ctx context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error) {
	c.lookups.Add(1)
	return c.GroupRepo.GetMembership(ctx, groupID, userID)
}

// An idle stream sends a keep-alive every interval but re-checks its access
// once per access-check period, not on every keep-alive.
func TestEventStream_KeepAlivesDoNotEachRecheckAccess(t *testing.T) {
	clearTables(t)
	groups := &countingGroupRepo{GroupRepo: newTestGroupRepo()}
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), &captureMailService{})
	stream := NewSSEHandler(sse.New(), testJWT, userSvc, groups)
	stream.keepAlive = 10 * time.Millisecond
	stream.accessCheck = 100 * time.Millisecond // every 10th keep-alive
	r := chi.NewRouter()
	r.Route("/api/v1", stream.RegisterRoutes)
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)

	owner := createTestUser(t, "stream-idle@example.com", "Password123!")
	group := newStreamHousehold(t, owner)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, srv.URL+"/api/v1/events?group_id="+group.ID.String(), nil)
	require.NoError(t, err)
	req.Header.Set("Authorization", "Bearer "+generateTestToken(owner.ID))
	resp, err := srv.Client().Do(req)
	require.NoError(t, err)
	defer resp.Body.Close()
	require.Equal(t, http.StatusOK, resp.StatusCode)

	body := bufio.NewReader(resp.Body)
	for keepAlives := 0; keepAlives < 20; {
		line, err := body.ReadString('\n')
		require.NoError(t, err)
		if line == ": keep-alive\n" {
			keepAlives++
		}
	}
	// One lookup to open the stream, then one at the 10th and 20th
	// keep-alives (a fourth if the server has raced ahead); each keep-alive
	// checking would make 21.
	lookups := groups.lookups.Load()
	require.GreaterOrEqual(t, lookups, int32(3))
	require.LessOrEqual(t, lookups, int32(4))
}

// membershipLookupFails stands in for a database that drops the membership
// query (a timeout, a restart).
type membershipLookupFails struct {
	repositories.GroupRepo
}

func (membershipLookupFails) GetMembership(context.Context, uuid.UUID, uuid.UUID) (*models.GroupMembership, error) {
	return nil, context.DeadlineExceeded
}

// A failed membership lookup is the server's trouble, not a refusal: the app
// stops asking for a household it was refused, but retries a server error.
func TestEventStream_MembershipLookupErrorIsNotARefusal(t *testing.T) {
	clearTables(t)
	member := createTestUser(t, "stream-db-down@example.com", "Password123!")
	group := newStreamHousehold(t, member)
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), &captureMailService{})
	stream := NewSSEHandler(sse.New(), testJWT, userSvc, membershipLookupFails{newTestGroupRepo()})
	r := chi.NewRouter()
	r.Route("/api/v1", stream.RegisterRoutes)
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)

	code, _ := openFrames(t, srv, group.ID, generateTestToken(member.ID), "")
	require.Equal(t, http.StatusInternalServerError, code)
}
