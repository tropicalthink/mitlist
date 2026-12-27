package storm

import (
	"encoding/json"
	"fmt"
	"math/rand"
	"slices"
	"time"

	"github.com/google/uuid"
)

// A household with a cleaning plan (plans/076): it is made, changed, stopped
// and taken up again, weeks are swapped, and every other step of the storm
// meets its areas as the chores they are.

func init() {
	laws = append(laws,
		"SELECT 'an area has two turns in one week: ' || c.name || ' ' || a.week_on FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE a.week_on IS NOT NULL GROUP BY c.name, a.chore_id, a.week_on HAVING COUNT(*) > 1",
		"SELECT 'an area is open in a week that is not the plan''s: ' || c.name || ' ' || a.week_on FROM chore_assignments a JOIN chores c ON c.id = a.chore_id JOIN cleaning_plans p ON p.id = c.plan_id WHERE p.stopped_at IS NULL AND c.is_active AND a.status = 'pending' AND a.week_on IS DISTINCT FROM p.week_on",
		"SELECT 'an area is shared with whoever has it: ' || a.id FROM chore_assignments a WHERE a.user_id = ANY(a.shared_with)",
		"SELECT 'a chore rests and is on: ' || name FROM chores WHERE is_active AND rests_in IS NOT NULL",
		"SELECT 'a chore rests in a plan that is over: ' || c.name FROM chores c JOIN cleaning_plans p ON p.id = c.rests_in WHERE p.stopped_at IS NOT NULL",
		"SELECT 'an area of another household ' || c.name FROM chores c JOIN cleaning_plans p ON p.id IN (c.plan_id, c.rests_in) WHERE p.group_id <> c.group_id",
		"SELECT 'the plan''s week has no length ' || id FROM cleaning_plans WHERE swaps_on <= week_on",
		`SELECT 'the plan under a merged name ' || m.user_id FROM group_memberships m JOIN cleaning_plans p ON p.group_id = m.group_id WHERE m.merged_into IS NOT NULL AND (m.user_id = ANY(p.people)
			OR EXISTS (SELECT 1 FROM cleaning_swaps s WHERE s.plan_id = p.id AND m.user_id IN (s.a, s.b))
			OR EXISTS (SELECT 1 FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE c.plan_id = p.id AND m.user_id = ANY(a.shared_with)))`,
	)
}

type planSeen struct {
	Plan *struct {
		ID      string
		WeekOn  string `json:"week_on"`
		SwapsOn string `json:"swaps_on"`
		People  []string
		Areas   []struct{ ID string }
		Swaps   []struct {
			ID     string
			WeekOn string `json:"week_on"`
			A, B   string
		}
	} `json:"cleaning_plan"`
	Chores []struct {
		Chore struct {
			ID     string
			Plan   *string `json:"cleaning_plan_id"`
			Active bool    `json:"is_active"`
		}
		Pending *struct {
			UserID string  `json:"user_id"`
			WeekOn *string `json:"week_on"`
			Shared []string `json:"shared_with"`
		} `json:"pending_assignment"`
	}
}

// plan reads the plan as an app does, and holds what may never be seen: a
// week that is over shown as this one, or an area with somebody who left.
func (h *home) plan(r *rand.Rand, p *person) planSeen {
	before := h.day(0)
	a := h.l.get(p.node, p, "/chores/current?limit=200&include=handoffs,plan,cleaning&group_id="+h.id, nil)
	var seen planSeen
	if !a.ok() {
		return seen
	}
	if err := json.Unmarshal(a.body, &seen); err != nil {
		h.l.wrong("the tab's read cannot be read: %v", err)
	}
	if seen.Plan == nil || h.l.loose {
		return seen
	}
	if seen.Plan.WeekOn > h.day(0) || seen.Plan.SwapsOn <= before {
		h.l.wrong("the week from %s to %s is shown on %s", seen.Plan.WeekOn, seen.Plan.SwapsOn, before)
	}
	for _, c := range seen.Chores {
		if c.Pending == nil || c.Chore.Plan == nil || !c.Chore.Active {
			continue
		}
		if c.Pending.WeekOn == nil || *c.Pending.WeekOn != seen.Plan.WeekOn {
			h.l.wrong("area %s is open for another week than the plan's %s", c.Chore.ID, seen.Plan.WeekOn)
		}
		for _, id := range append(c.Pending.Shared, c.Pending.UserID) {
			if !slices.ContainsFunc(h.members, func(m *person) bool { return m.id == id }) {
				h.l.wrong("area %s is with %s, who does not live here", c.Chore.ID, id)
			}
		}
	}
	return seen
}

func (h *home) areas(r *rand.Rand, n int) []m {
	out := make([]m, n)
	for i := range out {
		parts := []m{}
		for j := range r.Intn(4) {
			parts = append(parts, m{"id": uuid.NewString(), "title": h.l.name("cho"), "position": j})
		}
		out[i] = m{"id": uuid.NewString(), "name": h.l.name("cho"), "category": "cleaning", "position": i, "parts": parts}
	}
	return out
}

// settled reads which areas there are after a plan was changed: one that was
// taken out, or whose plan was stopped, is gone until it is taken up again.
func (h *home) settled() {
	if !h.l.loose {
		h.l.adoptQuietly()
	}
}

