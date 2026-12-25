package storm

import (
	"encoding/json"
	"math/rand"
	"net/url"
	"strings"
	"time"
)

// Steps through the quieter corners: photos, single shares, templates,
// cookbooks, what a household taught the app, links to recipes, widgets,
// notifications.

func init() {
	kinds["photo"] = "SELECT id::text, '' FROM attachments WHERE group_id = $1 AND status = 'ready'"
	kinds["template"] = "SELECT id::text, '' FROM chore_templates WHERE group_id = $1"
	laws = append(laws,
		`SELECT 'the household pays for ' || g.storage_used_bytes || ' and ' || g.storage_reserved_bytes || ' bytes, its files are ' || COALESCE(a.ready, 0) || ' and ' || COALESCE(a.pending, 0)
			FROM groups g LEFT JOIN (SELECT group_id, SUM(byte_size) FILTER (WHERE status = 'ready') ready, SUM(byte_size) FILTER (WHERE status = 'pending') pending FROM attachments GROUP BY 1) a ON a.group_id = g.id
			WHERE (g.storage_used_bytes, g.storage_reserved_bytes) <> (COALESCE(a.ready, 0), COALESCE(a.pending, 0))`,
		"SELECT 'a lesson counted twice: ' || raw_text FROM corrections WHERE raw_text LIKE 'zwor%' GROUP BY raw_text HAVING COUNT(*) > 1",
	)
}

var photo = []byte("\x89PNG\r\n\x1a\nnot much of a picture, but it has a beginning")

// photograph uploads one, as the app does.
func (h *home) photograph(r *rand.Rand, p *person) *thing {
	l := h.l
	a := h.do(r, p, "POST", "/attachments/upload-intent", m{"group_id": h.id, "purpose": "receipt", "filename": "a.png", "content_type": "image/png", "byte_size": len(photo)}, works)
	var intent struct {
		Attachment struct{ ID string }
		UploadURL  string `json:"upload_url"`
	}
	if !a.ok() || json.Unmarshal(a.body, &intent) != nil {
		return nil
	}
	at, err := url.Parse(intent.UploadURL)
	if err != nil {
		l.wrong("an upload goes to %q", intent.UploadURL)
		return nil
	}
	if chance(r, 90) {
		put := l.call(p.node, nil, "PUT", at.RequestURI(), map[string]string{"Content-Type": "image/png"}, photo, 0)
		if !put.ok() {
			l.wrong("a photo cannot be sent to %s: %s", at.Path, put.short())
			return nil
		}
	} else if chance(r, 50) {
		h.do(r, p, "DELETE", "/attachments/"+intent.Attachment.ID+"?group_id="+h.id, nil, either)
		return nil
	} else {
		return nil // the phone never got to it
	}
	done := h.do(r, p, "POST", "/attachments/"+intent.Attachment.ID+"/finalize", m{"group_id": h.id}, works)
	t := h.add(done, "photo", "", nil)
	if t != nil {
		t.cut = true // one that is on nothing is cleaned away after a while
	}
	return t
}

var _ = register("board", 4, "a photo", func(h *home, r *rand.Rand) {
	p := h.me(r)
	on, kind := "", []string{"expense", "item", "note"}[r.Intn(3)]
	t := h.one(r, kind)
	if t == nil {
		return
	}
	switch kind {
	case "expense":
		on = "/expenses/" + t.id + "/receipts"
	case "item":
		on = "/lists/items/" + t.id + "/photos"
	case "note":
		on = "/pinwall/posts/" + t.id + "/attachments"
	}
	pic := h.one(r, "photo")
	if pic == nil || chance(r, 60) {
		if pic = h.photograph(r, p); pic == nil {
			return
		}
	}
	if put := h.do(r, p, "POST", on, m{"group_id": h.id, "attachment_id": pic.id}, either); h.l.loose || put.status == 0 {
		return
	}
	if a := h.l.get(p.node, p, on+"?group_id="+h.id, nil); !a.ok() || !strings.Contains(string(a.body), pic.id) {
		h.l.wrong("%s does not see the photo just put on %s: %s", p.name, on, a.short())
	}
	for _, o := range h.l.people {
		if !h.lives(o) && !o.gone {
			if a := h.l.get(o.node, o, "/attachments/"+pic.id+"/url?group_id="+h.id, nil); a.ok() {
				h.l.wrong("%s, who does not live there, gets a photo: %s", o.name, a.short())
			}
			break
		}
	}
	switch r.Intn(4) {
	case 0:
		h.do(r, h.me(r), "DELETE", on+"/"+pic.id+"?group_id="+h.id, nil, either)
	case 1:
		pic.cut = true
		if h.do(r, h.me(r), "DELETE", "/attachments/"+pic.id+"?group_id="+h.id, nil, either).ok() {
			pic.gone = true
		}
	}
})

