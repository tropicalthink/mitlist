package main

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

// A household that changes its time zone keeps its days: what was due on the
// 1st is still due on the 1st, not on the evening of the 31st.
func TestAHouseholdThatMovesKeepsItsDays(t *testing.T) {
	s := newAPIServer(t)
	ctx := context.Background()
	for _, move := range [][2]string{{"Europe/Amsterdam", "America/New_York"}, {"Europe/Amsterdam", "Asia/Tokyo"}, {"America/Santiago", "Pacific/Auckland"}} {
		l := newLife(t, s, 3)
		me := l.people[0]
		require.Less(t, l.send(me, "PATCH", "/groups/"+l.g, "", map[string]any{"time_zone": move[0]}).status, 300)
		from, err := time.LoadLocation(move[0])
		require.NoError(t, err)
		to, err := time.LoadLocation(move[1])
		require.NoError(t, err)

		y, m, _ := time.Now().In(from).Date()
		first := time.Date(y, m+2, 1, 0, 0, 0, 0, from)
		late := time.Date(y, m+2, 3, 23, 0, 0, 0, from)
		var bills, chores []string
		for _, due := range []time.Time{first, late} {
			bills = append(bills, idOf(t, l.send(me, "POST", "/recurring-expenses", "", map[string]any{
				"group_id": l.g, "payer_id": me.id, "amount": 90000, "description": "Rent", "category": "rent", "currency": "EUR",
				"frequency": "monthly", "next_due": due.UTC().Format(time.RFC3339), "split_mode": "equal",
				"split_inputs": []map[string]any{{"user_id": me.id}}, "is_active": true,
			}), "recurring_expense"))
			chores = append(chores, idOf(t, l.send(me, "POST", "/chores", "", map[string]any{
				"group_id": l.g, "name": "Bins", "frequency": "weekly", "track_date_only": true, "start_date": due.UTC().Format(time.RFC3339),
			}), "chore"))
		}
		days := func(loc *time.Location) (all []string) {
			for _, id := range bills {
				var due time.Time
				require.NoError(t, s.pool.QueryRow(ctx, "SELECT next_due FROM recurring_expenses WHERE id = $1", id).Scan(&due))
				all = append(all, "bill "+due.In(loc).Format("2006-01-02 15:04"))
			}
			for _, id := range chores {
				var due time.Time
				require.NoError(t, s.pool.QueryRow(ctx, "SELECT due_date FROM chore_assignments WHERE chore_id = $1 AND status = 'pending'", id).Scan(&due))
				all = append(all, "chore "+due.In(loc).Format("2006-01-02 15:04"))
			}
			return all
		}
		before := days(from)
		require.Less(t, l.send(me, "PATCH", "/groups/"+l.g, "", map[string]any{"time_zone": move[1]}).status, 300)
		require.Equal(t, before, days(to), "%s to %s", move[0], move[1])
	}
}
