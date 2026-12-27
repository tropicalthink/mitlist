package storm

import (
	"encoding/json"
	"fmt"
	"math"
	"math/rand"
	"net/http"
	"slices"
	"strings"
	"time"
)

type m = map[string]any

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

var _ = register("people", 4, "someone moves in", func(h *home, r *rand.Rand) {
	if len(h.members) >= 16 || len(h.l.people) >= 24 {
		return
	}
	// Sometimes someone who lived here, or lives here, opens a link again.
	if chance(r, 30) {
		if p, ok := pick(r, h.movedIn); ok && !p.gone && !h.merged(p) {
			h.join(r, p)
			return
		}
	}
	if p := h.l.newcomer(r, h.zone.String()); p != nil {
		h.join(r, p)
	}
})

var _ = register("people", 3, "someone leaves", func(h *home, r *rand.Rand) {
	p := h.me(r)
	w := works
	if len(h.members) == 1 {
		w = refused
	}
	if a := h.do(r, p, "DELETE", "/groups/"+h.id+"/members/"+p.id, nil, w); a.ok() {
		h.goes(p)
	}
})

var _ = register("people", 3, "someone is removed", func(h *home, r *rand.Rand) {
	p, o := h.me(r), h.me(r)
	if p == o {
		return
	}
	w := works
	if !h.before(p, o) {
		w = refused
		if o.guest {
			w = either // unseen for a week, or not
		}
	}
	if a := h.do(r, p, "DELETE", "/groups/"+h.id+"/members/"+o.id, nil, w); a.ok() {
		h.goes(o)
	}
})

var _ = register("people", 4, "a removal is undone", func(h *home, r *rand.Rand) {
	// Anyone who once lived there, those who deleted their account since too.
	if o, ok := pick(r, slices.DeleteFunc(slices.Clone(h.movedIn), h.lives)); ok {
		if a := h.do(r, h.me(r), "POST", "/groups/"+h.id+"/members/"+o.id+"/restore", nil, either); a.ok() {
			h.comes(o)
		}
	}
})

var _ = register("people", 3, "moved out", func(h *home, r *rand.Rand) {
	p, o := h.me(r), h.me(r)
	path := "/groups/" + h.id + "/members/" + o.id + "/moved-out"
	w := either
	if p == o {
		w = refused
	}
	if chance(r, 60) {
		h.do(r, p, "POST", path, nil, w)
	} else {
		h.do(r, []*person{p, o}[r.Intn(2)], "DELETE", path, nil, either)
	}
})

var _ = register("people", 3, "a last day", func(h *home, r *rand.Rand) {
	p, o := h.me(r), h.me(r)
	path := "/groups/" + h.id + "/members/" + o.id + "/stay"
	if chance(r, 40) {
		h.do(r, p, "DELETE", path, nil, either)
		return
	}
	n := r.Intn(12)
	w := either
	switch {
	case len(h.members) == 1:
		w = refused
	case p == o || h.before(p, o):
		w = works
	case !o.guest:
		w = refused
	}
	h.do(r, p, "PUT", path, m{"leaves_on": h.day(n)}, w)
})

var _ = register("people", 3, "away", func(h *home, r *rand.Rand) {
	p := h.me(r)
	if chance(r, 35) {
		h.do(r, p, "DELETE", "/chores/away?group_id="+h.id, nil, works)
		return
	}
	from := r.Intn(4)
	h.do(r, p, "PUT", "/chores/away", m{"group_id": h.id, "starts_on": h.day(from), "ends_on": h.day(from + r.Intn(10))}, works)
})

var _ = register("people", 3, "someone names themselves", func(h *home, r *rand.Rand) {
	p := h.me(r)
	name := h.l.name("per")
	a := h.l.do(r, p, "PATCH", "/auth/me", m{"first_name": name}, works)
	h.l.formerNameChanged(p)
	if a.ok() && !h.l.loose {
		for _, o := range h.members {
			a := h.l.get(o.node, o, "/groups/"+h.id+"/members", nil)
			if !strings.Contains(string(a.body), name) {
				h.l.wrong("%s calls themselves %s and %s does not see it: %s", p.name, name, o.name, a.short())
			}
			break
		}
	}
})

var _ = register("people", 2, "a guest makes an account", func(h *home, r *rand.Rand) {
	p := h.me(r)
	if !p.guest {
		return
	}
	email := fmt.Sprintf("%s.%d@example.com", h.l.name("per"), requests.Load())
	a := h.l.call(p.node, p, "POST", "/auth/guest/convert", nil, m{"email": email, "password": password, "first_name": p.name, "last_name": ""}, 0)
	h.l.judge(p, "POST", "/auth/guest/convert", nil, a, either)
	if a.ok() && p.session(a) {
		p.guest, p.email = false, email
	} else if !a.ok() && !h.l.loose {
		h.l.wrong("%s cannot make an account of their guest: %s", p.name, a.short())
	}
})

var _ = register("people", 2, "a new phone", func(h *home, r *rand.Rand) {
	p := h.me(r)
	if p.email == "" {
		return
	}
	a := h.l.call(1-p.node, nil, "POST", "/auth/login", nil, m{"email": p.email, "password": password}, 0)
	h.l.judge(p, "POST", "/auth/login", nil, a, works)
	if p.session(a) {
		p.node = 1 - p.node
	}
})

var _ = register("people", 1, "an account is deleted", func(h *home, r *rand.Rand) {
	p := h.me(r)
	l := h.l
	was := p.gone
	l.get(p.node, p, "/auth/me", nil) // renews the session
	p.gone = true                     // what they still have under way may be refused from here on
	a := l.call(p.node, p, "DELETE", "/auth/me", nil, nil, 0)
	l.judge(p, "DELETE", "/auth/me", nil, a, either)
	if !a.ok() {
		p.gone = was
		if !l.loose {
			l.wrong("%s cannot delete their account: %s", p.name, a.short())
		}
		return
	}
	p.gone = true
	l.formerNameChanged(p)
	for _, o := range l.homes {
		o.goes(p)
	}
	if !l.loose {
		l.adoptQuietly()
	}
})

// formerNameChanged: a household someone has left is not told of their new
// name, or that they have none any more. Its feed says it when next read.
func (l *life) formerNameChanged(p *person) {
	for _, f := range l.follow {
		if !f.h.lives(p) {
			delete(f.kept, "feed")
		}
	}
}

func (h *home) merged(p *person) bool {
	return h.l.w.count("SELECT count(*) FROM group_memberships WHERE group_id = $1 AND user_id = $2 AND merged_into IS NOT NULL", h.id, p.id) > 0
}