var _ = register("money", 4, "a share changes hands", func(h *home, r *rand.Rand) {
	t := h.one(r, "expense")
	if t == nil {
		return
	}
	p := h.me(r)
	a := h.l.get(p.node, p, "/expenses/"+t.id+"/splits", nil)
	var splits []struct {
		ID     string
		Amount int64
	}
	if !a.ok() || json.Unmarshal(a.body, &splits) != nil || len(splits) == 0 {
		return
	}
	s := splits[r.Intn(len(splits))]
	path := "/expenses/" + t.id + "/splits"
	switch r.Intn(6) {
	case 0:
		h.do(r, p, "DELETE", path+"/"+s.ID, nil, either)
	case 1:
		h.do(r, p, "POST", path, m{"user_id": h.me(r).id, "amount": 1 + r.Intn(50)}, either)
	case 2:
		h.do(r, p, "PATCH", path+"/"+s.ID, m{"amount": s.Amount}, either)
	default:
		h.do(r, p, "PATCH", path+"/"+s.ID, m{"user_id": h.me(r).id}, either)
	}
})

var _ = register("lists", 3, "less of something", func(h *home, r *rand.Rand) {
	t := h.one(r, "item")
	if t == nil || t.says["name"] == nil {
		return
	}
	p := h.me(r)
	if chance(r, 40) {
		h.do(r, p, "POST", "/lists/"+t.in+"/items/"+t.id+"/unclaim", nil, either)
		return
	}
	t.cut = true
	a := h.do(r, p, "POST", "/lists/"+t.in+"/items/remove", m{"name": t.says["name"], "amount": 1 + r.Intn(3), "unit": t.says["unit"]}, either)
	delete(t.says, "quantity")
	if a.ok() && !h.l.loose {
		t.cut = false
		h.l.adoptQuietly()
	}
})

var _ = register("chores", 2, "steps of a chore", func(h *home, r *rand.Rand) {
	p := h.me(r)
	if t := h.one(r, "subtask"); t != nil {
		if chance(r, 50) {
			h.drop(r, p, t, "/chores/subtasks/"+t.id)
			return
		}
		var all []string
		for _, s := range h.in(r, "subtask", t.in) {
			all = append(all, s.id)
		}
		h.do(r, p, "PUT", "/chores/"+t.in+"/subtasks/reorder", m{"subtask_ids": all}, either)
	}
})

var _ = register("chores", 1, "a template", func(h *home, r *rand.Rand) {
	p, t := h.me(r), h.one(r, "template")
	name := h.l.name("tem")
	body := m{"group_id": h.id, "name": name, "rotation_type": "rotate", "frequency": "weekly", "period_interval": 1, "assignment_type": "round-robin"}
	switch {
	case t == nil || chance(r, 30):
		h.add(h.do(r, p, "POST", "/chore-templates", body, either), "template", "", nil)
	case chance(r, 50):
		h.do(r, p, "PATCH", "/chore-templates/"+t.id, m{"name": name}, either)
	default:
		t.cut = true
		if h.do(r, p, "DELETE", "/chore-templates/"+t.id, nil, either).ok() {
			t.gone = true
		}
	}
})

var _ = register("kitchen", 3, "a cookbook", func(h *home, r *rand.Rand) {
	p, t := h.me(r), h.one(r, "collection")
	if t == nil || chance(r, 20) {
		h.add(h.do(r, p, "POST", "/collections", m{"name": h.l.name("col"), "group_id": h.id}, works), "collection", "", nil)
		return
	}
	d := h.one(r, "recipe")
	path := "/collections/" + t.id
	switch r.Intn(5) {
	case 0:
		t.cut = true
		if h.do(r, p, "DELETE", path, nil, either).ok() {
			t.gone = true
		}
	case 1:
		h.do(r, p, "PATCH", path, m{"name": h.l.name("col")}, either)
	default:
		if d == nil {
			return
		}
		if h.do(r, p, "POST", path+"/recipes", m{"recipe_id": d.id}, either).ok() && chance(r, 40) {
			h.do(r, h.me(r), "DELETE", path+"/recipes/"+d.id, nil, either)
		}
	}
})

