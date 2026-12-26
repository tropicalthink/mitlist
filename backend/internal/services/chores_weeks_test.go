package services

import (
	"cmp"
	"context"
	"fmt"
	"math/rand/v2"
	"slices"
	"testing"
	"testing/synctest"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
)

// Four made-up households live eight weeks with their chores, over the real
// rules (ChoreService and choreschedule) and a clock that is moved: a couple
// where one does most, three flatmates who do not mean the same by "clean", a
// family with a child of ten and one of fifteen, and a house of ten with
// floors. Things go wrong: someone is ill for a week, nobody does the
// bathroom for three, chores are done early, late, by somebody else or not
// ticked, one person joins and one moves out, and some chores set up on the
// first day were never real.
//
// What a person does here depends on what the thing needs and on who they are,
// never on what the app shows: the numbers say what the rules do to a life,
// not that the app makes anybody tidier. That only real people can show.

// simPerson: how often they look at the app and do what is theirs, at how much
// dirt (1 is "it needs doing") they do it whoever's turn it is, and how often
// they tick what they did.
type simPerson struct {
	name                      string
	opens, does, minds, ticks float64
}

// simChore: need is every how many days the thing wants doing there; 0 for one
// that never was real. day is a day of the week it always happens on.
type simChore struct {
	name   string
	rule   choreschedule.Rule
	effort int
	need   float64
	who    []int
	day    string
	fixed  bool
}

type simHouse struct {
	name         string
	people       []simPerson
	chores       []simChore
	ill          [3]int // who, from day, to day
	nobodysBath  [2]int // from day, to day
	joins, moves int    // on day
}

func simWeekly(day string, every int) choreschedule.Rule {
	return choreschedule.Rule{Frequency: "weekly", Interval: every, PeriodConfig: []string{day}}
}

func simHouses() []simHouse {
	daily := choreschedule.Rule{Frequency: "daily", Interval: 1}
	monthly := choreschedule.Rule{Frequency: "monthly", Interval: 1}
	starter := []simChore{
		{name: "Do the dishes", rule: daily, effort: 2, need: 1.2},
		{name: "Take out the bins", rule: simWeekly("tuesday", 1), effort: 1, need: 7, fixed: true},
		{name: "Clean the kitchen", rule: simWeekly("wednesday", 1), effort: 2, need: 8},
		{name: "Clean the bathroom", rule: simWeekly("thursday", 1), effort: 3, need: 10},
		{name: "Change the bed sheets", rule: simWeekly("friday", 2), effort: 2, need: 18},
		{name: "Laundry", rule: simWeekly("saturday", 1), effort: 2, need: 4},
		{name: "Vacuum", rule: simWeekly("friday", 1), effort: 2, need: 7, day: "sunday"},
		{name: "Mop the floors", rule: simWeekly("monday", 1), effort: 2, need: 11},
	}
	windows := simChore{name: "Clean the windows", rule: monthly, effort: 3}
	plants := simChore{name: "Water the plants", rule: simWeekly("monday", 1), effort: 1, need: 7}
	dust := simChore{name: "Dust", rule: simWeekly("monday", 1), effort: 1}
	house := simHouse{name: "ten", chores: []simChore{
		{name: "Bins", rule: simWeekly("tuesday", 1), effort: 1, need: 7, fixed: true},
		{name: "Recycling", rule: simWeekly("wednesday", 1), effort: 1, need: 14, fixed: true},
		{name: "Stairs", rule: simWeekly("saturday", 1), effort: 2, need: 8},
		{name: "Cellar", rule: simWeekly("saturday", 1), effort: 2},
	}}
	for i, floor := range [][]int{{0, 1, 2}, {3, 4, 5}, {6, 7, 8, 9}} {
		house.chores = append(house.chores,
			simChore{name: fmt.Sprintf("Kitchen %d", i), rule: simWeekly("sunday", 1), effort: 2, need: 7, who: floor},
			simChore{name: fmt.Sprintf("Bathroom %d", i), rule: simWeekly("thursday", 1), effort: 3, need: 8, who: floor},
			simChore{name: fmt.Sprintf("Vacuum %d", i), rule: simWeekly("friday", 1), effort: 2, need: 10, who: floor})
	}
	for i, p := range [][4]float64{{.8, .9, 1.3}, {.5, .7, 2}, {.3, .5, 3}, {.6, .8, 1.6}, {.2, .4, 5}, {.7, .85, 1.4}, {.4, .6, 2.5}, {.5, .7, 2}, {.3, .5, 3}, {.6, .75, 1.8}} {
		house.people = append(house.people, simPerson{string(rune('A' + i)), p[0], p[1], p[2], .88})
	}
	return []simHouse{
		{name: "couple", people: []simPerson{{"Ana", .9, .95, 1.1, .95}, {"Ben", .3, .4, 2.6, .8}},
			chores: append(slices.Clone(starter), windows, plants)},
		{name: "flat", people: []simPerson{{"Kim", .8, .9, 1.2, .95}, {"Leo", .35, .5, 3, .8}, {"Mia", .6, .75, 1.8, .9}, {"Noa", .7, .8, 1.7, .9}},
			chores: append(slices.Clone(starter), windows, dust), ill: [3]int{2, 21, 27}, nobodysBath: [2]int{14, 35}, joins: 24, moves: 42},
		{name: "family", people: []simPerson{{"Eva", .9, .9, 1.2, .95}, {"Tom", .6, .7, 1.8, .85}, {"Pia", .5, .5, 4, .8}, {"Nils", .25, .5, 9, .6}},
			chores: append(slices.Clone(starter), windows, plants)},
		house,
	}
}