var _ = register("people", 5, "that was me", func(h *home, r *rand.Rand) {
	l := h.l
	var guests []*person
	for _, p := range h.members {
		if p.guest {
			guests = append(guests, p)
		}
	}
	guest, ok := pick(r, guests)
	if !ok {
		return
	}
	do := r.Intn(5)
	if open := l.w.strings("SELECT guest_id::text FROM member_claims WHERE ended_at IS NULL AND group_id = '" + h.id + "' ORDER BY created_at"); do > 1 && len(open) > 0 {
		guest = l.person(open[0])
	}
	path := "/groups/" + h.id + "/members/" + guest.id + "/claim"
	me := h.me(r)
	switch do {
	case 0, 1: // the phone was lost some days ago, and its person is back as someone new
		if me == guest {
			return
		}
		l.w.exec("UPDATE users SET guest_last_seen_at = now() - interval '3 hours', last_active_at = now() - interval '3 hours' WHERE id = $1", guest.id)
		if !h.do(r, me, "POST", path, nil, either).ok() || chance(r, 40) {
			return
		}
		judge := h.me(r)
		if judge == me || judge == guest {
			return
		}
		if chance(r, 25) {
			h.do(r, judge, "DELETE", path, nil, works)
		} else if h.do(r, judge, "POST", path+"/confirm", nil, works).ok() && !l.loose {
			l.moved = true
			l.adoptQuietly()
		}
	case 2:
		h.do(r, me, "DELETE", path, nil, either)
	default:
		a := h.do(r, me, "POST", path+"/confirm", nil, either)
		if a.ok() && !l.loose {
			l.moved = true
			l.adoptQuietly()
		}
	}
})

// adoptQuietly reads who lives where after something that changes a lot at
// once.
func (l *life) adoptQuietly() { l.w.still(); l.adopt() }

var _ = register("people", 1, "the household is renamed", func(h *home, r *rand.Rand) {
	h.name = h.l.name("hom")
	h.do(r, h.me(r), "PATCH", "/groups/"+h.id, m{"name": h.name}, works)
})

var _ = register("people", 1, "the household is deleted", func(h *home, r *rand.Rand) {
	if len(h.members) > 1 && chance(r, 80) || h == h.l.homes[0] && chance(r, 70) {
		return
	}
	w := works
	if len(h.members) > 1 {
		w = refused
	}
	if a := h.do(r, h.me(r), "DELETE", "/groups/"+h.id, nil, w); a.ok() {
		h.dead, h.members, h.things, h.past = true, nil, nil, nil
	}
})

var _ = register("people", 6, "an outsider tries", func(h *home, r *rand.Rand) {
	l := h.l
	var mine []call
	for _, c := range l.calls {
		if c.h == h {
			mine = append(mine, c)
		}
	}
	c, ok := pick(r, mine)
	if !ok || l.loose {
		return
	}
	var out []*person
	for _, p := range l.people {
		if !p.gone && !h.lives(p) {
			out = append(out, p)
		}
	}
	p, ok := pick(r, out)
	if !ok || strings.HasPrefix(c.path, "/finance/settlements") || strings.HasPrefix(c.path, "/shared-recipes/") {
		return // someone who left settles what is left, and a shared recipe is for whoever has its link
	}
	w := refused
	if strings.HasSuffix(c.path, "/stay") || strings.HasSuffix(c.path, "/moved-out") || c.path == "/lists/ops" || c.path == "/shopping/complete" {
		w = either
	}
	before := l.w.still()
	l.do(r, p, c.method, c.path, c.body, w)
	if after := l.w.still(); after != before {
		l.wrong("%s, who does not live there, changed %s with %s %s", p.name, differ(before, after), c.method, c.path)
	}
})

// ---------------------------------------------------------------------------
// Lists
// ---------------------------------------------------------------------------

var _ = register("lists", 2, "a list", func(h *home, r *rand.Rand) {
	name := h.l.name("lis")
	a := h.do(r, h.me(r), "POST", "/lists", m{"group_id": h.id, "name": name, "type": []string{"shopping", "todo"}[r.Intn(2)]}, works)
	h.add(a, "list", "", m{"name": name})
})

func (h *home) list(r *rand.Rand) *thing {
	if t := h.one(r, "list"); t != nil {
		return t
	}
	name := h.l.name("lis")
	return h.add(h.do(r, h.me(r), "POST", "/lists", m{"group_id": h.id, "name": name, "type": "shopping"}, works), "list", "", m{"name": name})
}

func (h *home) line(r *rand.Rand) (m, m) {
	name := h.l.name("lin")
	body := m{"name": name, "quantity": r.Intn(5) + 1}
	if chance(r, 60) {
		body["price_cents"] = r.Intn(3000)
	}
	if chance(r, 30) {
		body["unit"], body["note"] = "kg", h.l.name("lin")
	}
	says := m{}
	for k, v := range body {
		says[k] = v
	}
	if chance(r, 15) {
		if t := h.one(r, "meal"); t != nil {
			body["for_meal_plan_id"], says["for_meal_plan_id"] = t.id, t.id
		}
	}
	if chance(r, 10) {
		if t := h.one(r, "chore"); t != nil {
			body["for_chore_id"], says["for_chore_id"] = t.id, t.id
		}
	}
	return body, says
}

var _ = register("lists", 14, "a line", func(h *home, r *rand.Rand) {
	if l := h.list(r); l != nil {
		body, says := h.line(r)
		says["checked"] = false
		h.add(h.do(r, h.me(r), "POST", "/lists/"+l.id+"/items", body, works), "item", l.id, says)
	}
})

var _ = register("lists", 12, "a tick", func(h *home, r *rand.Rand) {
	if t := h.one(r, "item"); t != nil {
		on := chance(r, 70)
		body := m{"checked": on}
		if e := h.one(r, "expense"); on && e != nil && chance(r, 20) {
			body["ticked_by_expense_id"] = e.id
		}
		if a := h.do(r, h.me(r), "PATCH", "/lists/"+t.in+"/items/"+t.id, body, works); a.ok() {
			t.say(m{"checked": on})
		}
	}
})

var _ = register("lists", 6, "a line is edited", func(h *home, r *rand.Rand) {
	if t := h.one(r, "item"); t != nil {
		body := m{}
		switch r.Intn(4) {
		case 0:
			body["name"] = h.l.name("lin")
		case 1:
			body["quantity"] = r.Intn(9) + 1
		case 2:
			body["price_cents"] = r.Intn(5000)
		case 3:
			body["note"] = h.l.name("lin")
		}
		if a := h.do(r, h.me(r), "PATCH", "/lists/"+t.in+"/items/"+t.id, body, works); a.ok() {
			t.say(body)
		}
	}
})