var _ = register("kitchen", 3, "a recipe goes round", func(h *home, r *rand.Rand) {
	l, p, d := h.l, h.me(r), h.one(r, "recipe")
	if d == nil {
		return
	}
	if li := h.one(r, "list"); li != nil && chance(r, 40) {
		if h.do(r, p, "POST", "/recipes/"+d.id+"/add-missing-to-list", m{"list_id": li.id}, either); !l.loose {
			l.adoptQuietly()
		}
		return
	}
	a := h.do(r, p, "POST", "/recipes/"+d.id+"/share-link", nil, either)
	token := a.field("token")
	if token == "" || l.loose {
		return
	}
	if seen := l.get(0, nil, "/shared-recipes/"+token, nil); !seen.ok() {
		l.wrong("a shared recipe cannot be opened: %s", seen.short())
	}
	if chance(r, 50) {
		// Saved into the household it came from, or another one.
		for _, title := range l.w.strings("SELECT title FROM recipes WHERE id = $1", d.id) {
			l.often[title] = true
		}
		to, _ := pick(r, l.homes)
		if to != nil && !to.dead && len(to.members) > 0 {
			to.do(r, to.me(r), "POST", "/shared-recipes/"+token+"/save", m{"group_id": to.id}, either)
			l.adoptQuietly()
		}
	}
	if chance(r, 50) && h.do(r, p, "DELETE", "/recipes/"+d.id+"/share-link", nil, either).ok() {
		if seen := l.get(1, nil, "/shared-recipes/"+token, nil); seen.status != 404 && seen.status != 410 {
			l.wrong("a recipe is still shared after its link was ended: %s", seen.short())
		}
	}
})

var _ = register("lists", 4, "a word is taught", func(h *home, r *rand.Rand) {
	l, p, g := h.l, h.me(r), "/groups/"+h.id+"/grocery"
	thing := func() m {
		n := h.l.name("wor")
		return m{"id": id(r), "name_en": n, "name_de": n, "category": "other"}
	}
	if chance(r, 40) {
		one := id(r)
		body := m{"events": []m{{"id": one, "canonical_item": thing(), "quantity": 1, "unit": "", "purchased_at": l.w.now().UTC().Format(time.RFC3339), "peers": []m{thing()}}}}
		h.do(r, p, "POST", g+"/purchases", body, works)
		return
	}
	lesson, item := id(r), thing()
	word := item["name_en"].(string)
	if li := h.one(r, "list"); li != nil && chance(r, 50) {
		h.add(h.do(r, p, "POST", "/lists/"+li.id+"/items", m{"name": word, "quantity": 1}, works), "item", li.id, m{"name": word, "checked": false})
	}
	if !h.do(r, p, "POST", g+"/corrections", m{"raw_text": word, "canonical_item_id": item["id"], "canonical_item": item, "lang": "en", "id": lesson}, works).ok() {
		return
	}
	if chance(r, 50) {
		h.do(r, h.me(r), "DELETE", g+"/corrections/"+lesson, nil, works)
	}
})

var _ = register("board", 3, "a widget", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	device := "phone-" + p.id[:8]
	// Not through the outbox: the app asks once, and a second time ends the first.
	a := l.call(r.Intn(2), p, "POST", "/auth/widget-credential", nil, m{"device_id": device}, 0)
	l.judge(p, "POST", "/auth/widget-credential", m{"device_id": device}, a, either)
	token := a.field("token")
	if token == "" || l.loose {
		return
	}
	wid := &person{name: "the widget of " + p.name, id: p.id, token: token, gone: true}
	snap := l.get(r.Intn(2), wid, "/widget/snapshot", nil)
	if !snap.ok() {
		l.wrong("%s gets %s", wid.name, snap.short())
		return
	}
	for _, o := range l.homes {
		if s := string(snap.body); !o.dead && o.lives(p) != strings.Contains(s, o.id) {
			l.wrong("%s: lives in %s: %v, shown: %v", wid.name, o.id, o.lives(p), !o.lives(p))
		}
	}
	// Ticked from the home screen, twice as a widget does it.
	if t := h.one(r, "item"); t != nil {
		on := chance(r, 70)
		head := map[string]string{"Idempotency-Key": id(r), "X-Mitlist-Group-ID": h.id}
		for range 2 {
			got := l.call(r.Intn(2), wid, "PATCH", "/lists/"+t.in+"/items/"+t.id, head, m{"checked": on}, 0)
			if !got.ok() {
				l.wrong("%s cannot tick %s: %s", wid.name, t.id, got.short())
			}
		}
		t.say(m{"checked": on})
	}
	for _, path := range []string{"/expenses?group_id=" + h.id, "/finance/summary?group_id=" + h.id, "/auth/me/export", "/auth/integration-credentials"} {
		if got := l.get(0, wid, path, nil); got.ok() {
			l.wrong("%s may read %s", wid.name, path)
		}
	}
	if chance(r, 40) && l.do(r, p, "DELETE", "/auth/widget-credential?device_id="+device, nil, either).ok() {
		if got := l.get(1, wid, "/widget/snapshot", nil); got.status != 401 {
			l.wrong("%s still works after it was ended: %s", wid.name, got.short())
		}
	}
})

