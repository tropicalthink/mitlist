package main

import (
	"context"
	"encoding/json"
	"math/rand"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The rest of the household's life: chores, lists, dinners and sections,
// while people move in and out, all at once. Whatever the order, nothing is
// left waiting for someone who does not live there, a turn is done once, and
// no request fails in the server.

func (l *life) houseStep(rng *rand.Rand) {
	living := l.living()
	if len(living) == 0 {
		return
	}
	me, other := living[rng.Intn(len(living))], l.people[rng.Intn(len(l.people))]
	if rng.Intn(12) == 0 {
		me = other
	}
	key := uuid.NewString()
	send := func(method, path string, body any) reply {
		if rng.Intn(6) == 0 {
			var wg sync.WaitGroup
			wg.Add(1)
			go func() { defer wg.Done(); l.send(me, method, path, key, body) }()
			defer wg.Wait()
		}
		return l.send(me, method, path, key, body)
	}
	chore := func() string { return l.one(rng, "SELECT id::text FROM chores WHERE group_id = $1", l.g) }
	list := func() string { return l.one(rng, "SELECT id::text FROM lists WHERE group_id = $1", l.g) }
	item := func(list string) string {
		return l.one(rng, "SELECT id::text FROM list_items WHERE list_id = $1", list)
	}
	meal := func() string { return l.one(rng, "SELECT id::text FROM meal_plans WHERE group_id = $1", l.g) }
	section := func() string { return l.one(rng, "SELECT id::text FROM household_sections WHERE group_id = $1", l.g) }
	day := func() string { return time.Now().UTC().AddDate(0, 0, rng.Intn(6)-1).Format("2006-01-02") }
	some := func() []uuid.UUID {
		var out []uuid.UUID
		for _, p := range living {
			if rng.Intn(2) == 0 {
				out = append(out, p.id)
			}
		}
		return out
	}
	switch rng.Intn(27) {
	case 0, 1:
		send("POST", "/chores", map[string]any{"group_id": l.g, "name": "c" + key[:8], "frequency": []string{"daily", "weekly", "monthly", "none", "adaptive", "yearly"}[rng.Intn(6)],
			"rotation_type": "rotate", "period_interval": rng.Intn(3) + 1, "period_config": []string{"monday", "friday"}[:rng.Intn(3)], "track_date_only": rng.Intn(2) == 0,
			"rollover": rng.Intn(2) == 0, "start_date": time.Now().UTC().AddDate(0, 0, rng.Intn(60)-40).Format(time.RFC3339),
			"assignment_type": []string{"round_robin", "random", "who_least_did_first", "no_assignment"}[rng.Intn(4)], "assignment_config": some()})
	case 2, 3:
		send("POST", "/chores/"+chore()+"/complete", map[string]any{})
	case 4:
		id := chore()
		send("POST", "/chores/"+id+"/complete", map[string]any{"assignment_id": l.one(rng, "SELECT id::text FROM chore_assignments WHERE chore_id = $1", id)})
	case 5:
		send("POST", "/chores/"+chore()+"/skip", map[string]any{})
	case 6:
		send("POST", "/chores/"+chore()+"/undo", nil)
	case 7:
		send("PATCH", "/chores/"+chore()+"/pending", map[string]any{"assignee_id": other.id})
	case 8:
		send("PATCH", "/chores/"+chore(), map[string]any{"name": "d" + key[:8], "frequency": "weekly", "assignment_config": some(), "is_active": rng.Intn(4) > 0})
	case 9:
		if rng.Intn(3) == 0 {
			send("DELETE", "/chores/"+chore(), nil)
		} else {
			send("POST", "/chores/"+chore()+"/rotate", nil)
		}
	case 10:
		send("PUT", "/chores/away", map[string]any{"group_id": l.g, "starts_on": day(), "ends_on": time.Now().UTC().AddDate(0, 0, 5+rng.Intn(9)).Format("2006-01-02")})
	case 11:
		send("DELETE", "/chores/away?group_id="+l.g, nil)
	case 12:
		jobs.NewChoreScheduler(l.s.pool, logger.New("test", logger.WithLevel("error"))).Run()
	case 13:
		send("POST", "/lists", map[string]any{"group_id": l.g, "name": "l" + key[:8], "type": "shopping"})
	case 14, 15:
		li := list()
		send("POST", "/lists/"+li+"/items", map[string]any{"name": "i" + key[:8], "quantity": rng.Intn(4) + 1, "price_cents": rng.Intn(900)})
	case 16:
		li := list()
		send("POST", "/lists/"+li+"/items/"+item(li)+"/claim", nil)
	case 17:
		li := list()
		send("PATCH", "/lists/"+li+"/items/"+item(li), map[string]any{"checked": rng.Intn(2) == 0})
	case 18:
		li := list()
		send("DELETE", "/lists/"+li+"/items/"+item(li), nil)
	case 19:
		li := list()
		send("POST", "/lists/"+li+"/items/"+item(li)+"/restore", nil)
	case 20:
		if rng.Intn(3) == 0 {
			send("DELETE", "/lists/"+list(), nil)
		} else {
			send("POST", "/lists/"+list()+"/generate-expense", map[string]any{"description": "x" + key})
		}
	case 21:
		send("POST", "/meal-plans", map[string]any{"group_id": l.g, "date": day(), "slot": "dinner", "kind": "out", "cook_user_id": other.id})
	case 22:
		if rng.Intn(3) == 0 {
			send("DELETE", "/meal-plans/"+meal(), nil)
		} else {
			send("PATCH", "/meal-plans/"+meal(), map[string]any{"cook_user_id": other.id, "date": day()})
		}
	case 23:
		if rng.Intn(2) == 0 {
			send("POST", "/groups/"+l.g+"/sections", map[string]any{"name": "s" + key[:8]})
		} else {
			send("PUT", "/groups/"+l.g+"/sections/"+section()+"/members", map[string]any{"user_ids": some()})
		}
	case 24:
		send("DELETE", "/groups/"+l.g+"/members/"+[]uuid.UUID{me.id, other.id}[rng.Intn(2)].String(), nil)
	case 25:
		var inv struct{ Code string }
		_ = json.Unmarshal(send("POST", "/groups/"+l.g+"/members", map[string]any{"role": "member"}).body, &inv)
		l.send(other, "POST", "/groups/join", uuid.NewString(), map[string]any{"code": inv.Code})
	case 26:
		switch rng.Intn(3) {
		case 0:
			send("POST", "/groups/"+l.g+"/members/"+other.id.String()+"/restore", nil)
		case 1:
			send("POST", "/groups/"+l.g+"/members/"+other.id.String()+"/moved-out", nil)
		case 2:
			l.exec("UPDATE users SET is_guest = true, guest_last_seen_at = now() - interval '3 hours' WHERE id = $1", other.id)
			send("POST", "/groups/"+l.g+"/members/"+other.id.String()+"/claim", nil)
			l.send(living[rng.Intn(len(living))], "POST", "/groups/"+l.g+"/members/"+other.id.String()+"/claim/confirm", uuid.NewString(), nil)
			l.exec("UPDATE users SET is_guest = false WHERE id = $1", other.id)
		}
	}
}

func (l *life) houseProblems() []string {
	const gone = "NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = $1 AND m.left_at IS NULL AND m.user_id = "
	out := append([]string(nil), l.bad...)
	for _, q := range []string{
		"SELECT 'open turn of someone gone: ' || c.name || ' ' || a.user_id FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE c.group_id = $1 AND a.status = 'pending' AND " + gone + "a.user_id)",
		"SELECT 'turn done twice: ' || c.name || ' ' || a.id FROM chore_assignments a JOIN chores c ON c.id = a.chore_id JOIN chore_completions d ON d.assignment_id = a.id WHERE c.group_id = $1 GROUP BY c.name, a.id HAVING COUNT(*) > 1",
		"SELECT 'done without a completion: ' || c.name || ' ' || a.id FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE c.group_id = $1 AND a.status = 'completed' AND NOT EXISTS (SELECT 1 FROM chore_completions d WHERE d.assignment_id = a.id)",
		"SELECT 'a completion of an open turn: ' || c.name || ' ' || a.id FROM chore_assignments a JOIN chores c ON c.id = a.chore_id JOIN chore_completions d ON d.assignment_id = a.id WHERE c.group_id = $1 AND a.status = 'pending'",
		"SELECT 'open item claimed by someone gone: ' || i.name FROM list_items i JOIN lists l ON l.id = i.list_id WHERE l.group_id = $1 AND i.claimed_by IS NOT NULL AND NOT i.checked AND i.deleted_at IS NULL AND " + gone + "i.claimed_by)",
		"SELECT 'dinner to be cooked by someone gone: ' || p.date FROM meal_plans p WHERE p.group_id = $1 AND p.date > now() AND p.cook_user_id IS NOT NULL AND " + gone + "p.cook_user_id)",
		"SELECT 'ticked, by nobody: ' || i.name FROM list_items i JOIN lists l ON l.id = i.list_id WHERE l.group_id = $1 AND i.checked <> (i.checked_at IS NOT NULL)",
		"SELECT 'nobody lives here' FROM groups g WHERE g.id = $1 AND NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = g.id AND m.left_at IS NULL)",
	} {
		rows, err := l.s.pool.Query(context.Background(), q, l.g)
		require.NoError(l.t, err, q)
		for rows.Next() {
			var line string
			require.NoError(l.t, rows.Scan(&line))
			out = append(out, line)
		}
		require.NoError(l.t, rows.Err())
	}
	return out
}

func TestNothingWaitsForSomeoneGone(t *testing.T) {
	s := newAPIServer(t)
	for seed := int64(runs("LIFE_SEED", 1)); seed < int64(runs("LIFE_SEED", 1)+runs("LIFE_RUNS", 4)); seed++ {
		rng := rand.New(rand.NewSource(seed))
		l := newLife(t, s, []int{3, 5, 7}[seed%3])
		together := seed%2 == 0
		for i := 0; i < 60; i++ {
			if !together {
				l.houseStep(rng)
			} else {
				var fns []func()
				for j := 0; j < 6; j++ {
					mine := rand.New(rand.NewSource(rng.Int63()))
					fns = append(fns, func() { l.houseStep(mine); l.houseStep(mine) })
				}
				atOnce(fns...)
			}
			if problems := l.houseProblems(); len(problems) > 0 {
				l.report(problems, seed)
			}
		}
	}
}