var _ = register("lists", 4, "a line goes", func(h *home, r *rand.Rand) {
	if t := h.one(r, "item"); t != nil {
		h.drop(r, h.me(r), t, "/lists/"+t.in+"/items/"+t.id)
	}
})

var _ = register("lists", 4, "a line comes back", func(h *home, r *rand.Rand) {
	var gone []*thing
	for _, t := range h.things {
		if t.kind == "item" && t.gone {
			if l := h.find(t.in); l != nil && !l.gone {
				gone = append(gone, t)
			}
		}
	}
	if t, ok := pick(r, gone); ok {
		if a := h.do(r, h.me(r), "POST", "/lists/"+t.in+"/items/"+t.id+"/restore", nil, works); a.ok() {
			t.gone = false
			delete(t.says, "for_meal_plan_id") // the dinner may have gone meanwhile
			delete(t.says, "for_chore_id")
		}
	}
})

var _ = register("lists", 2, "ticked lines are cleared", func(h *home, r *rand.Rand) {
	if l := h.one(r, "list"); l != nil {
		for _, t := range h.in(r, "item", l.id) {
			t.cut = true
		}
		all := chance(r, 20)
		a := h.do(r, h.me(r), "POST", "/lists/"+l.id+"/items/clear", m{"only_checked": !all}, works)
		for _, gone := range anID.FindAllString(strings.ReplaceAll(string(a.body), `"`, "/"), -1) {
			h.l.cleared[gone[1:]] = true
		}
		if a.ok() && !h.l.loose {
			for _, t := range h.in(r, "item", l.id) {
				if h.l.cleared[t.id] {
					t.gone = true
				} else if all || t.says["checked"] == true {
					{
						h.l.wrong("clearing %s does not name line %s, which it removed: %s", l.id, t.id, a.short())
					}
				}
			}
		}
	}
})

var _ = register("lists", 3, "lines are reordered", func(h *home, r *rand.Rand) {
	if l := h.one(r, "list"); l != nil {
		var order []string
		for _, t := range h.in(r, "item", l.id) {
			order = append(order, t.id)
		}
		if len(order) > 1 {
			r.Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
			h.do(r, h.me(r), "POST", "/lists/"+l.id+"/reorder", m{"item_ids": order}, works)
		}
	}
})

var _ = register("lists", 5, "a visit's changes in one request", func(h *home, r *rand.Rand) {
	l := h.list(r)
	if l == nil {
		return
	}
	var batch []m
	var after []func(answer)
	lines := h.in(r, "item", l.id)
	for range 1 + r.Intn(6) {
		t, ok := pick(r, lines)
		switch {
		case !ok || chance(r, 40):
			body, says := h.line(r)
			says["checked"] = false
			batch = append(batch, m{"method": "POST", "path": "/lists/" + l.id + "/items", "body": body})
			after = append(after, func(a answer) { h.add(a, "item", l.id, says) })
		case chance(r, 60):
			on := chance(r, 70)
			batch = append(batch, m{"method": "PATCH", "path": "/lists/" + l.id + "/items/" + t.id, "body": m{"checked": on}})
			after = append(after, func(a answer) {
				if a.ok() {
					t.say(m{"checked": on})
				}
			})
		default:
			t.cut = true
			batch = append(batch, m{"method": "DELETE", "path": "/lists/" + l.id + "/items/" + t.id})
			after = append(after, func(a answer) {
				if a.ok() {
					t.gone = true
				}
			})
			lines = slices.DeleteFunc(lines, func(o *thing) bool { return o == t })
		}
	}
	for _, op := range batch {
		op["idempotency_key"] = id(r)
	}
	p := h.me(r)
	for try := 0; len(batch) > 0; try++ {
		a := h.do(r, p, "POST", "/lists/ops", m{"ops": batch}, works)
		var res struct {
			Results []struct {
				Status int             `json:"status"`
				Body   json.RawMessage `json:"body"`
				Retry  string          `json:"retry_after"`
			} `json:"results"`
		}
		if !a.ok() {
			return
		}
		if err := json.Unmarshal(a.body, &res); err != nil || len(res.Results) == 0 {
			h.l.wrong("POST /lists/ops answers %s", a.short())
			return
		}
		answered := 0
		for i, one := range res.Results {
			got := answer{status: one.Status, body: one.Body, header: http.Header{"Retry-After": {one.Retry}}}
			if got.verdict() == "later" {
				break // the app sends it, and what comes after it, again
			}
			if one.Status >= 500 || !got.ok() && !h.l.loose {
				h.l.wrong("op %d of a batch, %v, answers %s", i, batch[i], got.short())
			}
			after[i](got)
			answered++
		}
		if answered < len(batch) && (try == 60 || !h.l.loose && !h.l.mix.bad) {
			h.l.wrong("%d ops sent, %d answered: %s", len(batch), answered, a.short())
			return
		}
		batch, after = batch[answered:], after[answered:]
		h.l.nap(time.Duration(try) * time.Millisecond)
	}
})

var _ = register("lists", 3, "a trip's lines ticked at once", func(h *home, r *rand.Rand) {
	if l := h.one(r, "list"); l != nil {
		var some []string
		var them []*thing
		for _, t := range h.in(r, "item", l.id) {
			if chance(r, 50) {
				some, them = append(some, t.id), append(them, t)
			}
		}
		if len(some) == 0 {
			return
		}
		h.do(r, h.me(r), "PUT", "/shopping/now", m{"group_id": h.id, "list_ids": []string{l.id}}, works)
		if a := h.do(r, h.me(r), "POST", "/shopping/complete", m{"item_ids": some}, works); a.ok() {
			for _, t := range them {
				t.say(m{"checked": true})
			}
		}
	}
})

var _ = register("lists", 3, "the list becomes an expense", func(h *home, r *rand.Rand) {
	if l := h.one(r, "list"); l != nil {
		name := h.l.name("exp")
		a := h.do(r, h.me(r), "POST", "/lists/"+l.id+"/generate-expense", m{"description": name}, either)
		h.l.moved = true
		if a.ok() {
			h.add(a, "expense", "", nil)
		}
	}
})