var _ = register("board", 3, "the bell", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	a := l.get(p.node, p, "/notifications?limit=50", nil)
	found := map[string]map[string]any{}
	index(parse(a.body), found)
	switch some := sortedKeys(found); {
	case !a.ok():
		l.wrong("%s cannot read the bell: %s", p.name, a.short())
	case len(some) == 0:
	case chance(r, 30):
		l.do(r, p, "PATCH", "/notifications/read-all", nil, works)
		if got := l.get(1-p.node, p, "/notifications/unread-count", nil); !l.loose && !strings.Contains(string(got.body), ":0") {
			l.wrong("%s read everything, still unread: %s", p.name, got.short())
		}
	case chance(r, 50):
		l.do(r, p, "PATCH", "/notifications/"+some[r.Intn(len(some))]+"/read", nil, either)
	default:
		one := some[r.Intn(len(some))]
		// Somebody else's is nobody's business.
		if o := h.me(r); o != p {
			if got := l.do(r, o, "DELETE", "/notifications/"+one, nil, either); got.ok() && l.w.count("SELECT count(*) FROM notifications WHERE id = $1", one) == 0 {
				l.wrong("%s deleted a notification of %s", o.name, p.name)
			}
		}
		l.do(r, p, "DELETE", "/notifications/"+one, nil, either)
	}
})

// A request without a key is one of its own each time; the server still
// answers it as it should.
var _ = register("lists", 2, "something without a key", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	li := h.one(r, "list")
	if li == nil {
		return
	}
	body, says := h.line(r)
	says["checked"] = false
	a := l.call(p.node, p, "POST", "/lists/"+li.id+"/items", nil, body, 0)
	l.judge(p, "POST", "/lists/"+li.id+"/items", body, a, either)
	if !a.ok() && !l.loose {
		l.wrong("a line without a key: %s", a.short())
	}
	h.add(a, "item", li.id, says)
})

var _ = register("board", 2, "two switches at once", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	all := []string{"chore_due", "list_item_added", "expense_created", "meal_plan_changed", "weekly_digest", "pinwall_reminder", "push_enabled"}
	r.Shuffle(len(all), func(i, j int) { all[i], all[j] = all[j], all[i] })
	a, b := chance(r, 50), chance(r, 50)
	l.get(p.node, p, "/auth/me", nil) // renews the session
	token, _ := p.tokens()
	done := make(chan answer, 1)
	go func() {
		done <- send(l.w.nodes[0], token, "PATCH", "/notifications/preferences", nil, m{"group_id": h.id, all[0]: a}, 0)
	}()
	second := l.call(1, p, "PATCH", "/notifications/preferences", nil, m{"group_id": h.id, all[1]: b}, 0)
	first := <-done
	if l.loose {
		return
	}
	if !first.ok() || !second.ok() {
		l.wrong("%s cannot set what they are told: %s, %s", p.name, first.short(), second.short())
		return
	}
	var now m
	got := l.get(0, p, "/notifications/preferences?group_id="+h.id, nil)
	_ = json.Unmarshal(got.body, &now)
	if inner, ok := now["preferences"].(map[string]any); ok {
		now = inner
	}
	if now[all[0]] != a || now[all[1]] != b {
		l.wrong("%s set %s to %v and %s to %v at once, and reads %s", p.name, all[0], a, all[1], b, got.short())
	}
})

var _ = register("lists", 2, "odds and ends", func(h *home, r *rand.Rand) {
	l, p := h.l, h.me(r)
	switch r.Intn(6) {
	case 0:
		h.do(r, p, "DELETE", "/shopping/now?group_id="+h.id, nil, either)
	case 1:
		h.do(r, p, "POST", "/products", m{"group_id": h.id, "name": l.name("pro"), "unit": "kg", "min_stock": 1, "in_stock": 0}, either)
	case 2:
		h.do(r, p, "POST", "/shopping-locations", m{"group_id": h.id, "name": l.name("sho"), "sort_order": r.Intn(5)}, either)
	case 3:
		h.do(r, p, "POST", "/share-target/lists", m{"group_id": h.id, "text": l.name("shl") + "\n" + l.name("shl")}, either)
		l.adoptQuietly()
	case 4:
		l.do(r, p, "POST", "/auth/device-tokens", m{"token": "token-of-" + p.id, "platform": "android"}, either)
	case 5:
		if one, ok := pick(r, l.w.strings("SELECT id::text FROM external_calendars WHERE user_id = '"+p.id+"' ORDER BY 1")); ok {
			l.do(r, p, "PUT", "/calendar/external/overrides", m{"calendar_id": one, "external_uid": "e1", "visibility": []any{"hidden", "busy", "title", nil}[r.Intn(4)]}, either)
		}
	}
})
