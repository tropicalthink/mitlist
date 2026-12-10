package choreschedule

import (
	"testing"

	"github.com/google/uuid"
)

func TestPickAssignee(t *testing.T) {
	a, b, c := uuid.New(), uuid.New(), uuid.New()
	order := []uuid.UUID{a, b, c}

	t.Run("round robin takes the member up next", func(t *testing.T) {
		got, next := PickAssignee(AssignRoundRobin, order, 2, nil)
		if got != c || next != 0 {
			t.Fatalf("got %v next %d", got, next)
		}
	})

	t.Run("least done takes whoever completed fewest turns", func(t *testing.T) {
		got, next := PickAssignee(AssignLeastDone, order, 0, map[uuid.UUID]int{a: 3, b: 1, c: 2})
		if got != b || next != 2 {
			t.Fatalf("got %v next %d, want b and 2", got, next)
		}
	})

	t.Run("least done breaks a tie by rotation order", func(t *testing.T) {
		got, _ := PickAssignee(AssignLeastDone, order, 2, map[uuid.UUID]int{a: 1, b: 0, c: 0})
		if got != b {
			t.Fatalf("got %v, want b", got)
		}
	})

	t.Run("random can pick anyone and keeps the index", func(t *testing.T) {
		defer func(orig func(int) int) { RandIntN = orig }(RandIntN)
		RandIntN = func(n int) int { return n - 1 }
		got, next := PickAssignee(AssignRandom, order, 0, nil)
		if got != c || next != 0 {
			t.Fatalf("got %v next %d, want c and 0", got, next)
		}
	})
}