// simWeeks is what the weeks came to.
type simWeeks struct {
	done     int
	again    int     // came round again within half its time of being done
	double   int     // the next turn went to whoever had just done this one
	turns    int     // turns handed out in rotations of several
	lighter  int     // of those, to someone who had done no more than most
	stuckSix float64 // open turns a whole round late, at the end of week six
	lateSix  float64 // open turns late at all then
	unreal   int     // chores that never were real, still planned at the end
	offers   int
	right    int
}

func (a *simWeeks) add(b simWeeks) {
	a.done += b.done
	a.again += b.again
	a.double += b.double
	a.turns += b.turns
	a.lighter += b.lighter
	a.stuckSix += b.stuckSix
	a.lateSix += b.lateSix
	a.unreal += b.unreal
	a.offers += b.offers
	a.right += b.right
}

// simOffer asks the app what it would offer user today, and answers it the way
// somebody who knows the household would. Set where the server has offers.
var simOffer func(svc *ChoreService, repo *simRepo, user *models.User, truth map[uuid.UUID]simChore) (offered, right bool, err error)

func liveEightWeeks(t *testing.T, h simHouse, seed uint64) (sum simWeeks) {
	synctest.Test(t, func(t *testing.T) {
		ctx := context.Background()
		r := rand.New(rand.NewPCG(seed, 11))
		berlin, err := time.LoadLocation("Europe/Berlin")
		require.NoError(t, err)
		// A Monday; the clocks go forward in week four, Easter is in week five.
		time.Sleep(time.Until(time.Date(2027, 3, 1, 9, 0, 0, 0, berlin)))

		repo := newSimRepo(berlin)
		svc := NewChoreService(repo, simGroups{repo: repo}, nil)
		var users []*models.User
		for i := range h.people {
			users = append(users, &models.User{ID: uuid.New(), IsActive: true, IsVerified: true})
			if h.joins == 0 || i < len(h.people)-1 {
				repo.move(users[i].ID)
			}
		}
		truth := map[uuid.UUID]simChore{}
		last := map[uuid.UUID]int{}
		for _, c := range h.chores {
			chore := &models.Chore{GroupID: repo.group, Name: c.name, Frequency: c.rule.Frequency, PeriodInterval: c.rule.Interval,
				PeriodConfig: c.rule.PeriodConfig, AssignmentType: "round-robin", IsActive: true, Effort: &c.effort}
			for _, i := range c.who {
				chore.AssignmentConfig = append(chore.AssignmentConfig, users[i].ID)
			}
			require.NoError(t, svc.CreateChore(ctx, users[0], chore))
			truth[chore.ID] = c
		}
		points := func(of uuid.UUID) (sum int) {
			for _, d := range repo.done {
				if d.By == of && time.Since(d.At) < 30*24*time.Hour {
					sum += *repo.chores[d.chore].Effort
				}
			}
			return sum
		}

		for day := range 56 {
			if h.joins > 0 && day == h.joins {
				repo.move(users[len(users)-1].ID)
				require.NoError(t, svc.RebuildMemberOrdersForGroup(ctx, repo.group))
			}
			if h.moves > 0 && day == h.moves {
				gone := users[1].ID
				delete(repo.members, gone)
				require.NoError(t, svc.RebuildMemberOrdersForGroup(ctx, repo.group))
				for _, turn := range repo.open {
					if turn.UserID == gone {
						state := repo.states[turn.ChoreID]
						at := state.CurrentIndex % len(state.MemberOrder)
						turn.UserID, state.CurrentIndex = state.MemberOrder[at], (at+1)%len(state.MemberOrder)
					}
				}
			}
			time.Sleep(9 * time.Hour) // it is evening
			today := time.Now().In(berlin)
			for _, i := range r.Perm(len(users)) {
				who, user := h.people[i], users[i]
				if _, here := repo.members[user.ID]; !here || h.ill[1] > 0 && i == h.ill[0] && day >= h.ill[1] && day <= h.ill[2] {
					continue
				}
				opened := r.Float64() < who.opens
				if opened && simOffer != nil {
					offered, right, err := simOffer(svc, repo, user, truth)
					require.NoError(t, err)
					if offered {
						sum.offers++
					}
					if right {
						sum.right++
					}
				}
				for _, id := range repo.order {
					c, turn := truth[id], repo.open[id]
					if c.need == 0 || turn == nil || !repo.chores[id].IsActive ||
						c.name == "Clean the bathroom" && day >= h.nobodysBath[0] && day < h.nobodysBath[1] {
						continue
					}
					if c.who != nil && !slices.Contains(c.who, i) {
						continue
					}
					dirt := float64(day-last[id]) / c.need
					mine := turn.UserID == user.ID
					overdue := choreschedule.Day(today).Sub(choreschedule.Day(turn.DueDate.In(berlin))).Hours() / 24
					does := false
					switch {
					case c.fixed:
						// Put out the evening before it is fetched.
						eve := today.AddDate(0, 0, 1).Weekday().String()
						if eve[:3] == map[string]string{"tuesday": "Tue", "wednesday": "Wed"}[c.rule.PeriodConfig[0]] && float64(day-last[id]) > c.need-3 {
							does = mine && opened && r.Float64() < who.does+.2 || !mine && r.Float64() < .4/who.minds
						}
					case c.day != "":
						does = today.Weekday() == time.Sunday && dirt > .75 && (mine && r.Float64() < who.does || dirt > who.minds)
					case mine && opened && overdue >= -1 && dirt > .75:
						does = r.Float64() < who.does
					case dirt > who.minds:
						does = r.Float64() < who.does*.7
					}
					if !does {
						continue
					}
					last[id] = day
					repo.did[id] = append(repo.did[id], day)
					if r.Float64() > who.ticks {
						continue
					}
					require.NoError(t, svc.CompleteChoreTurn(ctx, user, id, &turn.ID, nil, nil))
					sum.done++
					next := repo.open[id]
					if next == nil {
						continue
					}
					round := float64(7 * c.rule.Interval)
					if c.rule.Frequency == "weekly" && !c.fixed && next.DueDate.Sub(today).Hours()/24 < round/2 {
						sum.again++
					}
					people := slices.Clone(repo.states[id].MemberOrder)
					if len(people) < 2 {
						continue
					}
					sum.turns++
					if next.UserID == user.ID {
						sum.double++
					}
					slices.SortFunc(people, func(a, b uuid.UUID) int { return points(a) - points(b) })
					if points(next.UserID) <= points(people[(len(people)-1)/2]) {
						sum.lighter++
					}
				}
			}
			if day == 41 {
				for id, turn := range repo.open {
					late := today.Sub(*turn.DueDate).Hours() / 24
					round := 7.0
					if f := truth[id].rule; f.Frequency == "daily" {
						round = 3
					} else if f.Frequency == "monthly" {
						round = 14
					}
					if !repo.chores[id].IsActive {
						continue
					}
					if late > 1 {
						sum.lateSix++
					}
					if late > round {
						sum.stuckSix++
					}
				}
			}
			time.Sleep(15 * time.Hour)
		}
		for id, c := range truth {
			if c.need == 0 && repo.chores[id].IsActive {
				sum.unreal++
			}
		}
	})
	return sum
}