var _ = register("lists", 2, "more of something", func(h *home, r *rand.Rand) {
	l, t := h.one(r, "list"), h.one(r, "item")
	if l == nil {
		return
	}
	name := h.l.name("lin")
	if t != nil && t.in == l.id && t.says["name"] != nil && chance(r, 70) {
		name = t.says["name"].(string)
		h.l.often[name] = true
	}
	a := h.do(r, h.me(r), "POST", "/lists/"+l.id+"/items/add", m{"name": name, "amount": r.Intn(4) + 1}, works)
	if a.ok() {
		if got := h.add(a, "item", l.id, m{"name": name}); got != nil {
			delete(got.says, "quantity")
			got.gone = false
			got.say(m{"checked": false})
		}
	}
})

var _ = register("lists", 2, "something about a list", func(h *home, r *rand.Rand) {
	l := h.one(r, "list")
	if l == nil {
		return
	}
	p := h.me(r)
	switch r.Intn(8) {
	case 0:
		if h.do(r, p, "POST", "/lists/"+l.id+"/archive", nil, works).ok() {
			l.filed = true
		}
	case 1:
		if h.do(r, p, "POST", "/lists/"+l.id+"/unarchive", nil, works).ok() {
			l.filed = false
		}
	case 2:
		name := h.l.name("lis")
		if h.do(r, p, "PATCH", "/lists/"+l.id, m{"name": name}, works).ok() {
			l.say(m{"name": name})
		}
	case 3:
		h.do(r, p, "PUT", "/lists/"+l.id+"/reminder", m{"remind_at": h.l.w.now().Add(time.Duration(r.Intn(50)) * time.Hour).UTC().Format(time.RFC3339)}, either)
	case 4:
		h.do(r, p, "POST", "/lists/"+l.id+"/notifications/opened", nil, works)
	case 5:
		h.do(r, p, "PUT", "/lists/"+l.id+"/notifications/follow", m{"notify": chance(r, 60)}, works)
	case 6:
		if t := h.one(r, "item"); t != nil {
			h.do(r, p, "POST", "/lists/"+t.in+"/items/"+t.id+"/claim", nil, either)
		}
	case 7:
		if chance(r, 40) {
			h.drop(r, p, l, "/lists/"+l.id)
		}
	}
})

// ---------------------------------------------------------------------------
// Money
// ---------------------------------------------------------------------------

func price(r *rand.Rand) int64 {
	switch r.Intn(9) {
	case 0:
		return int64(r.Intn(3)) + 1
	case 1:
		return r.Int63n(3_000_000_000) + 1
	case 2, 3:
		return int64(r.Intn(40)) + 1
	default:
		return int64(r.Intn(30000)) + 1
	}
}

// split shares total between some of those living here, in one of the ways
// the app has.
func (h *home) split(r *rand.Rand, total int64) (string, []m) {
	who := h.some(r)
	n := int64(len(who))
	mode := []string{"equal", "equal", "shares", "percentage", "exact"}[r.Intn(5)]
	if mode == "exact" && total < n {
		mode = "equal"
	}
	left, percent := total, int64(10000)
	var out []m
	for i, p := range who {
		row, rest := m{"user_id": p.id}, n-int64(i)
		switch mode {
		case "shares":
			row["shares"] = r.Intn(5) + 1
		case "percentage":
			v := percent
			if rest > 1 {
				v = 1 + r.Int63n(percent-rest+1)
			}
			row["percentage"], percent = v, percent-v
		case "exact":
			v := left
			if rest > 1 {
				v = 1 + r.Int63n(left-rest+1)
			}
			row["amount"], left = v, left-v
		}
		out = append(out, row)
	}
	return mode, out
}

// foreign is a currency that is not the household's, with its rate.
func (h *home) foreign(r *rand.Rand, body m) {
	all := []string{"EUR", "USD", "JPY", "KWD", "HUF", "ISK"}
	c := all[r.Intn(len(all))]
	if c != h.currency {
		body["currency"], body["fx_rate"] = c, math.Round((0.01+r.Float64()*r.Float64()*150)*1e4)/1e4
	}
}

func (h *home) when(r *rand.Rand) string {
	at := h.l.w.now().Add(-time.Duration(r.Intn(72)) * time.Hour)
	return at.In(h.zone).Format(time.RFC3339)
}

var _ = register("money", 14, "an expense", func(h *home, r *rand.Rand) {
	p, payer := h.me(r), h.me(r)
	total, name := price(r), h.l.name("exp")
	body := m{"group_id": h.id, "payer_id": payer.id, "amount": total, "description": name, "currency": h.currency, "date": h.when(r), "category": "groceries", "notes": h.l.name("exp")}
	w := works
	if p.old && chance(r, 40) {
		body["split_user_ids"] = ids(h.some(r))
	} else {
		body["split_mode"], body["splits"] = h.split(r, total)
	}
	if chance(r, 20) {
		h.foreign(r, body)
		if body["split_mode"] == "exact" {
			body["split_mode"] = "equal"
		}
		w = either // less than a cent at home, or too much
	}
	if mode := body["split_mode"]; total < int64(len(h.members)) || total < 10000 && (mode == "percentage" || mode == "shares") {
		w = either // someone's share is less than a cent
	}
	if chance(r, 20) {
		if l := h.one(r, "list"); l != nil {
			var lines []string
			for _, t := range h.in(r, "item", l.id) {
				if chance(r, 60) {
					lines = append(lines, t.id)
				}
			}
			body["list_item_ids"] = lines
		}
	}
	a := h.do(r, p, "POST", "/expenses", body, w)
	h.add(a, "expense", "", m{"description": name, "amount": total, "payer_id": payer.id, "currency": body["currency"], "date": body["date"], "notes": body["notes"]})
	if w == works && !h.l.loose && a.ok() && chance(r, 25) {
		// The same purchase, typed again by someone else, is another one; a
		// request without a key is one each time.
		return
	}
})

var _ = register("money", 8, "an expense is edited", func(h *home, r *rand.Rand) {
	t := h.one(r, "expense")
	if t == nil {
		return
	}
	body, says := m{}, m{}
	set := func(k string, v any) { body[k], says[k] = v, v }
	total := price(r)
	w := either
	switch r.Intn(6) {
	case 0:
		set("amount", total)
	case 1:
		set("description", h.l.name("exp"))
		w = works
	case 2:
		set("payer_id", h.me(r).id)
	case 3:
		set("amount", total)
		body["split_mode"], body["splits"] = h.split(r, total)
	case 4:
		h.foreign(r, body)
		if c := body["currency"]; c != nil {
			says["currency"] = c
		}
	case 5:
		set("notes", h.l.name("exp"))
		set("date", h.when(r))
		w = works
	}
	if len(body) == 0 {
		return
	}
	if a := h.do(r, h.me(r), "PATCH", "/expenses/"+t.id, body, w); a.ok() {
		t.say(says)
	}
})

