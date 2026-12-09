package handlers

import (
	"context"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
)

type pinwallLinkFixture struct {
	router  chi.Router
	token   string
	group   *models.Group
	other   *models.Group
	user    *models.User
	pinRepo *repositories.PinwallRepository
}

func newPinwallLinkFixture(t *testing.T) pinwallLinkFixture {
	t.Helper()
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "pinwalllink@example.com", "Password123!")
	groupRepo := newTestGroupRepo()
	group := &models.Group{Name: "Home", CreatedBy: user.ID}
	require.NoError(t, groupRepo.CreateGroup(ctx, group))
	other := &models.Group{Name: "Elsewhere", CreatedBy: user.ID}
	require.NoError(t, groupRepo.CreateGroup(ctx, other))
	for _, g := range []*models.Group{group, other} {
		require.NoError(t, groupRepo.CreateMembership(ctx, &models.GroupMembership{
			GroupID: g.ID, UserID: user.ID, Role: "admin",
		}))
	}
	pinRepo := repositories.NewPinwallRepository(testDB)
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	NewPinwallHandler(services.NewPinwallService(pinRepo, groupRepo)).RegisterRoutes(r)
	return pinwallLinkFixture{router: r, token: generateTestToken(user.ID), group: group, other: other, user: user, pinRepo: pinRepo}
}

func (f pinwallLinkFixture) insert(t *testing.T, kind string, groupID uuid.UUID) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	var err error
	ctx := context.Background()
	switch kind {
	case "list":
		err = testDB.QueryRow(ctx, `INSERT INTO lists (group_id, name, type) VALUES ($1, 'Groceries', 'shopping') RETURNING id`, groupID).Scan(&id)
	case "chore":
		err = testDB.QueryRow(ctx, `INSERT INTO chores (group_id, name, rotation_type, frequency) VALUES ($1, 'Bins', 'fixed', 'weekly') RETURNING id`, groupID).Scan(&id)
	case "expense":
		err = testDB.QueryRow(ctx, `INSERT INTO expenses (group_id, payer_id, amount, description, category) VALUES ($1, $2, 1200, 'Pizza', 'food') RETURNING id`, groupID, f.user.ID).Scan(&id)
	}
	require.NoError(t, err)
	return id
}

type pinwallLinkView struct {
	ID               string  `json:"id"`
	Content          string  `json:"content"`
	LinkedEntityType *string `json:"linked_entity_type"`
	LinkedEntityID   *string `json:"linked_entity_id"`
}

func (f pinwallLinkFixture) create(t *testing.T, body map[string]any) pinwallLinkView {
	t.Helper()
	body["group_id"] = f.group.ID.String()
	rec := execRequest(t, f.router, "POST", "/pinwall/posts", body, f.token)
	requireStatus(t, rec, 201)
	var out pinwallLinkView
	parseJSONResponse(t, rec, &out)
	return out
}

func (f pinwallLinkFixture) board(t *testing.T) map[string]pinwallLinkView {
	t.Helper()
	rec := execRequest(t, f.router, "GET", "/pinwall/posts?group_id="+f.group.ID.String(), nil, f.token)
	requireStatus(t, rec, 200)
	var posts []pinwallLinkView
	parseJSONResponse(t, rec, &posts)
	out := map[string]pinwallLinkView{}
	for _, p := range posts {
		out[p.Content] = p
	}
	return out
}

// A note linked to one of the household's chores, lists or expenses keeps
// its link on the server, so every member (and the author after a refresh)
// can open it.
func TestPinwallCreate_KeepsALinkToTheHouseholdsOwnEntity(t *testing.T) {
	f := newPinwallLinkFixture(t)
	for _, kind := range []string{"list", "chore", "expense"} {
		id := f.insert(t, kind, f.group.ID)
		created := f.create(t, map[string]any{
			"content": "see the " + kind, "linked_entity_type": kind, "linked_entity_id": id.String(),
		})
		require.NotNil(t, created.LinkedEntityType, kind)
		require.Equal(t, kind, *created.LinkedEntityType)
		require.Equal(t, id.String(), *created.LinkedEntityID)

		listed := f.board(t)["see the "+kind]
		require.NotNil(t, listed.LinkedEntityType, kind)
		require.Equal(t, kind, *listed.LinkedEntityType)
		require.Equal(t, id.String(), *listed.LinkedEntityID)
	}
}

// A link that names nothing of this household (another household's list, an
// id the app never got from the server, an unknown kind) is not stored, and
// the note itself is still pinned: losing a note over its link is worse.
func TestPinwallCreate_DropsALinkOutsideTheHousehold(t *testing.T) {
	f := newPinwallLinkFixture(t)
	foreign := f.insert(t, "list", f.other.ID)
	cases := map[string]map[string]any{
		"another household's list": {"linked_entity_type": "list", "linked_entity_id": foreign.String()},
		"an id never synced":       {"linked_entity_type": "list", "linked_entity_id": "local-1234"},
		"an unknown kind":          {"linked_entity_type": "recipe", "linked_entity_id": f.insert(t, "list", f.group.ID).String()},
		"a kind with no entity":    {"linked_entity_type": "chore", "linked_entity_id": uuid.NewString()},
	}
	for name, link := range cases {
		link["content"] = name
		created := f.create(t, link)
		require.Nil(t, created.LinkedEntityType, name)
		require.Nil(t, created.LinkedEntityID, name)
		listed, ok := f.board(t)[name]
		require.True(t, ok, name)
		require.Nil(t, listed.LinkedEntityType, name)
	}
}

// Deleting the linked list leaves the note on the board without a link to
// open, instead of a link to a list that is gone.
func TestPinwallList_DropsALinkToADeletedEntity(t *testing.T) {
	f := newPinwallLinkFixture(t)
	listID := f.insert(t, "list", f.group.ID)
	f.create(t, map[string]any{"content": "shopping", "linked_entity_type": "list", "linked_entity_id": listID.String()})
	require.NotNil(t, f.board(t)["shopping"].LinkedEntityType)

	_, err := testDB.Exec(context.Background(), `DELETE FROM lists WHERE id = $1`, listID)
	require.NoError(t, err)

	note, ok := f.board(t)["shopping"]
	require.True(t, ok)
	require.Nil(t, note.LinkedEntityType)
	require.Nil(t, note.LinkedEntityID)
}
