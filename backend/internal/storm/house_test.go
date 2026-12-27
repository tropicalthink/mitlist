package storm

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// thing is something a household has: a list, a line on it, an expense.
type thing struct {
	kind, id string
	in       string         // the list a line is on
	says     map[string]any // what reads must answer about it
	gone     bool
	filed    bool // archived
	cut      bool // someone deleted it while others did something else
	made     int  // the step
}

// call is a change of a household that went through.
type call struct {
	h            *home
	method, path string
	body         any
}

// table and owner of each kind, for reading the truth after a crowd.
var kinds = map[string]string{
	"list":       "SELECT id::text, '' FROM lists WHERE group_id = $1",
	"item":       "SELECT i.id::text, i.list_id::text FROM list_items i JOIN lists l ON l.id = i.list_id WHERE l.group_id = $1 AND i.deleted_at IS NULL",
	"expense":    "SELECT id::text, '' FROM expenses WHERE group_id = $1",
	"payment":    "SELECT id::text, '' FROM settlements WHERE group_id = $1",
	"bill":       "SELECT id::text, '' FROM recurring_expenses WHERE group_id = $1",
	"chore":      "SELECT id::text, '' FROM chores WHERE group_id = $1 AND (plan_id IS NULL OR is_active)",
	"subtask":    "SELECT s.id::text, s.chore_id::text FROM chore_subtasks s JOIN chores c ON c.id = s.chore_id WHERE c.group_id = $1",
	"recipe":     "SELECT id::text, '' FROM recipes WHERE group_id = $1",
	"meal":       "SELECT id::text, '' FROM meal_plans WHERE group_id = $1",
	"cook":       "SELECT id::text, recipe_id::text FROM recipe_cooks WHERE group_id = $1",
	"note":       "SELECT id::text, '' FROM pinwall_posts WHERE group_id = $1",
	"section":    "SELECT id::text, '' FROM household_sections WHERE group_id = $1",
	"collection": "SELECT id::text, '' FROM collections WHERE group_id = $1",
}

func (h *home) find(id string) *thing {
	for _, t := range h.things {
		if t.id == id {
			return t
		}
	}
	return nil
}

// one is some thing of a kind that is there.
func (h *home) one(r *rand.Rand, kind string) *thing {
	var all []*thing
	for _, t := range h.things {
		if t.kind == kind && !t.gone {
			all = append(all, t)
		}
	}
	t, _ := pick(r, all)
	return t
}

func (h *home) in(r *rand.Rand, kind, in string) []*thing {
	var all []*thing
	for _, t := range h.things {
		if t.kind == kind && !t.gone && t.in == in {
			all = append(all, t)
		}
	}
	return all
}

// add remembers what a create answered.
func (h *home) add(a answer, kind, in string, says map[string]any) *thing {
	if !a.ok() {
		return nil
	}
	id := a.field("id")
	if id == "" {
		h.l.wrong("a new %s has no id: %s", kind, a.short())
		return nil
	}
	if t := h.find(id); t != nil {
		return t
	}
	t := &thing{kind: kind, id: id, in: in, says: says, made: h.l.step}
	h.things = append(h.things, t)
	return t
}

func (t *thing) say(fields map[string]any) {
	if t.says == nil {
		t.says = map[string]any{}
	}
	for k, v := range fields {
		t.says[k] = v
	}
}

// lose marks a thing, and what is in it, as gone.
func (h *home) lose(t *thing) {
	t.gone = true
	for _, o := range h.things {
		if o.in == t.id {
			o.gone = true
		}
	}
}

// drop deletes a thing through the API.
func (h *home) drop(r *rand.Rand, p *person, t *thing, path string) answer {
	t.cut = true
	a := h.do(r, p, "DELETE", path, nil, works)
	if a.ok() {
		h.lose(t)
	}
	return a
}

// do is a change to this household; what went through is remembered for
// outsiders to try.
func (h *home) do(r *rand.Rand, p *person, method, path string, body any, w want) answer {
	if h.l.loose {
		w = either
	}
	a := h.l.do(r, p, method, path, body, w)
	if a.ok() && len(h.l.calls) < 400 {
		h.l.calls = append(h.l.calls, call{h, method, path, body})
	}
	return a
}

// me is someone living here.
func (h *home) me(r *rand.Rand) *person {
	p, _ := pick(r, h.members)
	return p
}

func (h *home) lives(p *person) bool { return slices.Contains(h.members, p) }

