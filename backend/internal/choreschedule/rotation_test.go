package choreschedule_test

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
)

func TestReconcileMemberOrder(t *testing.T) {
	a, b, c, d := uuid.New(), uuid.New(), uuid.New(), uuid.New()

	tests := []struct {
		name         string
		order        []uuid.UUID
		currentIndex int
		eligible     []uuid.UUID
		wantOrder    []uuid.UUID
		wantIndex    int
	}{
		{
			name:  "newcomer joins the end and whoever was next stays next",
			order: []uuid.UUID{a, b}, currentIndex: 0, eligible: []uuid.UUID{a, b, c},
			wantOrder: []uuid.UUID{a, b, c}, wantIndex: 0,
		},
		{
			name:  "newcomer slots in after the person due next",
			order: []uuid.UUID{a, b}, currentIndex: 1, eligible: []uuid.UUID{c, b, a},
			wantOrder: []uuid.UUID{a, b, c}, wantIndex: 1,
		},
		{
			name:  "rotation of one hands the next turn to the newcomer",
			order: []uuid.UUID{a}, currentIndex: 0, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 1,
		},
		{
			name:  "hand-ordered rotation keeps its order",
			order: []uuid.UUID{c, a, b}, currentIndex: 2, eligible: []uuid.UUID{a, b, c, d},
			wantOrder: []uuid.UUID{c, a, b, d}, wantIndex: 2,
		},
		{
			name:  "member who left drops out and the next person keeps their turn",
			order: []uuid.UUID{a, b, c}, currentIndex: 2, eligible: []uuid.UUID{b, c},
			wantOrder: []uuid.UUID{b, c}, wantIndex: 1,
		},
		{
			name:  "when the person due next left, the turn passes to whoever followed them",
			order: []uuid.UUID{a, b, c}, currentIndex: 1, eligible: []uuid.UUID{a, c},
			wantOrder: []uuid.UUID{a, c}, wantIndex: 1,
		},
		{
			name:  "turn wraps to the start when the last member left",
			order: []uuid.UUID{a, b, c}, currentIndex: 2, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
		{
			name:  "everyone left",
			order: []uuid.UUID{a, b}, currentIndex: 1, eligible: nil,
			wantOrder: []uuid.UUID{}, wantIndex: 0,
		},
		{
			name:  "empty rotation fills from the eligible members",
			order: []uuid.UUID{}, currentIndex: 0, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
		{
			name:  "out-of-range index is repaired",
			order: []uuid.UUID{a, b}, currentIndex: 7, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
		{
			name:  "duplicate entries collapse",
			order: []uuid.UUID{a, b, a}, currentIndex: 2, eligible: []uuid.UUID{a, b},
			wantOrder: []uuid.UUID{a, b}, wantIndex: 0,
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			order, index := choreschedule.Reconcile(tt.order, tt.currentIndex, tt.eligible)
			assert.Equal(t, tt.wantOrder, order)
			assert.Equal(t, tt.wantIndex, index)
		})
	}
}

func TestEligible(t *testing.T) {
	a, b, c := uuid.New(), uuid.New(), uuid.New()
	home := []uuid.UUID{a, b, c}
	assert.Equal(t, home, choreschedule.Eligible(home, nil))
	assert.Equal(t, []uuid.UUID{a, c}, choreschedule.Eligible(home, []uuid.UUID{c, a}))
	// Everyone it named has moved out: it is the household's.
	assert.Equal(t, home, choreschedule.Eligible(home, []uuid.UUID{uuid.New()}))
}

func TestAwayOnReplacesWhatIsNotOver(t *testing.T) {
	day := func(d int) time.Time { return time.Date(2026, 3, d, 0, 0, 0, 0, time.UTC) }
	me, other := uuid.New(), uuid.New()
	h := choreschedule.Household{Away: []choreschedule.Holiday{
		{Of: me, Days: choreschedule.DateRange{Start: day(1), End: day(4)}},     // over
		{Of: me, Days: choreschedule.DateRange{Start: day(8), End: day(12)}},    // under way: cut short
		{Of: me, Days: choreschedule.DateRange{Start: day(20), End: day(22)}},   // to come: replaced
		{Of: other, Days: choreschedule.DateRange{Start: day(9), End: day(30)}}, // somebody else's
	}}
	h.AwayOn(me, choreschedule.DateRange{Start: day(10), End: day(15)})
	assert.Equal(t, []choreschedule.Holiday{
		{Of: me, Days: choreschedule.DateRange{Start: day(1), End: day(4)}},
		{Of: me, Days: choreschedule.DateRange{Start: day(8), End: day(9)}},
		{Of: other, Days: choreschedule.DateRange{Start: day(9), End: day(30)}},
		{Of: me, Days: choreschedule.DateRange{Start: day(10), End: day(15)}},
	}, h.Away)
}
