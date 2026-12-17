package handlers

import (
	"context"
	"net/http/httptest"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// Home Assistant listening to the household's stream day and night is not
// its owner being here: who's here counts only people with the app open.
func TestEventStream_IntegrationIsNotSomeoneHere(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	_, _ = testDB.Exec(ctx, "DELETE FROM integration_credentials")
	t.Cleanup(func() { _, _ = testDB.Exec(context.Background(), "DELETE FROM integration_credentials") })
	hub := sse.New()
	groupRepo, userRepo, authRepo := newTestGroupRepo(), newTestUserRepo(), newTestAuthRepo()
	userSvc := services.NewUserService(userRepo, authRepo, testJWT, newTestPasswordService(), &captureMailService{})
	credentials := services.NewIntegrationCredentialService(repositories.NewIntegrationCredentialRepository(testDB), groupRepo)
	r := chi.NewRouter()
	r.Route("/api/v1", NewSSEHandler(hub, testJWT, userSvc, groupRepo, credentials).RegisterRoutes)
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)
	s := &streamServer{Server: srv, credentials: credentials}

	owner := createTestUser(t, "here-owner@example.com", "Password123!")
	group := newStreamHousehold(t, owner)
	_, token, err := credentials.Create(ctx, owner.ID, services.CreateIntegrationCredentialInput{
		Name: "home assistant", GroupIDs: []uuid.UUID{group.ID}, Scopes: []string{"read"},
	})
	require.NoError(t, err)

	s.openStream(t, group.ID, token)
	require.Empty(t, hub.OnlineUserIDs(group.ID.String()), "an integration's stream shows its owner here")

	s.openStream(t, group.ID, generateTestToken(owner.ID))
	require.Equal(t, []string{owner.ID.String()}, hub.OnlineUserIDs(group.ID.String()))
}