var _ = register("money", 3, "an expense is deleted", func(h *home, r *rand.Rand) {
	if t := h.one(r, "expense"); t != nil {
		t.cut = true
		if a := h.do(r, h.me(r), "DELETE", "/expenses/"+t.id, nil, either); a.ok() {
			h.lose(t)
		}
	}
})

var _ = register("money", 6, "a payment", func(h *home, r *rand.Rand) {
	p := h.me(r)
	others := append(slices.Clone(h.members), h.past...)
	if len(h.past) > 0 && chance(r, 15) {
		p, _ = pick(r, h.past)
	}
	o, _ := pick(r, others)
	if o == p {
		return
	}
	from, to := p, o
	if chance(r, 50) {
		from, to = o, p
	}
	total := price(r)
	a := h.do(r, p, "POST", "/finance/settlements", m{"group_id": h.id, "from_user_id": from.id, "to_user_id": to.id, "amount": total}, either)
	h.add(a, "payment", "", m{"amount": total, "from_user_id": from.id, "to_user_id": to.id})
})

var _ = register("money", 8, "a payment is answered", func(h *home, r *rand.Rand) {
	t := h.one(r, "payment")
	if t == nil || t.says["to_user_id"] == nil {
		return
	}
	p := h.l.person(t.says[[]string{"to_user_id", "from_user_id"}[r.Intn(2)]].(string))
	if p == nil || p.gone || chance(r, 10) {
		p = h.me(r)
	}
	switch r.Intn(6) {
	case 0:
		t.cut = true
		if h.do(r, p, "DELETE", "/finance/settlements/"+t.id, nil, either).ok() {
			t.gone = true
		}
	case 1:
		if h.do(r, p, "POST", "/finance/settlements/"+t.id+"/decline", nil, either).ok() {
			t.say(m{"status": "declined"})
		}
	default:
		if h.do(r, p, "POST", "/finance/settlements/"+t.id+"/confirm", nil, either).ok() {
			t.say(m{"status": "confirmed"})
		}
	}
})

var _ = register("money", 3, "everything is settled", func(h *home, r *rand.Rand) {
	// Whoever owes pays what the app suggests, and it is confirmed.
	l := h.l
	a := l.get(0, h.me(r), "/finance/summary?group_id="+h.id, nil)
	var sum summary
	if l.loose || !a.ok() || json.Unmarshal(a.body, &sum) != nil {
		return
	}
	for _, s := range sum.Reimbursements {
		from, to := l.person(s.From), l.person(s.To)
		if from == nil || to == nil || from.gone || to.gone {
			return
		}
		a := h.do(r, from, "POST", "/finance/settlements", m{"group_id": h.id, "from_user_id": s.From, "to_user_id": s.To, "amount": s.Amount}, works)
		if t := h.add(a, "payment", "", m{"amount": s.Amount, "from_user_id": s.From, "to_user_id": s.To}); t != nil {
			if h.do(r, to, "POST", "/finance/settlements/"+t.id+"/confirm", nil, works).ok() {
				t.say(m{"status": "confirmed"})
			}
		}
	}
	a = l.get(1, h.me(r), "/finance/summary?group_id="+h.id, nil)
	sum = summary{}
	_ = json.Unmarshal(a.body, &sum)
	for _, b := range sum.Balances {
		if b.Total != 0 {
			l.wrong("everything suggested was paid and %s still has %d", b.UserID, b.Total)
		}
	}
})

var _ = register("money", 4, "a repeating bill", func(h *home, r *rand.Rand) {
	total, name := price(r)+20, h.l.name("exp")
	mode, inputs := h.split(r, total)
	due := h.l.w.now().Add(time.Duration(1+r.Intn(60)) * time.Hour).In(h.zone)
	body := m{"group_id": h.id, "payer_id": h.me(r).id, "amount": total, "description": name, "currency": h.currency,
		"frequency": []string{"daily", "weekly", "biweekly", "monthly", "yearly"}[r.Intn(5)], "next_due": due.Format(time.RFC3339), "is_active": true, "split_mode": mode, "split_inputs": inputs}
	a := h.do(r, h.me(r), "POST", "/recurring-expenses", body, either)
	h.add(a, "bill", "", m{"description": name, "amount": total})
})

var _ = register("money", 2, "a repeating bill is changed", func(h *home, r *rand.Rand) {
	t := h.one(r, "bill")
	if t == nil {
		return
	}
	switch r.Intn(4) {
	case 0:
		t.cut = true
		if h.do(r, h.me(r), "DELETE", "/recurring-expenses/"+t.id, nil, either).ok() {
			t.gone = true
		}
	case 1:
		h.do(r, h.me(r), "PATCH", "/recurring-expenses/"+t.id, m{"is_active": chance(r, 60)}, either)
	case 2:
		total := price(r) + 20
		if h.do(r, h.me(r), "PATCH", "/recurring-expenses/"+t.id, m{"amount": total}, either).ok() {
			t.say(m{"amount": total})
		}
	case 3:
		h.do(r, h.me(r), "PATCH", "/recurring-expenses/"+t.id, m{"payer_id": h.me(r).id}, either)
	}
})

// ---------------------------------------------------------------------------
// Chores
// ---------------------------------------------------------------------------

var _ = register("chores", 5, "a chore", func(h *home, r *rand.Rand) {
	name := h.l.name("cho")
	body := m{"group_id": h.id, "name": name, "rotation_type": "rotate",
		"frequency":       []string{"daily", "daily", "weekly", "monthly", "none", "adaptive", "yearly"}[r.Intn(7)],
		"period_interval": r.Intn(3) + 1, "period_config": []string{"monday", "friday"}[:r.Intn(3)],
		"track_date_only": chance(r, 50), "rollover": chance(r, 50),
		"start_date":        h.l.w.now().AddDate(0, 0, r.Intn(6)-2).In(h.zone).Format(time.RFC3339),
		"assignment_type":   []string{"round-robin", "random", "who-least-did-first", "no-assignment", "in-alphabetical-order"}[r.Intn(5)],
		"assignment_config": ids(h.some(r)), "supplies": []string{h.l.name("cho")}}
	p := h.me(r)
	if !p.old && chance(r, 50) {
		body["effort"] = r.Intn(3) + 1
	}
	h.add(h.do(r, p, "POST", "/chores", body, works), "chore", "", m{"name": name})
})

