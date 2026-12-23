package main

import (
	"strings"
	"testing"
)

// What people type into every name field: the server answers each with a
// saved row or a plain refusal, never a failure, and never saves a name that
// shows as nothing.
func TestEveryNameTakesWhatPeopleType(t *testing.T) {
	l := newLife(t, newAPIServer(t), 2)
	ann := l.people[0]
	list := idOf(t, l.send(ann, "POST", "/lists", "", map[string]any{"group_id": l.g, "name": "l", "type": "shopping"}), "list")
	type m = map[string]any
	expense := func(description, notes string) m {
		return m{"group_id": l.g, "payer_id": ann.id, "amount": 100, "currency": "EUR", "description": description, "notes": notes,
			"date": "2026-12-01T12:00:00Z", "split_mode": "equal", "splits": []m{{"user_id": ann.id}}}
	}
	for _, field := range []struct {
		what, method, path string
		mayBeEmpty         bool // the server takes these without a name
		body               func(string) m
	}{
		{"list", "POST", "/lists", false, func(s string) m { return m{"group_id": l.g, "name": s, "type": "shopping"} }},
		{"item", "POST", "/lists/" + list + "/items", false, func(s string) m { return m{"name": s} }},
		{"item note", "POST", "/lists/" + list + "/items", true, func(s string) m { return m{"name": "x", "note": s} }},
		{"item unit", "POST", "/lists/" + list + "/items", true, func(s string) m { return m{"name": "x", "unit": s} }},
		{"chore", "POST", "/chores", true, func(s string) m {
			return m{"group_id": l.g, "name": s, "frequency": "weekly", "rotation_type": "rotate", "assignment_type": "round_robin"}
		}},
		{"expense", "POST", "/expenses", true, func(s string) m { return expense(s, "") }},
		{"expense notes", "POST", "/expenses", true, func(s string) m { return expense("x", s) }},
		{"recipe", "POST", "/recipes", true, func(s string) m { return m{"group_id": l.g, "visibility": "household", "title": s} }},
		{"ingredient", "POST", "/recipes", true, func(s string) m {
			return m{"group_id": l.g, "visibility": "household", "title": "x", "ingredients": []m{{"raw_text": s}}, "steps": []m{{"description": s}}}
		}},
		{"note", "POST", "/pinwall/posts", true, func(s string) m { return m{"group_id": l.g, "content": s} }},
		{"section", "POST", "/groups/" + l.g + "/sections", false, func(s string) m { return m{"name": s} }},
		{"cookbook", "POST", "/collections", true, func(s string) m { return m{"group_id": l.g, "name": s} }},
		{"household", "PATCH", "/groups/" + l.g, false, func(s string) m { return m{"name": s} }},
		{"first name", "PATCH", "/auth/me", false, func(s string) m { return m{"first_name": s} }},
		{"eating out", "POST", "/meal-plans", true, func(s string) m {
			return m{"group_id": l.g, "date": "2027-01-05", "slot": "dinner", "kind": "out", "note": s}
		}},
	} {
		for kind, text := range map[string]string{
			"nul":           "a\x00b",
			"family":        strings.Repeat("👨‍👩‍👧‍👦", 10),
			"80 emoji":      strings.Repeat("🥕", 80),
			"100 umlauts":   strings.Repeat("ü", 100),
			"200 umlauts":   strings.Repeat("ü", 200),
			"arabic":        "حليب 2 لتر",
			"override":      "\u202eevil\u202c",
			"newlines":      "milk\n\n\neggs",
			"code":          "<script>alert(1)</script>'; DROP TABLE lists;--",
			"long":          strings.Repeat("a", 100000),
			"only spaces":   "   ",
			"only nbsp":     "\u00a0\u2003",
			"only zero":     "\u200b\u200d\ufeff",
			"only override": "\u202e\u2066",
		} {
			r := l.send(ann, field.method, field.path, "", field.body(text))
			if r.status >= 500 {
				t.Errorf("%s, %s: %d %s", field.what, kind, r.status, trunc(r.body))
			}
			only := strings.HasPrefix(kind, "only")
			if only && !field.mayBeEmpty && r.status < 300 {
				t.Errorf("%s, %s: saved as a blank", field.what, kind)
			}
		}
	}
}
