package choreschedule

import (
	"math/rand/v2"

	"github.com/google/uuid"
)

// Assignment types: how a chore's next turn is given out.
const (
	AssignNone         = "no-assignment"
	AssignRandom       = "random"
	AssignLeastDone    = "who-least-did-first"
	AssignRoundRobin   = "round-robin"
	AssignAlphabetical = "in-alphabetical-order"
)

// RandIntN picks a random index below n; tests replace it.
var RandIntN = rand.IntN

// PickAssignee chooses who takes a chore's next turn. order is the rotation
// and current the index of the member up next in it; done counts the turns
// each member has completed. It returns the assignee and the rotation index
// to store after them. order must not be empty.
//
//   - random: anyone in the rotation; the index stays.
//   - who-least-did-first: whoever has completed the fewest turns, the
//     earliest in the rotation on a tie; the index moves past them.
//   - anything else (round-robin, alphabetical): the member up next.
func PickAssignee(assignmentType string, order []uuid.UUID, current int, done map[uuid.UUID]int) (uuid.UUID, int) {
	if current < 0 || current >= len(order) {
		current = 0
	}
	switch assignmentType {
	case AssignRandom:
		return order[RandIntN(len(order))], current
	case AssignLeastDone:
		chosen := 0
		for i := 1; i < len(order); i++ {
			if done[order[i]] < done[order[chosen]] {
				chosen = i
			}
		}
		return order[chosen], (chosen + 1) % len(order)
	default:
		return order[current], (current + 1) % len(order)
	}
}
