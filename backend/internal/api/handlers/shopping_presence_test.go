package handlers

import (
	"bufio"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

func newShoppingServer(t *testing.T) (*httptest.Server, *sse.Hub) {
	t.Helper()
	hub := sse.New()
	userSvc := services.NewUserService(newTestUserRepo(), newTestAuthRepo(), testJWT, newTestPasswordService(), &captureMailService{})
	stream := NewSSEHandler(hub, testJWT, userSvc, newTestGroupRepo())
	presence := NewShoppingPresenceHandler(services.NewShoppingPresenceService(newTestListRepo(), newTestGroupRepo(), hub))
	r := chi.NewRouter()
	r.Route("/api/v1", func(r chi.Router) {
		stream.RegisterRoutes(r)
		r.Group(func(r chi.Router) {
			r.Use(testAuthMiddleware)
			presence.RegisterRoutes(r)
		})
	})
	srv := httptest.NewServer(r)
	t.Cleanup(srv.Close)
	return srv, hub
}

func shoppingCall(t *testing.T, srv *httptest.Server, method, path string, body any, token string) int {
	t.Helper()
	var payload *strings.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		require.NoError(t, err)
		payload = strings.NewReader(string(raw))
	} else {
		payload = strings.NewReader("")
	}
	req, err := http.NewRequest(method, srv.URL+path, payload)
	require.NoError(t, err)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := srv.Client().Do(req)
	require.NoError(t, err)
	_ = resp.Body.Close()
	return resp.StatusCode
}

type shopperFrame struct {
	UserID  string   `json:"user_id"`
	ListIDs []string `json:"list_ids"`
	StaleIn int      `json:"stale_in"`
}

// nextShopping reads frames until the next "presence:shopping" one.
func nextShopping(t *testing.T, body *bufio.Reader) []shopperFrame {
	t.Helper()
	done := make(chan []shopperFrame, 1)
	go func() {
		for {
			var lines []string
			for {
				line, err := body.ReadString('\n')
				if err != nil {
					close(done)
					return
				}
				line = strings.TrimSuffix(line, "\n")
				if line == "" {
					break
				}
				lines = append(lines, line)
			}
			for _, line := range lines {
				data, ok := strings.CutPrefix(line, "data: ")
				if !ok {
					continue
				}
				var ev struct {
					Type    string `json:"type"`
					Payload struct {
						Shoppers []shopperFrame `json:"shoppers"`
					} `json:"payload"`
				}
				if json.Unmarshal([]byte(data), &ev) == nil && ev.Type == sse.ShoppingEventType {
					done <- ev.Payload.Shoppers
					return
				}
			}
		}
	}()
	select {
	case got, ok := <-done:
		require.True(t, ok, "the stream ended before a shopping event")
		return got
	case <-time.After(5 * time.Second):
		t.Fatal("no shopping event")
		return nil
	}
}

func newShoppingList(t *testing.T, groupID uuid.UUID, name string) *models.List {
	t.Helper()
	l := &models.List{GroupID: groupID, Name: name, Type: "shopping"}
	require.NoError(t, newTestListRepo().CreateList(context.Background(), l))
	return l
}

// A housemate starting a trip shows on the others' streams with the
// household's own lists only, and goes when the trip ends.
func TestShoppingNow_HousematesHearTheTripAndItsEnd(t *testing.T) {
	clearTables(t)
	srv, _ := newShoppingServer(t)
	alex := createTestUser(t, "shop-alex@example.com", "Password123!")
	sam := createTestUser(t, "shop-sam@example.com", "Password123!")
	group := newStreamHousehold(t, alex)
	addTestMembership(t, group.ID, sam.ID, "member")
	groceries := newShoppingList(t, group.ID, "Groceries")
	strangers := createTestUser(t, "shop-other@example.com", "Password123!")
	elsewhere := newShoppingList(t, newStreamHousehold(t, strangers).ID, "Theirs")

	code, stream := openFrames(t, srv, group.ID, generateTestToken(sam.ID), "")
	require.Equal(t, http.StatusOK, code)

	require.Equal(t, http.StatusNoContent, shoppingCall(t, srv, http.MethodPut, "/api/v1/shopping/now", map[string]any{
		"group_id": group.ID,
		"list_ids": []uuid.UUID{groceries.ID, elsewhere.ID, uuid.New()},
	}, generateTestToken(alex.ID)))
	got := nextShopping(t, stream)
	require.Len(t, got, 1)
	require.Equal(t, alex.ID.String(), got[0].UserID)
	require.Equal(t, []string{groceries.ID.String()}, got[0].ListIDs, "only the household's own lists")
	require.Equal(t, int(sse.ShoppingStaleAfter/time.Second), got[0].StaleIn)

	require.Equal(t, http.StatusNoContent, shoppingCall(t, srv, http.MethodDelete,
		"/api/v1/shopping/now?group_id="+group.ID.String(), nil, generateTestToken(alex.ID)))
	require.Empty(t, nextShopping(t, stream))
}

// Someone who opens the household mid-trip sees it at once.
func TestShoppingNow_AStreamOpenedMidTripSeesIt(t *testing.T) {
	clearTables(t)
	srv, _ := newShoppingServer(t)
	alex := createTestUser(t, "shop-mid-alex@example.com", "Password123!")
	sam := createTestUser(t, "shop-mid-sam@example.com", "Password123!")
	group := newStreamHousehold(t, alex)
	addTestMembership(t, group.ID, sam.ID, "member")
	groceries := newShoppingList(t, group.ID, "Groceries")

	require.Equal(t, http.StatusNoContent, shoppingCall(t, srv, http.MethodPut, "/api/v1/shopping/now", map[string]any{
		"group_id": group.ID, "list_ids": []uuid.UUID{groceries.ID},
	}, generateTestToken(alex.ID)))

	code, stream := openFrames(t, srv, group.ID, generateTestToken(sam.ID), "")
	require.Equal(t, http.StatusOK, code)
	got := nextShopping(t, stream)
	require.Len(t, got, 1)
	require.Equal(t, alex.ID.String(), got[0].UserID)
}

// Only a member can say they are shopping a household's lists.
func TestShoppingNow_OutsidersAreRefused(t *testing.T) {
	clearTables(t)
	srv, hub := newShoppingServer(t)
	alex := createTestUser(t, "shop-own-alex@example.com", "Password123!")
	outsider := createTestUser(t, "shop-outsider@example.com", "Password123!")
	group := newStreamHousehold(t, alex)
	groceries := newShoppingList(t, group.ID, "Groceries")

	require.Equal(t, http.StatusForbidden, shoppingCall(t, srv, http.MethodPut, "/api/v1/shopping/now", map[string]any{
		"group_id": group.ID, "list_ids": []uuid.UUID{groceries.ID},
	}, generateTestToken(outsider.ID)))
	require.Empty(t, hub.Shoppers(group.ID.String()))
	require.Equal(t, http.StatusForbidden, shoppingCall(t, srv, http.MethodDelete,
		"/api/v1/shopping/now?group_id="+group.ID.String(), nil, generateTestToken(outsider.ID)))
}
