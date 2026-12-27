package services

import (
	"context"
	"math"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
)

func (r *simRepo) HandTurnOn(ctx context.Context, turn *models.ChoreAssignment, state *models.ChoreRotationState, change *models.ChoreTurnChange) error {
	r.states[turn.ChoreID] = state
	return r.UpdateAssignment(ctx, turn, change)
}

func (r *simRepo) ChorePasts(_ context.Context, _ uuid.UUID, since time.Time) (map[uuid.UUID]models.ChorePast, error) {
	pasts := map[uuid.UUID]models.ChorePast{}
	for id := range r.chores {
		pasts[id] = models.ChorePast{Declined: r.answers[id], AnsweredAt: r.asked[id]}
	}
	for _, d := range r.done {
		if !d.At.Before(since) {
			past := pasts[d.chore]
			past.Marks = append(past.Marks, choreschedule.Mark{By: d.By, At: d.At})
			pasts[d.chore] = past
		}
	}
	return pasts, nil
}

func (r *simRepo) ListSubtasksByGroup(context.Context, uuid.UUID) ([]models.ChoreSubtask, error) {
	return nil, nil
}

func (r *simRepo) ListThanks(context.Context, uuid.UUID, time.Time) (map[uuid.UUID][]uuid.UUID, error) {
	return nil, nil
}

func (r *simRepo) AnswerChoreOffer(_ context.Context, chore uuid.UUID, declined string) error {
	now := time.Now()
	r.asked[chore] = &now
	if declined != "" {
		r.answers[chore] = append(r.answers[chore], declined)
	}
	return nil
}

func init() {
	simOffer = func(svc *ChoreService, repo *simRepo, user *models.User, truth map[uuid.UUID]simChore) (bool, bool, error) {
		current, err := svc.ListChorePlan(context.Background(), user, repo.group, 50, 0, 2)
		if err != nil {
			return false, false, err
		}
		for _, c := range current {
			if c.Offer == nil {
				continue
			}
			real, right := truth[c.Chore.ID], false
			switch c.Offer.Kind {
			case choreschedule.OfferPutAway:
				right = real.need == 0
			case choreschedule.OfferRhythm:
				lived := repo.rhythm(c.Chore.ID)
				right = lived > 0 && math.Abs(float64(c.Offer.EveryDays)-lived) <= math.Max(lived*.2, 1)
			case choreschedule.OfferWeekday:
				right = real.day == c.Offer.Weekday
			case choreschedule.OfferMine:
				right = true
			}
			return true, right, svc.AnswerOffer(context.Background(), user, c.Chore.ID, *c.Offer, right)
		}
		return false, false, nil
	}
}

func holdEightWeeks(t *testing.T, all simWeeks) {
	t.Helper()
	assert.Zero(t, all.again, "chores that came round again when they had only just been done")
	assert.Zero(t, all.double, "turns given to whoever had just done the chore")
	assert.GreaterOrEqual(t, 100*all.lighter/all.turns, 77, "%% of turns that went to someone who had done less")
	assert.LessOrEqual(t, all.lateSix/simSeeds, 14.8, "chores late in week six, in the four households together")
	assert.LessOrEqual(t, all.stuckSix/simSeeds, 4.8, "chores a round late or more in week six")
	// About one question in five weeks for a household, and nearly always the
	// right one.
	assert.LessOrEqual(t, all.offers, 130, "offers in 640 weeks of households")
	assert.GreaterOrEqual(t, all.right, 124, "offers that were right")
	assert.GreaterOrEqual(t, 100*all.right/max(all.offers, 1), 95, "%% of offers that were right")
}