// before reports whether a moved in before b.
func (h *home) before(a, b *person) bool {
	return slices.Index(h.movedIn, a) < slices.Index(h.movedIn, b)
}

func (h *home) comes(p *person) {
	if !h.lives(p) {
		h.members = append(h.members, p)
	}
	if !slices.Contains(h.movedIn, p) {
		h.movedIn = append(h.movedIn, p)
	}
	h.past = slices.DeleteFunc(h.past, func(o *person) bool { return o == p })
}

func (h *home) goes(p *person) {
	if h.lives(p) {
		h.members = slices.DeleteFunc(h.members, func(o *person) bool { return o == p })
		if !p.gone {
			h.past = append(h.past, p)
		}
	}
	if len(h.members) == 0 {
		h.dead = true
	}
}

// some is a few of those living here, one at least, in any order.
func (h *home) some(r *rand.Rand) []*person {
	all := slices.Clone(h.members)
	r.Shuffle(len(all), func(i, j int) { all[i], all[j] = all[j], all[i] })
	return all[:1+r.Intn(len(all))]
}

func ids(people []*person) []string {
	out := make([]string, len(people))
	for i, p := range people {
		out[i] = p.id
	}
	return out
}

// day is a date n days from the household's today.
func (h *home) day(n int) string {
	return h.l.w.now().In(h.zone).AddDate(0, 0, n).Format("2006-01-02")
}

func (l *life) person(id string) *person {
	for _, p := range l.people {
		if p.id == id {
			return p
		}
	}
	return nil
}

// adopt reads who and what is there from the database, after several people
// or a job changed it in an order nobody can tell.
func (l *life) adopt() {
	ctx := context.Background()
	for _, h := range l.homes {
		if l.w.count("SELECT count(*) FROM groups WHERE id = $1", h.id) == 0 {
			h.dead, h.members, h.things = true, nil, nil
			continue
		}
		rows, err := l.w.db.Query(ctx, "SELECT user_id::text, left_at IS NULL, merged_into IS NOT NULL FROM group_memberships WHERE group_id = $1 ORDER BY COALESCE(first_joined_at, joined_at), user_id", h.id)
		if err != nil {
			l.w.t.Fatal(err)
		}
		h.members, h.past, h.movedIn = nil, nil, nil
		var uid string
		var lives, merged bool
		_, err = pgx.ForEachRow(rows, []any{&uid, &lives, &merged}, func() error {
			p := l.person(uid)
			if p == nil {
				return fmt.Errorf("nobody knows member %s", uid)
			}
			h.movedIn = append(h.movedIn, p)
			switch {
			case lives:
				h.members = append(h.members, p)
			case !merged && !p.gone:
				h.past = append(h.past, p)
			}
			return nil
		})
		if err != nil {
			l.w.t.Fatal(err)
		}
		if len(h.members) == 0 {
			h.dead = true
		}
		there := map[string]bool{}
		for _, kind := range sortedKeys(kinds) {
			rows, err := l.w.db.Query(ctx, kinds[kind]+" ORDER BY 1", h.id)
			if err != nil {
				l.w.t.Fatal(err)
			}
			var id, in string
			_, err = pgx.ForEachRow(rows, []any{&id, &in}, func() error {
				there[id] = true
				t := h.find(id)
				if t == nil {
					t = &thing{kind: kind, id: id, in: in, made: l.step}
					h.things = append(h.things, t)
				}
				t.in, t.says, t.gone = in, nil, false
				return nil
			})
			if err != nil {
				l.w.t.Fatal(err)
			}
		}
		filed := l.w.strings("SELECT id::text FROM lists WHERE archived_at IS NOT NULL AND group_id = '" + h.id + "'")
		for _, t := range h.things {
			if t.kind == "list" {
				t.filed = slices.Contains(filed, t.id)
			}
			if !there[t.id] && !t.gone {
				// Somebody stopped the cleaning plan while its area was added.
				stopped := t.kind == "chore" && l.mix.crowd && len(l.w.strings("SELECT 'an area' FROM chores WHERE plan_id IS NOT NULL AND id = '"+t.id+"'")) > 0
				if !stopped && !t.cut && t.made == l.step && !h.dead && (t.kind != "meal" && t.kind != "cook" && t.kind != "payment" || !l.mix.crowd) && t.kind != "photo" && !l.cleared[t.id] && (t.in == "" || there[t.in]) {
					l.wrong("%s %s was answered as saved, nobody deleted it, and it is not there", t.kind, t.id)
				}
				t.gone = true
			}
			t.cut = false
		}
	}
}

