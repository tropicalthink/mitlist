package main

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"
)

// A phone whose clock runs a year ahead ticks milk off. For the household it
// was bought now, not next year: a purchase to come would count as "just
// bought", and nobody would be told milk runs low, until that day.
func TestAPhoneAYearAheadBuysToday(t *testing.T) {
	s := newAPIServer(t)
	l := newLife(t, s, 3)
	milk := uuid.New()
	ahead, behind := uuid.New(), uuid.New()
	last := time.Now().UTC().AddDate(0, 0, -3).Truncate(time.Second)
	require.Less(t, l.send(l.people[0], "POST", "/groups/"+l.g+"/grocery/purchases", "", map[string]any{"events": []map[string]any{
		{"id": ahead, "canonical_item": map[string]any{"id": milk, "name_en": "Milk"}, "quantity": 1, "purchased_at": time.Now().AddDate(1, 0, 0).UTC().Format(time.RFC3339)},
		{"id": behind, "canonical_item": map[string]any{"id": milk, "name_en": "Milk"}, "quantity": 1, "purchased_at": last.Format(time.RFC3339)},
	}}).status, 300)
	at := func(id uuid.UUID) (at time.Time) {
		require.NoError(t, s.pool.QueryRow(t.Context(), "SELECT purchased_at FROM purchase_history WHERE id = $1", id).Scan(&at))
		return at
	}
	require.WithinDuration(t, time.Now(), at(ahead), time.Minute)
	require.WithinDuration(t, last, at(behind), time.Second, "a purchase made offline keeps its day")
}
