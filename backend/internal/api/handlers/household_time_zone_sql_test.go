package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/householdtime"
)

// Queries read a household's zone with householdtime.SQL, jobs with the
// function household_time_zone: a chore must not be due on one day in the app
// and on another in its reminder.
func TestHouseholdZoneIsTheSameWrittenOutAsInTheFunction(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	people := make([]uuid.UUID, 4)
	for i, zone := range []any{"Europe/Berlin", "Asia/Tokyo", "Asia/Tokyo", nil} {
		people[i] = createTestUser(t, uuid.NewString()[:8]+"@example.com", "Password123!").ID
		_, err := testDB.Exec(ctx, "UPDATE users SET time_zone = $2 WHERE id = $1", people[i], zone)
		require.NoError(t, err)
	}
	for name, c := range map[string]struct {
		own     any
		members []uuid.UUID
		left    []uuid.UUID
		want    string
	}{
		"its own":                    {"America/New_York", people, nil, "America/New_York"},
		"the most common":            {nil, people, nil, "Asia/Tokyo"},
		"the first who moved in":     {nil, people[:2], nil, "Europe/Berlin"},
		"not of someone who left":    {nil, people[:1], people[1:3], "Europe/Berlin"},
		"nobody has said":            {nil, people[3:], nil, "UTC"},
		"nobody lives there anymore": {nil, nil, people, "UTC"},
	} {
		t.Run(name, func(t *testing.T) {
			id := uuid.New()
			_, err := testDB.Exec(ctx, "INSERT INTO groups (id, name, created_by, time_zone) VALUES ($1, 'Zones', $2, $3)", id, people[0], c.own)
			require.NoError(t, err)
			for i, who := range append(append([]uuid.UUID{}, c.members...), c.left...) {
				_, err := testDB.Exec(ctx, `INSERT INTO group_memberships (group_id, user_id, role, joined_at, left_at)
					VALUES ($1, $2, 'member', now() + make_interval(mins => $3), CASE WHEN $4 THEN now() END)`, id, who, i, i >= len(c.members))
				require.NoError(t, err)
			}
			var function, written string
			require.NoError(t, testDB.QueryRow(ctx, "SELECT household_time_zone($1), "+householdtime.SQL("$1::uuid"), id).Scan(&function, &written))
			assert.Equal(t, c.want, function)
			assert.Equal(t, function, written)
		})
	}
}