// simRepo keeps one household's chores in memory, as the database would.
type simRepo struct {
	repositories.ChoreRepo
	group   uuid.UUID
	zone    *time.Location
	members map[uuid.UUID]time.Time
	order   []uuid.UUID
	chores  map[uuid.UUID]*models.Chore
	states  map[uuid.UUID]*models.ChoreRotationState
	open    map[uuid.UUID]*models.ChoreAssignment
	last    map[uuid.UUID]*models.ChoreAssignment
	done    []simDone
	answers map[uuid.UUID][]string
	asked   map[uuid.UUID]*time.Time
	// did is every day a chore was really done, ticked or not.
	did map[uuid.UUID][]int
}

// rhythm is every how many days a chore was really done lately.
func (r *simRepo) rhythm(chore uuid.UUID) float64 {
	days := r.did[chore]
	if len(days) > 9 {
		days = days[len(days)-9:]
	}
	if len(days) < 2 {
		return 0
	}
	return float64(days[len(days)-1]-days[0]) / float64(len(days)-1)
}

type simDone struct {
	chore uuid.UUID
	By    uuid.UUID
	At    time.Time
}

func newSimRepo(zone *time.Location) *simRepo {
	return &simRepo{group: uuid.New(), zone: zone, members: map[uuid.UUID]time.Time{}, chores: map[uuid.UUID]*models.Chore{},
		states: map[uuid.UUID]*models.ChoreRotationState{}, open: map[uuid.UUID]*models.ChoreAssignment{}, last: map[uuid.UUID]*models.ChoreAssignment{},
		answers: map[uuid.UUID][]string{}, asked: map[uuid.UUID]*time.Time{}, did: map[uuid.UUID][]int{}}
}