var _ = register("chores", 10, "a turn", func(h *home, r *rand.Rand) {
	t := h.one(r, "chore")
	if t == nil {
		return
	}
	p, path := h.me(r), "/chores/"+t.id
	switch r.Intn(11) {
	case 0, 1, 2, 3:
		h.do(r, p, "POST", path+"/complete", m{"notes": h.l.name("cho")}, either)
	case 10:
		h.do(r, p, "POST", path+"/complete?done_by="+h.me(r).id, m{}, either)
	case 4, 5:
		h.do(r, p, "POST", path+"/skip", m{}, either)
	case 6:
		h.do(r, p, "POST", path+"/undo", nil, either)
	case 7:
		h.do(r, p, "PATCH", path+"/pending", m{"assignee_id": h.me(r).id}, either)
	case 8:
		h.do(r, p, "PATCH", path+"/pending", m{"due_date": h.l.w.now().Add(time.Duration(r.Intn(80)) * time.Hour).UTC().Format(time.RFC3339)}, either)
	case 9:
		h.do(r, p, "POST", path+"/rotate", nil, either)
	}
})

var _ = register("chores", 2, "a turn, named", func(h *home, r *rand.Rand) {
	// What the widget and a double tap do: the turn that was on screen.
	l, p := h.l, h.me(r)
	a := l.get(p.node, p, "/chores/current?group_id="+h.id, nil)
	var turns []struct {
		Chore   struct{ ID string }
		Pending []struct{ ID string }
	}
	_ = json.Unmarshal(a.body, &turns)
	found := map[string]map[string]any{}
	index(parse(a.body), found)
	var open []map[string]any
	for _, id := range sortedKeys(found) {
		if o := found[id]; o["status"] == "pending" && o["chore_id"] != nil {
			open = append(open, o)
		}
	}
	turn, ok := pick(r, open)
	if !ok {
		return
	}
	path := fmt.Sprintf("/chores/%v/complete", turn["chore_id"])
	first := h.do(r, p, "POST", path, m{"assignment_id": turn["id"]}, either)
	second := h.do(r, h.me(r), "POST", path, m{"assignment_id": turn["id"]}, either)
	if first.ok() && second.ok() {
		l.wrong("turn %v was finished twice", turn["id"])
	}
	if !l.loose && !first.ok() && first.status != 0 {
		l.wrong("the open turn %v cannot be finished: %s", turn["id"], first.short())
	}
})

var _ = register("chores", 4, "what the note says", func(h *home, r *rand.Rand) {
	// A part ticked for the turn on screen, thanks for one done before.
	p := h.me(r)
	var chores []struct {
		Chore    struct{ ID string }
		Pending  *struct{ ID string } `json:"pending_assignment"`
		Subtasks []struct{ ID string }
		Marks    []struct{ ID, By string }
	}
	_ = json.Unmarshal(h.l.get(p.node, p, "/chores/current?include=plan&group_id="+h.id, nil).body, &chores)
	c, ok := pick(r, chores)
	if !ok {
		return
	}
	if part, ok := pick(r, c.Subtasks); ok && c.Pending != nil && chance(r, 50) {
		h.do(r, p, "PATCH", "/chores/subtasks/"+part.ID+"?assignment_id="+c.Pending.ID+"&ticked_at="+h.l.w.now().Add(-time.Duration(r.Intn(90))*time.Minute).UTC().Format(time.RFC3339),
			m{"completed": chance(r, 80)}, either)
	}
	if done, ok := pick(r, c.Marks); ok {
		path := "/chores/" + c.Chore.ID + "/turns/" + done.ID + "/thanks"
		h.do(r, p, "PUT", path, nil, either)
		if chance(r, 25) {
			h.do(r, p, "DELETE", path, nil, either)
		}
	}
})

var _ = register("chores", 3, "a chore is changed", func(h *home, r *rand.Rand) {
	t := h.one(r, "chore")
	if t == nil {
		return
	}
	p := h.me(r)
	switch r.Intn(7) {
	case 6:
		h.do(r, p, "POST", "/chores/"+t.id+"/offer", []m{
			{"kind": "put_away", "yes": true},
			{"kind": "mine", "yes": true},
			{"kind": "rhythm", "every_days": 14, "yes": true},
			{"kind": "weekday", "weekday": "tuesday", "yes": true},
			{"kind": "rhythm", "every_days": 14, "yes": false},
		}[r.Intn(5)], either)
		h.settled() // put away, an area of the cleaning plan is out of it
	case 0:
		h.drop(r, p, t, "/chores/"+t.id)
	case 1, 2:
		name := h.l.name("cho")
		if h.do(r, p, "PATCH", "/chores/"+t.id, m{"name": name, "frequency": []string{"daily", "weekly"}[r.Intn(2)], "assignment_config": ids(h.some(r)), "is_active": chance(r, 75)}, works).ok() {
			t.say(m{"name": name})
		}
		h.settled()
	case 3:
		title := h.l.name("cho")
		h.add(h.do(r, p, "POST", "/chores/"+t.id+"/subtasks", m{"title": title}, works), "subtask", t.id, nil)
	case 4:
		if s := h.one(r, "subtask"); s != nil {
			h.do(r, p, "PATCH", "/chores/subtasks/"+s.id, m{"completed": chance(r, 70)}, works)
		}
	case 5:
		if l := h.one(r, "list"); l != nil {
			h.do(r, p, "POST", "/chores/"+t.id+"/add-supplies-to-list", m{"list_id": l.id}, either)
			if !h.l.loose {
				h.l.adoptQuietly()
			}
		}
	}
})

// ---------------------------------------------------------------------------
// Kitchen
// ---------------------------------------------------------------------------

var _ = register("kitchen", 5, "a recipe", func(h *home, r *rand.Rand) {
	title := h.l.name("rec")
	body := m{"group_id": h.id, "visibility": "household", "title": title, "servings": r.Intn(5) + 1,
		"ingredients": []m{{"name": h.l.name("rec"), "quantity": "2", "unit": "pcs"}, {"name": h.l.name("rec")}}, "steps": []m{{"description": h.l.name("rec")}}}
	h.add(h.do(r, h.me(r), "POST", "/recipes", body, works), "recipe", "", m{"title": title})
})

