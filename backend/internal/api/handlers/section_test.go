package handlers

import (
	"net/http"
	"testing"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
)

func newSectionRouter(t *testing.T) chi.Router {
	t.Helper()
	h := NewSectionHandler(services.NewSectionService(repositories.NewSectionRepository(testDB), newTestGroupRepo(), sse.New()))
	r := chi.NewRouter()
	r.Use(testAuthMiddleware)
	r.Route("/api/v1", h.RegisterRoutes)
	return r
}

type sectionView struct {
	ID        uuid.UUID   `json:"id"`
	Name      string      `json:"name"`
	MemberIDs []uuid.UUID `json:"member_ids"`
	ListIDs   []uuid.UUID `json:"list_ids"`
}

// A hall lives by kitchen (plans/064, sections): an admin makes the
// kitchens, people put themselves in theirs, a list can belong to one. Only
// an admin makes or renames sections; anyone joins or leaves one; someone
// who leaves the household drops out of their section by themselves.
func TestSections_KitchensOfAHall(t *testing.T) {
	clearTables(t)
	groups, _ := newGroupRouter(t)
	sections := newSectionRouter(t)
	lists, _ := newListRouter(t)
	admin := createTestUser(t, "sections-admin@example.com", "Password123!")
	ana := createTestUser(t, "sections-ana@example.com", "Password123!")
	ben := createTestUser(t, "sections-ben@example.com", "Password123!")
	adminTok, anaTok, benTok := generateTestToken(admin.ID), generateTestToken(ana.ID), generateTestToken(ben.ID)
	gid := createGroupViaAPI(t, groups, adminTok, "Hall")
	for _, tok := range []string{anaTok, benTok} {
		requireStatus(t, joinViaAPI(t, groups, tok, mintInviteViaAPI(t, groups, adminTok, gid)), http.StatusOK)
	}
	base := "/api/v1/groups/" + gid.String() + "/sections"
	read := func(tok string) []sectionView {
		rec := execRequest(t, sections, "GET", base, nil, tok)
		requireStatus(t, rec, http.StatusOK)
		var body struct {
			Sections []sectionView `json:"sections"`
		}
		parseJSONResponse(t, rec, &body)
		return body.Sections
	}
	require.Empty(t, read(anaTok), "a household without sections sends none")

	requireStatus(t, execRequest(t, sections, "POST", base, map[string]any{"name": "Kitchen 1"}, anaTok), http.StatusForbidden)
	rec := execRequest(t, sections, "POST", base, map[string]any{"name": "Kitchen 1"}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var k1 sectionView
	parseJSONResponse(t, rec, &k1)
	requireStatus(t, execRequest(t, sections, "POST", base, map[string]any{"name": "kitchen 1"}, adminTok), http.StatusConflict)
	requireStatus(t, execRequest(t, sections, "POST", base, map[string]any{"name": "  "}, adminTok), http.StatusBadRequest)

	requireStatus(t, execRequest(t, sections, "POST", base+"/"+k1.ID.String()+"/members/me", nil, anaTok), http.StatusNoContent)
	requireStatus(t, execRequest(t, sections, "POST", base+"/"+k1.ID.String()+"/members/me", nil, anaTok), http.StatusNoContent)
	requireStatus(t, execRequest(t, sections, "PUT", base+"/"+k1.ID.String()+"/members", map[string]any{"user_ids": []uuid.UUID{ana.ID, ben.ID}}, anaTok), http.StatusForbidden)
	requireStatus(t, execRequest(t, sections, "PUT", base+"/"+k1.ID.String()+"/members", map[string]any{"user_ids": []uuid.UUID{ana.ID, uuid.New()}}, adminTok), http.StatusBadRequest)
	requireStatus(t, execRequest(t, sections, "PUT", base+"/"+k1.ID.String()+"/members", map[string]any{"user_ids": []uuid.UUID{ana.ID, ben.ID}}, adminTok), http.StatusNoContent)

	rec = execRequest(t, lists, "POST", "/api/v1/lists", map[string]any{"group_id": gid, "name": "Kitchen 1 shop", "type": "shopping"}, anaTok)
	requireStatus(t, rec, http.StatusCreated)
	var list struct {
		ID uuid.UUID `json:"id"`
	}
	parseJSONResponse(t, rec, &list)
	requireStatus(t, execRequest(t, sections, "PUT", "/api/v1/lists/"+list.ID.String()+"/section", map[string]any{"section_id": k1.ID}, benTok), http.StatusNoContent)

	got := read(benTok)
	require.Len(t, got, 1)
	require.Equal(t, "Kitchen 1", got[0].Name)
	require.ElementsMatch(t, []uuid.UUID{ana.ID, ben.ID}, got[0].MemberIDs)
	require.Equal(t, []uuid.UUID{list.ID}, got[0].ListIDs)

	// Ben moves out of the household: he is no longer in Kitchen 1.
	requireStatus(t, execRequest(t, groups, "DELETE", "/api/v1/groups/"+gid.String()+"/members/"+ben.ID.String(), nil, benTok), http.StatusNoContent)
	require.Equal(t, []uuid.UUID{ana.ID}, read(anaTok)[0].MemberIDs)

	requireStatus(t, execRequest(t, sections, "DELETE", base+"/"+k1.ID.String()+"/members/me", nil, anaTok), http.StatusNoContent)
	requireStatus(t, execRequest(t, sections, "PATCH", base+"/"+k1.ID.String(), map[string]any{"name": "Kitchen One"}, adminTok), http.StatusOK)
	requireStatus(t, execRequest(t, sections, "DELETE", base+"/"+k1.ID.String(), nil, adminTok), http.StatusNoContent)
	require.Empty(t, read(anaTok))
	var section *uuid.UUID
	require.NoError(t, testDB.QueryRow(t.Context(), "SELECT section_id FROM lists WHERE id = $1", list.ID).Scan(&section))
	require.Nil(t, section, "the kitchen's list is the whole household's again")
}

// A list of another household cannot be put in this one's section, and
// someone outside the household reads nothing.
func TestSections_StayInTheirHousehold(t *testing.T) {
	clearTables(t)
	groups, _ := newGroupRouter(t)
	sections := newSectionRouter(t)
	lists, _ := newListRouter(t)
	a := createTestUser(t, "sections-a@example.com", "Password123!")
	b := createTestUser(t, "sections-b@example.com", "Password123!")
	aTok, bTok := generateTestToken(a.ID), generateTestToken(b.ID)
	ga := createGroupViaAPI(t, groups, aTok, "A")
	gb := createGroupViaAPI(t, groups, bTok, "B")
	rec := execRequest(t, sections, "POST", "/api/v1/groups/"+ga.String()+"/sections", map[string]any{"name": "Floor 1"}, aTok)
	requireStatus(t, rec, http.StatusCreated)
	var s sectionView
	parseJSONResponse(t, rec, &s)
	rec = execRequest(t, lists, "POST", "/api/v1/lists", map[string]any{"group_id": gb, "name": "B shop", "type": "shopping"}, bTok)
	requireStatus(t, rec, http.StatusCreated)
	var list struct {
		ID uuid.UUID `json:"id"`
	}
	parseJSONResponse(t, rec, &list)

	requireStatus(t, execRequest(t, sections, "PUT", "/api/v1/lists/"+list.ID.String()+"/section", map[string]any{"section_id": s.ID}, bTok), http.StatusBadRequest)
	requireStatus(t, execRequest(t, sections, "GET", "/api/v1/groups/"+ga.String()+"/sections", nil, bTok), http.StatusForbidden)
}