func (r *simRepo) move(id uuid.UUID) { r.members[id] = time.Now() }

func (r *simRepo) GetChoreByID(_ context.Context, id uuid.UUID) (*models.Chore, error) {
	if c, ok := r.chores[id]; ok {
		chore := *c
		return &chore, nil
	}
	return nil, pgx.ErrNoRows
}

func (r *simRepo) ListChoresByGroup(context.Context, uuid.UUID, int, int) (all []models.Chore, _ error) {
	for _, id := range r.order {
		all = append(all, *r.chores[id])
	}
	return all, nil
}

func (r *simRepo) SaveNewChore(_ context.Context, chore *models.Chore, state *models.ChoreRotationState, first *models.ChoreAssignment) error {
	if chore.ID == uuid.Nil {
		chore.ID = uuid.New()
	}
	chore.CreatedAt, chore.UpdatedAt = time.Now(), time.Now()
	saved, turns := *chore, *state
	turns.ID, turns.ChoreID = uuid.New(), chore.ID
	r.order, r.chores[chore.ID], r.states[chore.ID] = append(r.order, chore.ID), &saved, &turns
	r.give(chore.ID, first)
	return nil
}

func (r *simRepo) give(chore uuid.UUID, turn *models.ChoreAssignment) {
	delete(r.open, chore)
	if turn != nil {
		saved := *turn
		saved.ID, saved.ChoreID = uuid.New(), chore
		r.open[chore] = &saved
	}
}

func (r *simRepo) UpdateChore(_ context.Context, chore *models.Chore) error {
	saved := *chore
	saved.UpdatedAt = time.Now()
	r.chores[chore.ID] = &saved
	return nil
}

func (r *simRepo) GetPendingAssignmentByChore(_ context.Context, id uuid.UUID) (*models.ChoreAssignment, error) {
	if turn, ok := r.open[id]; ok {
		t := *turn
		return &t, nil
	}
	return nil, pgx.ErrNoRows
}

func (r *simRepo) GetRotationState(_ context.Context, id uuid.UUID) (*models.ChoreRotationState, error) {
	s := *r.states[id]
	s.MemberOrder = slices.Clone(s.MemberOrder)
	return &s, nil
}

func (r *simRepo) GetRotationStatesByChoreIDs(ctx context.Context, ids []uuid.UUID) (all []models.ChoreRotationState, _ error) {
	for _, id := range ids {
		s, _ := r.GetRotationState(ctx, id)
		all = append(all, *s)
	}
	return all, nil
}

func (r *simRepo) GetRotationStatesByGroup(ctx context.Context, _ uuid.UUID) ([]models.ChoreRotationState, error) {
	return r.GetRotationStatesByChoreIDs(ctx, r.order)
}

func (r *simRepo) BulkUpdateRotationStates(_ context.Context, states []models.ChoreRotationState) error {
	for _, s := range states {
		r.states[s.ChoreID] = &s
	}
	return nil
}

func (r *simRepo) ListAbsences(context.Context, uuid.UUID, time.Time) (map[uuid.UUID][]choreschedule.DateRange, error) {
	return nil, nil
}

func (r *simRepo) RotationOfChore(ctx context.Context, _ uuid.UUID) (*choreschedule.Household, error) {
	return r.RotationOf(ctx, r.group)
}

