package repositories

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func TestTemplateRepository_CreateChoreTemplate(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)

	ct := &models.ChoreTemplate{
		GroupID:      fixedUUID(),
		Name:         "Weekly Cleaning",
		RotationType: "schedule",
		Frequency:    "weekly",
	}

	rows := pgxmock.NewRows([]string{"created_at", "updated_at"}).
		AddRow(fixedTime(), fixedTime())

	mock.ExpectQuery("INSERT INTO chore_templates").
		WithArgs(
			pgxmock.AnyArg(), ct.GroupID, ct.Name, ct.Description, ct.RotationType, ct.Frequency,
			ct.PeriodInterval, []string{}, ct.TrackDateOnly, ct.Rollover, ct.AssignmentType, ct.Category,
		).
		WillReturnRows(rows)

	err := repo.CreateChoreTemplate(context.Background(), ct)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, ct.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_GetChoreTemplateByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "name", "description", "rotation_type", "frequency", "period_interval", "period_config", "track_date_only", "rollover", "assignment_type", "category", "created_at", "updated_at"}).
		AddRow(id, fixedUUID(), "Weekly", (*string)(nil), "schedule", "weekly", 1, []string{}, false, false, "round-robin", (*string)(nil), fixedTime(), fixedTime())

	mock.ExpectQuery("SELECT .* FROM chore_templates WHERE id = .*").
		WithArgs(id).
		WillReturnRows(rows)

	ct, err := repo.GetChoreTemplateByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, ct.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_GetChoreTemplateByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM chore_templates WHERE id = .*").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	ct, err := repo.GetChoreTemplateByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, ct)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_ListChoreTemplates(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	gid := fixedUUID()

	rows := pgxmock.NewRows([]string{"id", "group_id", "name", "description", "rotation_type", "frequency", "period_interval", "period_config", "track_date_only", "rollover", "assignment_type", "category", "created_at", "updated_at"}).
		AddRow(fixedUUID(), gid, "Weekly", (*string)(nil), "schedule", "weekly", 1, []string{}, false, false, "round-robin", (*string)(nil), fixedTime(), fixedTime())

	mock.ExpectQuery("SELECT .* FROM chore_templates WHERE group_id = .*").
		WithArgs(gid, 50, 0).
		WillReturnRows(rows)

	templates, err := repo.ListChoreTemplates(context.Background(), gid, 50, 0)
	require.NoError(t, err)
	assert.Len(t, templates, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_UpdateChoreTemplate(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	id := fixedUUID()

	rows := pgxmock.NewRows([]string{"updated_at"}).AddRow(fixedTime())

	mock.ExpectQuery("UPDATE chore_templates SET").
		WithArgs("New Name", (*string)(nil), "schedule", "daily", 0, []string(nil), false, false, "", (*string)(nil), id).
		WillReturnRows(rows)

	ct := &models.ChoreTemplate{ID: id, Name: "New Name", RotationType: "schedule", Frequency: "daily"}
	err := repo.UpdateChoreTemplate(context.Background(), ct)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_UpdateChoreTemplate_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("UPDATE chore_templates SET").
		WithArgs("New Name", (*string)(nil), "schedule", "daily", 0, []string(nil), false, false, "", (*string)(nil), id).
		WillReturnError(pgx.ErrNoRows)

	ct := &models.ChoreTemplate{ID: id, Name: "New Name", RotationType: "schedule", Frequency: "daily"}
	err := repo.UpdateChoreTemplate(context.Background(), ct)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_DeleteChoreTemplate(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM chore_templates WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 1))

	err := repo.DeleteChoreTemplate(context.Background(), id)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestTemplateRepository_DeleteChoreTemplate_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewTemplateRepository(mock)
	id := fixedUUID()

	mock.ExpectExec("DELETE FROM chore_templates WHERE id = .*").
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("DELETE", 0))

	err := repo.DeleteChoreTemplate(context.Background(), id)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}