func sortedKeys[V any](m map[string]V) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	slices.Sort(out)
	return out
}

// ---------------------------------------------------------------------------
// Moving in
// ---------------------------------------------------------------------------

var zones = []string{"Europe/Amsterdam", "Europe/Berlin", "America/New_York", "Asia/Kolkata", "Pacific/Auckland", "America/Santiago", "Asia/Tokyo", "Pacific/Kiritimati", "UTC"}

// newcomer is someone who just installed the app: a guest, or an account
// with a password.
func (l *life) newcomer(r *rand.Rand, zone string) *person {
	p := &person{name: l.name("per"), node: r.Intn(2), old: chance(r, 30)}
	if chance(r, 65) {
		p.guest = true
		body := map[string]any{"language": []string{"en", "de", "fr", "es", "nl"}[r.Intn(5)], "time_zone": zone}
		if chance(r, 70) {
			body["first_name"] = p.name
		}
		a := l.call(p.node, nil, "POST", "/auth/guest", nil, body, 0)
		l.judge(nil, "POST", "/auth/guest", body, a, works)
		if !p.session(a) {
			return nil
		}
		if body["first_name"] == nil {
			p.name = ""
		}
	} else {
		p.email = fmt.Sprintf("%s.%d@example.com", p.name, requests.Load())
		body := map[string]any{"email": p.email, "password": password, "first_name": p.name, "last_name": ""}
		a := l.call(p.node, nil, "POST", "/auth/register", nil, body, 0)
		l.judge(nil, "POST", "/auth/register", body, a, works)
		if !p.session(a) {
			return nil
		}
	}
	p.seen = l.w.now()
	if p.name == "" {
		p.name = "guest-" + p.id[:8]
	}
	l.people = append(l.people, p)
	return p
}

const password = "correct-Horse-7-battery"

// moveIn makes the first household with its people, and a second one whose
// people must never see the first.
func (l *life) moveIn(r *rand.Rand) {
	n := l.mix.people
	if n == 0 {
		n = []int{1, 2, 3, 4, 7, 13}[r.Intn(6)]
	}
	for i, size := range []int{n, 2} {
		zone := zones[r.Intn(len(zones))]
		first := l.newcomer(r, zone)
		if first == nil {
			return
		}
		h := l.newHome(r, first, zone)
		if h == nil {
			return
		}
		for range size - 1 {
			if p := l.newcomer(r, zone); p != nil {
				h.join(r, p)
			}
		}
		if i == 1 && chance(r, 50) {
			h.join(r, l.homes[0].me(r)) // someone who lives in both
		}
	}
	if l.mix.live {
		l.startFollowing()
	}
}

func (l *life) newHome(r *rand.Rand, first *person, zone string) *home {
	loc, err := time.LoadLocation(zone)
	if err != nil {
		l.w.t.Fatal(err)
	}
	h := &home{l: l, name: l.name("hom"), currency: []string{"EUR", "EUR", "USD", "JPY", "KWD"}[r.Intn(5)], zone: loc}
	a := l.do(r, first, "POST", "/groups", map[string]any{"name": h.name, "currency": h.currency, "time_zone": zone}, works)
	if h.id = a.field("id"); h.id == "" {
		return nil
	}
	l.homes = append(l.homes, h)
	h.comes(first)
	return h
}

// join lets p in with an invite: its link, or the code said out loud.
func (h *home) join(r *rand.Rand, p *person) {
	a := h.do(r, h.me(r), "POST", "/groups/"+h.id+"/members", map[string]any{"role": "member"}, works)
	if !a.ok() {
		return
	}
	code := a.field("code")
	if chance(r, 40) {
		code = strings.ToLower(a.field("spoken_code"))
	}
	l := h.l
	pre := l.call(r.Intn(2), nil, "GET", "/invites/"+code+"/preview", nil, nil, 0)
	l.judge(nil, "GET", "/invites/{code}/preview", nil, pre, works)
	was := h.lives(p)
	w := works
	if was {
		w = either // "already a member", or the same join tapped twice
	}
	a = l.do(r, p, "POST", "/groups/join", map[string]any{"code": code}, w)
	if a.ok() {
		h.comes(p)
	} else if !was && !l.loose {
		l.wrong("%s cannot join with a new invite: %s", p.name, a.short())
	}
}