func (r *simRepo) RotationOf(context.Context, uuid.UUID) (*choreschedule.Household, error) {
	h := &choreschedule.Household{Zone: r.zone.String(), Members: map[uuid.UUID]choreschedule.Presence{}}
	for id, since := range r.members {
		h.Members[id] = choreschedule.Presence{Joined: since}
	}
	for _, d := range r.done {
		h.Done = append(h.Done, choreschedule.Done{Day: choreschedule.Day(d.At.In(r.zone)), By: d.By, Points: *r.chores[d.chore].Effort})
	}
	for id, turn := range r.open {
		if r.chores[id].IsActive && turn.DueDate != nil {
			h.Open = append(h.Open, choreschedule.OpenTurn{Chore: id, By: turn.UserID, Due: turn.DueDate.In(r.zone), Points: *r.chores[id].Effort})
		}
	}
	return h, nil
}

func (r *simRepo) CompleteAssignmentAndAdvance(_ context.Context, id uuid.UUID, status string, at time.Time, _ *string, completion *models.ChoreCompletion, state *models.ChoreRotationState, next *models.ChoreAssignment, _ *models.ChoreTurnChange) (bool, error) {
	for chore, turn := range r.open {
		if turn.ID != id {
			continue
		}
		turn.Status, turn.CompletedAt = status, &at
		if completion != nil {
			turn.CompletedBy = &completion.CompletedBy
			r.done = append(r.done, simDone{chore: chore, By: completion.CompletedBy, At: at})
		}
		r.last[chore] = turn
		if state != nil {
			r.states[chore] = state
		}
		r.give(chore, next)
		return true, nil
	}
	return false, nil
}

func (r *simRepo) UpdateAssignment(_ context.Context, turn *models.ChoreAssignment, _ *models.ChoreTurnChange) error {
	saved := *turn
	r.open[turn.ChoreID] = &saved
	return nil
}

func (r *simRepo) ListCurrentChoresByGroup(context.Context, uuid.UUID, int, int) (all []models.CurrentChore, zone string, _ error) {
	for _, id := range r.order {
		c := models.CurrentChore{Chore: *r.chores[id], LastAssignment: r.last[id]}
		if turn := r.open[id]; turn != nil {
			t := *turn
			c.PendingAssignment = &t
		}
		all = append(all, c)
	}
	return all, r.zone.String(), nil
}

// simGroups answers who lives there.
type simGroups struct {
	repositories.GroupRepo
	repo *simRepo
}

func (g simGroups) GetMembership(_ context.Context, group, user uuid.UUID) (*models.GroupMembership, error) {
	if at, ok := g.repo.members[user]; ok {
		return &models.GroupMembership{GroupID: group, UserID: user, Role: "member", JoinedAt: at}, nil
	}
	return nil, pgx.ErrNoRows
}

func (g simGroups) ListMembershipsByGroup(_ context.Context, group uuid.UUID) (all []models.GroupMembership, _ error) {
	for id, at := range g.repo.members {
		all = append(all, models.GroupMembership{GroupID: group, UserID: id, Role: "member", JoinedAt: at})
	}
	slices.SortFunc(all, func(a, b models.GroupMembership) int {
		return cmp.Or(a.JoinedAt.Compare(b.JoinedAt), cmp.Compare(a.UserID.String(), b.UserID.String()))
	})
	return all, nil
}

const simSeeds = 20

// TestEightWeeksOfChores holds what the rules do to a household. The numbers
// only ever get better: raise a floor when the rules improve, never lower one.
func TestEightWeeksOfChores(t *testing.T) {
	// Ids decide ties: the same ones each time, the same weeks each time.
	uuid.SetRand(rand.NewChaCha8([32]byte{7}))
	defer uuid.SetRand(nil)
	var all simWeeks
	for _, h := range simHouses() {
		var sum simWeeks
		for seed := range uint64(simSeeds) {
			sum.add(liveEightWeeks(t, h, seed+1))
		}
		t.Logf("%-7s %s", h.name, sum)
		all.add(sum)
	}
	t.Logf("%-7s %s", "all", all)
	holdEightWeeks(t, all)
}

func (a simWeeks) String() string {
	return fmt.Sprintf("done %d | came back too soon %d | next turn to who just did it %d of %d | to who had done less %d%% | week six: %.1f late, %.1f of them a round or more | never real, still planned %.1f | offers %d, right %d",
		a.done, a.again, a.double, a.turns, 100*a.lighter/max(a.turns, 1), a.lateSix/simSeeds, a.stuckSix/simSeeds, float64(a.unreal)/simSeeds, a.offers, a.right)
}
