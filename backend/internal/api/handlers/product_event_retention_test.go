package handlers

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// Events older than the cutoff go, in as many batches as it takes; newer ones
// and one exactly at the cutoff stay.
func TestProductEventsOlderThanTheCutoffAreDeleted(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	_, err := testDB.Exec(ctx, `DELETE FROM product_events`)
	require.NoError(t, err)

	cutoff := time.Date(2025, 11, 10, 4, 10, 0, 0, time.UTC)
	install := uuid.New()
	var events []models.ProductEvent
	for i := 1; i <= 5; i++ {
		events = append(events, models.ProductEvent{OccurredAt: cutoff.Add(-time.Duration(i) * time.Hour), Name: "old", InstallID: &install})
	}
	events = append(events,
		models.ProductEvent{OccurredAt: cutoff, Name: "kept", InstallID: &install},
		models.ProductEvent{OccurredAt: cutoff.Add(time.Hour), Name: "kept", InstallID: &install},
	)
	repo := repositories.NewProductEventRepository(testDB)
	require.NoError(t, repo.InsertEvents(ctx, events))

	deleted, err := repo.DeleteOlderThan(ctx, cutoff, 2)
	require.NoError(t, err)
	require.EqualValues(t, 5, deleted)

	var kept, total int
	require.NoError(t, testDB.QueryRow(ctx,
		`SELECT COUNT(*) FILTER (WHERE name = 'kept'), COUNT(*) FROM product_events`).Scan(&kept, &total))
	require.Equal(t, 2, kept)
	require.Equal(t, 2, total)
}