var _ = register("kitchen", 8, "a dinner", func(h *home, r *rand.Rand) {
	p := h.me(r)
	body := m{"group_id": h.id, "date": h.day(r.Intn(9) - 1), "slot": []string{"dinner", "dinner", "lunch"}[r.Intn(3)]}
	says := m{}
	t := h.one(r, "recipe")
	switch kind := r.Intn(5); {
	case t != nil && kind < 3:
		body["recipe_id"], body["servings"], says["recipe_id"] = t.id, r.Intn(6)+1, t.id
	case p.old:
		return
	case t != nil && kind == 3:
		body["kind"], body["recipe_id"], says["recipe_id"] = "leftovers", t.id, t.id
	default:
		body["kind"], body["note"] = "out", h.l.name("mea")
		says["note"] = body["note"]
	}
	if chance(r, 40) {
		body["cook_user_id"] = h.me(r).id
	}
	a := h.do(r, p, "POST", "/meal-plans", body, either)
	h.add(a, "meal", "", says)
	if !a.ok() && a.status != 0 && !h.l.loose && h.l.w.count("SELECT count(*) FROM meal_plans WHERE group_id = $1 AND date::date = $2::date AND slot = $3", h.id, body["date"], body["slot"]) == 0 {
		h.l.wrong("a dinner is refused though its place is free: %s", a.short())
	}
})

var _ = register("kitchen", 4, "a dinner is changed", func(h *home, r *rand.Rand) {
	t := h.one(r, "meal")
	if t == nil {
		return
	}
	p := h.me(r)
	switch r.Intn(4) {
	case 0:
		h.drop(r, p, t, "/meal-plans/"+t.id)
	case 1:
		h.do(r, p, "PATCH", "/meal-plans/"+t.id, m{"date": h.day(r.Intn(9)), "cook_user_id": h.me(r).id}, either)
	case 2:
		if rec := h.one(r, "recipe"); rec != nil && !p.old {
			if h.do(r, p, "PATCH", "/meal-plans/"+t.id, m{"kind": "recipe", "recipe_id": rec.id, "servings": 2}, works).ok() {
				t.say(m{"recipe_id": rec.id})
				delete(t.says, "note")
			}
		}
	case 3:
		if l := h.one(r, "list"); l != nil {
			h.do(r, p, "POST", "/meal-plans/generate-shopping-list", m{"group_id": h.id, "list_id": l.id, "from": h.day(0), "to": h.day(7)}, either)
			if !h.l.loose {
				h.l.adoptQuietly()
			}
		}
	}
})

var _ = register("kitchen", 5, "cooked", func(h *home, r *rand.Rand) {
	t := h.one(r, "recipe")
	if t == nil {
		return
	}
	p := h.me(r)
	if c := h.one(r, "cook"); c != nil && chance(r, 25) {
		h.do(r, p, "DELETE", "/recipes/"+c.in+"/cooks/"+c.id, nil, either)
		if !h.l.loose {
			h.l.adoptQuietly()
		}
		return
	}
	cook := id(r)
	body := m{"id": cook, "group_id": h.id, "servings": r.Intn(4) + 1}
	w := works
	if d := h.one(r, "meal"); d != nil && d.says["recipe_id"] == t.id && chance(r, 70) {
		body["meal_plan_id"], w = d.id, either
	}
	h.add(h.do(r, p, "POST", "/recipes/"+t.id+"/cooks", body, w), "cook", t.id, nil)
})

var _ = register("kitchen", 3, "a recipe is changed", func(h *home, r *rand.Rand) {
	t := h.one(r, "recipe")
	if t == nil {
		return
	}
	switch r.Intn(5) {
	case 0: // only whoever wrote it may; a dinner keeps its place
		t.cut = true
		if h.do(r, h.me(r), "DELETE", "/recipes/"+t.id, nil, either).ok() {
			t.gone = true
			if !h.l.loose {
				h.l.adoptQuietly()
			}
		}
	case 1, 2:
		title := h.l.name("rec")
		if h.do(r, h.me(r), "PATCH", "/recipes/"+t.id, m{"title": title}, either).ok() {
			t.say(m{"title": title})
		}
	case 3:
		if l := h.one(r, "list"); l != nil {
			h.do(r, h.me(r), "POST", "/recipes/"+t.id+"/add-to-list", m{"list_id": l.id, "servings": 3}, works)
			if !h.l.loose {
				h.l.adoptQuietly()
			}
		}
	case 4:
		if c := h.one(r, "collection"); c != nil {
			h.do(r, h.me(r), "POST", "/collections/"+c.id+"/recipes", m{"recipe_id": t.id}, either)
		} else {
			h.add(h.do(r, h.me(r), "POST", "/collections", m{"name": h.l.name("rec"), "group_id": h.id}, works), "collection", "", nil)
		}
	}
})

// ---------------------------------------------------------------------------
// The board, sections, calendars, connections
// ---------------------------------------------------------------------------

var _ = register("board", 5, "a note", func(h *home, r *rand.Rand) {
	words := h.l.name("not")
	body := m{"group_id": h.id, "content": words}
	if chance(r, 30) {
		body["remind_at"] = h.l.w.now().Add(time.Duration(1+r.Intn(60)) * time.Hour).UTC().Format(time.RFC3339)
	}
	h.add(h.do(r, h.me(r), "POST", "/pinwall/posts", body, works), "note", "", m{"content": words})
})

var _ = register("board", 4, "a note is changed", func(h *home, r *rand.Rand) {
	t := h.one(r, "note")
	if t == nil {
		return
	}
	p := h.me(r)
	switch r.Intn(4) {
	case 0:
		t.cut = true
		if h.do(r, p, "DELETE", "/pinwall/posts/"+t.id+"?group_id="+h.id, nil, either).ok() {
			t.gone = true
		}
	case 1:
		words := h.l.name("not")
		if h.do(r, p, "PUT", "/pinwall/posts/"+t.id, m{"group_id": h.id, "content": words}, either).ok() {
			t.say(m{"content": words})
		}
	default:
		h.do(r, p, "PUT", "/pinwall/posts/"+t.id+"/position", m{"group_id": h.id, "x": float64(r.Intn(900)), "y": float64(r.Intn(900))}, works)
	}
})

var _ = register("board", 4, "sections", func(h *home, r *rand.Rand) {
	p, g := h.me(r), "/groups/"+h.id+"/sections"
	t := h.one(r, "section")
	if t == nil || chance(r, 20) {
		name := h.l.name("sec")
		h.add(h.do(r, p, "POST", g, m{"name": name}, either), "section", "", m{"name": name})
		return
	}
	switch r.Intn(6) {
	case 0:
		h.do(r, p, "PUT", g+"/"+t.id+"/members", m{"user_ids": ids(h.some(r))}, works)
	case 1:
		h.do(r, p, "POST", g+"/"+t.id+"/members/me", nil, works)
	case 2:
		h.do(r, p, "DELETE", g+"/"+t.id+"/members/me", nil, works)
	case 3:
		if l := h.one(r, "list"); l != nil {
			h.do(r, p, "PUT", "/lists/"+l.id+"/section", m{"section_id": t.id}, works)
		}
	case 4:
		name := h.l.name("sec")
		if h.do(r, p, "PATCH", g+"/"+t.id, m{"name": name}, works).ok() {
			t.say(m{"name": name})
		}
	case 5:
		h.drop(r, p, t, g+"/"+t.id)
	}
})