func (h *home) adoptAreas(areas []m) {
	for _, a := range areas {
		id := a["id"].(string)
		if h.find(id) == nil {
			h.things = append(h.things, &thing{kind: "chore", id: id, says: m{"name": a["name"]}, made: h.l.step})
		}
		for _, p := range a["parts"].([]m) {
			h.things = append(h.things, &thing{kind: "subtask", id: p["id"].(string), in: id, made: h.l.step})
		}
	}
}

var _ = register("chores", 6, "the cleaning plan", func(h *home, r *rand.Rand) {
	p := h.me(r)
	seen := h.plan(r, p)
	if seen.Plan == nil {
		weeks := []int{1, 1, 2, 4}[r.Intn(4)]
		areas := h.areas(r, 1+r.Intn(8))
		id := uuid.NewString()
		from := r.Intn(7 * weeks)
		body := m{"group_id": h.id, "every_weeks": weeks, "share": chance(r, 40), "everyone": chance(r, 70), "people": ids(h.some(r)),
			"week_on": h.day(-from), "swaps_on": h.day(7*weeks - from), "areas": areas}
		if c := h.one(r, "chore"); c != nil && chance(r, 40) {
			body["takes"] = []string{c.id}
		}
		if h.do(r, p, "PUT", "/cleaning-plans/"+id, body, either).ok() {
			h.adoptAreas(areas)
			if !h.l.loose {
				if again := h.plan(r, h.me(r)); again.Plan == nil || again.Plan.ID != id || len(again.Plan.Areas) != len(areas) {
					h.l.wrong("a plan of %d areas was started and is not there: %+v", len(areas), again.Plan)
				}
			}
		}
		return
	}
	path := "/cleaning-plans/" + seen.Plan.ID
	switch r.Intn(10) {
	case 0:
		if h.do(r, p, "DELETE", path, nil, works).ok() && !h.l.loose {
			h.settled()
			if again := h.plan(r, h.me(r)); again.Plan != nil {
				h.l.wrong("the plan was stopped and is still there")
			}
			if chance(r, 60) { // the toast's Undo
				h.do(r, p, "PUT", path, m{"group_id": h.id}, works)
				h.settled()
			}
		}
	case 1, 2, 3:
		body := m{"group_id": h.id}
		if chance(r, 50) {
			body["share"] = chance(r, 50)
		}
		if chance(r, 30) {
			weeks := []int{1, 2, 4}[r.Intn(3)]
			body["every_weeks"] = weeks
			body["swaps_on"] = h.day(1 + r.Intn(7*weeks))
		}
		if chance(r, 40) {
			body["everyone"], body["people"] = false, ids(h.some(r))
		} else if chance(r, 40) {
			body["everyone"] = true
		}
		var more []m
		if chance(r, 40) {
			more = h.areas(r, 1+r.Intn(2))
			for i := range more {
				more[i]["position"] = 20 + i
			}
			body["areas"] = more
		}
		if a, ok := pick(r, seen.Plan.Areas); ok && chance(r, 30) && len(seen.Plan.Areas) > 1 {
			body["removed_areas"] = []string{a.ID}
			if t := h.find(a.ID); t != nil {
				t.cut = true
			}
		}
		if h.do(r, p, "PUT", path, body, works).ok() {
			h.adoptAreas(more)
			h.settled()
		}
	default:
		a, b := h.me(r), h.me(r)
		if a == b {
			return
		}
		weekOn, _ := time.Parse("2006-01-02", seen.Plan.WeekOn)
		if chance(r, 60) {
			weekOn, _ = time.Parse("2006-01-02", seen.Plan.SwapsOn)
		}
		id := uuid.NewString()
		done := h.do(r, p, "PUT", path+"/swaps/"+id, m{"week_on": weekOn.Format("2006-01-02"), "a": a.id, "b": b.id}, either)
		if done.ok() && chance(r, 40) {
			h.do(r, h.me(r), "DELETE", path+"/swaps/"+id, nil, works)
		}
	}
	h.plan(r, h.me(r))
})

var _ = register("chores", 5, "a week of the plan", func(h *home, r *rand.Rand) {
	// Somebody ticks, finishes or takes back their area; sometimes for a week
	// that is over by the time it arrives, as a phone without a connection does.
	p := h.me(r)
	seen := h.plan(r, p)
	if seen.Plan == nil {
		return
	}
	area, ok := pick(r, seen.Plan.Areas)
	if !ok {
		return
	}
	path := "/chores/" + area.ID
	week, _ := time.Parse("2006-01-02", seen.Plan.WeekOn)
	if chance(r, 25) {
		week = week.AddDate(0, 0, -7)
	}
	turn := uuid.NewSHA1(uuid.MustParse(area.ID), []byte(week.Format("2006-01-02")))
	switch r.Intn(6) {
	case 0, 1, 2:
		h.do(r, p, "POST", path+"/complete", m{"assignment_id": turn}, either)
	case 3:
		h.do(r, p, "POST", path+"/undo", nil, either)
	case 4:
		if part := h.in(r, "subtask", area.ID); len(part) > 0 {
			h.do(r, p, "PATCH", fmt.Sprintf("/chores/subtasks/%s?assignment_id=%s&ticked_at=%s", part[r.Intn(len(part))].id, turn, h.l.w.now().Add(-time.Hour).UTC().Format(time.RFC3339)), m{"completed": chance(r, 80)}, either)
		}
	case 5:
		h.do(r, p, "PATCH", path+"/pending", m{"assignee_id": h.me(r).id}, either)
	}
	h.plan(r, h.me(r))
})
