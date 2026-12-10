package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func TestTemplate_CreateChoreTemplate(t *testing.T) {
	clearTables(t)
	router, _ := newTemplateRouter(t)
	user := createTestUser(t, "ctpl@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")

	body := map[string]any{
		"group_id":      group.ID.String(),
		"name":          "Clean",
		"rotation_type": "round_robin",
		"frequency":     "weekly",
	}
	rec := execRequest(t, router, "POST", "/api/v1/chore-templates", body, token)
	requireStatus(t, rec, http.StatusCreated)

	var resp map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Equal(t, "Clean", resp["name"])
}

func TestTemplate_ListChoreTemplates(t *testing.T) {
	clearTables(t)
	router, _ := newTemplateRouter(t)
	user := createTestUser(t, "lctpl@example.com", "Password123!")
	token := generateTestToken(user.ID)

	groupRepo := newTestGroupRepo()
	group := &models.Group{
		ID:        uuid.New(),
		Name:      "G",
		CreatedBy: user.ID,
		CreatedAt: time.Now().UTC(),
		UpdatedAt: time.Now().UTC(),
	}
	require.NoError(t, groupRepo.CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")
	templateRepo := newTestTemplateRepo()
	require.NoError(t, templateRepo.CreateChoreTemplate(context.Background(), &models.ChoreTemplate{
		ID:           uuid.New(),
		GroupID:      group.ID,
		Name:         "CT1",
		RotationType: "round_robin",
		Frequency:    "weekly",
		CreatedAt:    time.Now().UTC(),
		UpdatedAt:    time.Now().UTC(),
	}))

	rec := execRequest(t, router, "GET", "/api/v1/chore-templates?group_id="+group.ID.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)

	var resp []map[string]any
	parseJSONResponse(t, rec, &resp)
	assert.Len(t, resp, 1)
}

// The app renames a chore template with a PATCH that carries only the name;
// everything else about the template stays as it was.
func TestTemplate_PatchChoreTemplateChangesOnlyWhatItSends(t *testing.T) {
	clearTables(t)
	router, _ := newTemplateRouter(t)
	user := createTestUser(t, "patchtpl@example.com", "Password123!")
	token := generateTestToken(user.ID)
	group := &models.Group{ID: uuid.New(), Name: "G", CreatedBy: user.ID}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), group))
	addTestMembership(t, group.ID, user.ID, "admin")

	rec := execRequest(t, router, "POST", "/api/v1/chore-templates", map[string]any{
		"group_id":        group.ID.String(),
		"name":            "Bins",
		"rotation_type":   "round_robin",
		"frequency":       "weekly",
		"period_interval": 2,
		"period_config":   []string{"mon"},
		"rollover":        true,
		"assignment_type": "fixed",
		"category":        "kitchen",
	}, token)
	requireStatus(t, rec, http.StatusCreated)
	var created models.ChoreTemplate
	parseJSONResponse(t, rec, &created)

	rec = execRequest(t, router, "PATCH", "/api/v1/chore-templates/"+created.ID.String(), map[string]any{"name": "Bins (front)"}, token)
	requireStatus(t, rec, http.StatusOK)

	stored, err := newTestTemplateRepo().GetChoreTemplateByID(context.Background(), created.ID)
	require.NoError(t, err)
	assert.Equal(t, "Bins (front)", stored.Name)
	assert.Equal(t, "round_robin", stored.RotationType)
	assert.Equal(t, "weekly", stored.Frequency)
	assert.Equal(t, 2, stored.PeriodInterval)
	assert.Equal(t, []string{"mon"}, stored.PeriodConfig)
	assert.True(t, stored.Rollover)
	assert.Equal(t, "fixed", stored.AssignmentType)
	require.NotNil(t, stored.Category)
	assert.Equal(t, "kitchen", *stored.Category)
}