// ---------------------------------------------------------------------------
// Reading
// ---------------------------------------------------------------------------

// views are the pages of a household an app keeps, and which live events
// make it read one again (frontend/lib/utils/live_events.dart and the
// repositories).
type view struct {
	name, path string
	on         func(event string) bool
	money      bool
}

func any1(prefixes ...string) func(string) bool {
	return func(e string) bool {
		return e == "sse:resync" || slices.ContainsFunc(prefixes, func(p string) bool { return strings.HasPrefix(e, p) })
	}
}

const (
	feedAll = "expense_deleted,settlements,list_item_checked,chore_turns,pinwall_post_created,household,member_removed,member_left,member_merge,member_away,cleaning_plan,grouped"
)

func (h *home) views() []view {
	g := "group_id=" + h.id
	from, to := h.day(-20), h.day(60)
	members := []string{"member:joined", "member:left", "member:removed", "member:stay_changed", "member:updated"}
	with := func(more ...string) func(string) bool { return any1(append(slices.Clone(members), more...)...) }
	out := []view{
		{"household", "/groups/" + h.id, with("group:updated"), false},
		{"members", "/groups/" + h.id + "/members", with("group:updated"), false},
		{"feed", "/activity?limit=100&" + g + "&include=" + feedAll, with("chore:", "expense:", "settlement:", "meal_plan:", "recipe:", "list:", "group:updated", "group:sections_changed", "pinwall:post_"), false},
		{"expenses", "/expenses?limit=200&" + g, with("expense:", "settlement:"), true},
		{"balances", "/finance/summary?" + g, with("expense:", "settlement:"), true},
		{"payments", "/finance/settlements?limit=200&" + g, with("expense:", "settlement:"), true},
		{"bills", "/recurring-expenses?limit=200&" + g, any1("recurring_expense:"), true},
		{"lists", "/lists?limit=200&" + g, any1("list:"), false},
		{"chores", "/chores?limit=200&" + g, any1("chore:"), false},
		{"turns", "/chores/current?include=handoffs,plan,cleaning&" + g, any1("chore:"), false},
		{"away", "/chores/away?include=ended&" + g, with("chore:"), false},
		{"dinners", "/meal-plans?limit=200&include=entries&" + g + "&from=" + from + "&to=" + to, any1("meal_plan:"), false},
		{"recipes", "/recipes?limit=200&" + g, any1("recipe:"), false},
		{"cooks", "/recipes/cooks?" + g, any1("recipe:cooked"), false},
		{"notes", "/pinwall/posts?limit=200&" + g, any1("pinwall:"), false},
		{"sections", "/groups/" + h.id + "/sections", with("group:sections_changed"), false},
		{"calendar", "/calendar?include=external&include=entries&" + g + "&from=" + from + "&to=" + to, any1("meal_plan:", "recipe:updated", "chore:", "expense:", "recurring_expense:", "pinwall:post_", "calendar:external_changed", "list:updated", "list:deleted"), false},
		{"claims", "/groups/" + h.id + "/claims", with("group:updated"), false},
	}
	for _, t := range h.things {
		if t.kind == "list" && !t.gone {
			out = append(out, view{"lines of " + t.id, "/lists/" + t.id + "/items?limit=200", with("list:", "chore:deleted", "meal_plan:deleted", "recipe:deleted"), false})
		}
	}
	return out
}

// index finds every object with an id in an answer.
func index(v any, out map[string]map[string]any) {
	switch v := v.(type) {
	case []any:
		for _, e := range v {
			index(e, out)
		}
	case map[string]any:
		if id, ok := v["id"].(string); ok && id != "" {
			out[id] = v
		}
		for _, e := range v {
			index(e, out)
		}
	}
}

func parse(raw []byte) any {
	var v any
	_ = json.Unmarshal(raw, &v)
	return v
}

func same(a, b any) bool {
	norm := func(v any) string {
		raw, _ := json.Marshal(v)
		s := string(raw)
		if s == "null" || s == `""` || s == "[]" {
			return ""
		}
		var t string
		if json.Unmarshal(raw, &t) == nil {
			if at, err := time.Parse(time.RFC3339Nano, t); err == nil {
				return at.UTC().Format(time.RFC3339)
			}
		}
		return s
	}
	return norm(a) == norm(b)
}
