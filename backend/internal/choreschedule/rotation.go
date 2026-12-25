package choreschedule

import (
	"slices"

	"github.com/google/uuid"
)

// Eligible is who of a household's members a chore rotates through: everyone,
// or only those allowed names when it names any. Once everyone it names has
// moved out it is the household's, not a chore nobody can finish.
func Eligible(members, allowed []uuid.UUID) []uuid.UUID {
	order := make([]uuid.UUID, 0, len(members))
	for _, id := range members {
		if len(allowed) == 0 || slices.Contains(allowed, id) {
			order = append(order, id)
		}
	}
	if len(order) == 0 && len(allowed) > 0 {
		return Eligible(members, nil)
	}
	return order
}

// Reconcile updates a rotation for a new set of eligible members
// without reshuffling it. Members who stay keep their relative order, eligible
// members not yet in it are appended, and members no longer eligible are
// dropped. currentIndex points at the person due next (one past the pending
// assignee); the returned index points at the same person, or, if they left,
// at the first remaining member after them. Pending assignments are never
// touched, so whoever holds this turn keeps it.
func Reconcile(order []uuid.UUID, currentIndex int, eligible []uuid.UUID) ([]uuid.UUID, int) {
	isEligible := make(map[uuid.UUID]bool, len(eligible))
	for _, id := range eligible {
		isEligible[id] = true
	}
	next := make([]uuid.UUID, 0, len(eligible))
	placed := make(map[uuid.UUID]bool, len(eligible))
	for _, id := range order {
		if isEligible[id] && !placed[id] {
			next = append(next, id)
			placed[id] = true
		}
	}
	for _, id := range eligible {
		if !placed[id] {
			next = append(next, id)
			placed[id] = true
		}
	}

	if len(next) == 0 || len(order) == 0 {
		return next, 0
	}
	if currentIndex < 0 || currentIndex >= len(order) {
		currentIndex = 0
	}
	// A rotation of one hands every turn to the same person, so the turn just
	// given out was theirs and whoever joined goes next.
	if len(order) == 1 && isEligible[order[0]] {
		return next, (slices.Index(next, order[0]) + 1) % len(next)
	}
	for step := range order {
		candidate := order[(currentIndex+step)%len(order)]
		if isEligible[candidate] {
			return next, slices.Index(next, candidate)
		}
	}
	return next, 0
}