var _ = register("board", 4, "a phone's calendar", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	device := "phone-" + p.id
	a := l.do(r, p, "POST", "/calendar/external/connections", m{"kind": "device", "name": "phone", "device_id": device}, either)
	conn := a.field("id")
	if conn == "" {
		return
	}
	at := l.w.now().Add(time.Duration(r.Intn(90)) * time.Hour).UTC().Truncate(time.Hour)
	title := l.name("cal")
	a = l.do(r, p, "PUT", "/calendar/external/connections/"+conn+"/device-sync", m{
		"calendars": []m{{"external_id": "own", "name": l.name("cal")}},
		"events":    []m{{"calendar_external_id": "own", "external_uid": "e1", "starts_at": at, "ends_at": at.Add(time.Hour), "all_day": false, "title": title, "source_private": false, "free": false}}}, works)
	var got struct{ Calendars []struct{ ID string } }
	_ = json.Unmarshal(a.body, &got)
	if len(got.Calendars) == 0 {
		return
	}
	how := []string{"busy", "details", "hidden"}[r.Intn(3)]
	shares := []m{}
	if how != "hidden" {
		shares = append(shares, m{"group_id": h.id, "visibility": how})
	}
	a = l.do(r, p, "PUT", "/calendar/external/calendars/"+got.Calendars[0].ID+"/shares", m{"shares": shares}, works)
	if !a.ok() || l.loose || len(h.members) < 2 {
		return
	}
	for _, o := range h.members {
		if o == p {
			continue
		}
		seen := l.get(o.node, o, "/calendar?include=external&group_id="+h.id+"&from="+h.day(-1)+"&to="+h.day(7), nil)
		if shows := strings.Contains(string(seen.body), title); shows != (how == "details") {
			l.wrong("%s shared a calendar as %q and %s reads its title: %v (%s)", p.name, how, o.name, shows, seen.short())
		}
		break
	}
})

var _ = register("board", 3, "a connection", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	scopes := []string{"lists:read", "chores:read", "calendar:read", "recipes:read", "finance:read", "pinwall:read", "notifications:read", "activity:read", "groups:read"}
	r.Shuffle(len(scopes), func(i, j int) { scopes[i], scopes[j] = scopes[j], scopes[i] })
	scopes = scopes[:1+r.Intn(4)]
	a := l.do(r, p, "POST", "/auth/integration-credentials", m{"name": l.name("con"), "group_ids": []string{h.id}, "scopes": scopes}, either)
	token := a.field("token")
	if token == "" || l.loose {
		return
	}
	con := &person{name: "a connection of " + p.name + " for " + strings.Join(scopes, " "), id: p.id, token: token, gone: true}
	for _, v := range h.views() {
		got := l.get(r.Intn(2), con, v.path, m2(h.id))
		if got.status >= 500 {
			l.wrong("%s reads %s: %s", con.name, v.path, got.short())
		}
		l.leaks(con.name, v.path, got, func(kind string) bool { return mayRead(scopes, kind) })
	}
})

func m2(group string) map[string]string { return map[string]string{"X-Mitlist-Group-ID": group} }

// mayRead says whether a connection may meet a name of that kind.
func mayRead(scopes []string, kind string) bool {
	has := func(s string) bool { return slices.Contains(scopes, s) }
	switch kind {
	case "exp":
		return has("finance:read")
	default:
		return true
	}
}

// leaks looks for names of kinds the reader may not meet.
func (l *life) leaks(who, path string, a answer, may func(kind string) bool) {
	s := string(a.body)
	for _, kind := range []string{"exp"} {
		if at := strings.Index(s, "z"+kind); at >= 0 && !may(kind) {
			l.wrong("%s reads in %s: %s", who, path, s[max(0, at-120):min(len(s), at+60)])
		}
	}
}

// ---------------------------------------------------------------------------
// Time
// ---------------------------------------------------------------------------

var jobNames = []string{"chore-scheduler", "chore-days", "recurring-expense", "chore-reminder", "weekly-summary", "pinwall-reminder", "list-reminder",
	"list-notification-digest", "activity-notification-digest", "member-stays", "member-claims", "guest-cleanup", "abandoned-households",
	"dead-row-prune", "product-events-prune", "attachment-cleanup", "billing-webhook-prune"}

var _ = register("time", 10, "time passes", func(h *home, r *rand.Rand) {
	l := h.l
	if l.loose {
		// Only the jobs: the clock stands still while people act.
		name := jobNames[r.Intn(len(jobNames))]
		n := r.Intn(2)
		l.mu.Unlock()
		l.w.job(n, name)
		l.mu.Lock()
		l.say("job %s on server %d", name, n)
		return
	}
	now := l.w.now()
	var to time.Time
	switch r.Intn(6) {
	case 0, 1, 2:
		to = now.Add(time.Duration(5+r.Intn(170)) * time.Minute)
	case 3: // just past the household's midnight
		day := now.In(h.zone)
		to = time.Date(day.Year(), day.Month(), day.Day()+1, 0, r.Intn(3), 0, 0, h.zone)
	case 4: // the morning
		day := now.In(h.zone)
		to = time.Date(day.Year(), day.Month(), day.Day()+1, 9, r.Intn(40), 0, 0, h.zone)
	case 5:
		to = now.Add(time.Duration(1+r.Intn(9)) * 24 * time.Hour)
	}
	l.nap(100 * time.Millisecond) // what was set going by the last change is written by then
	l.w.still()
	l.w.setClock(to)
	l.say("--- it is %s in %s", to.In(h.zone).Format("Mon 2006-01-02 15:04"), h.zone)
	l.runJobs(r)
})

// runJobs runs every job on one server, and then on the other, which must
// find nothing left to do.
func (l *life) runJobs(r *rand.Rand) {
	first := r.Intn(2)
	for _, name := range jobNames {
		l.w.job(first, name)
	}
	before := l.w.still()
	some := jobNames
	if !chance(r, 30) {
		some = []string{jobNames[r.Intn(len(jobNames))], "recurring-expense", "chore-scheduler", "member-stays", "activity-notification-digest"}
	}
	for _, name := range some {
		l.w.job(1-first, name)
		if after := l.w.still(); after != before {
			l.wrong("job %s, run again on the other server, changed %s", name, differ(before, after))
			before = after
		}
	}
	l.moved = true
	l.adopt()
	for _, f := range l.follow {
		f.resume()
	}
}
