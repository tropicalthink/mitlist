package storm

import (
	"encoding/json"
	"strings"
	"time"

	"github.com/mitlist-app/mitlist/internal/models"
)

// The bar the first week is held to: how much may reach a person at most, and
// what must. The ceilings only go down. When a change sends more, it is the
// change that has to say why it is worth somebody's phone.

// most is the ceiling for anyone in a kind of household.
type most struct {
	pushesADay, pushes int
	emails             int // the code of a sign-up among them
	inbox              int
}

var ceilings = map[string]most{
	"couple": {pushesADay: 4, pushes: 15, emails: 1, inbox: 15},
	// 5: the day of two bills, a payment, the list and their own turn.
	"flatmates": {pushesADay: 5, pushes: 14, emails: 2, inbox: 14},
	"family":    {pushesADay: 4, pushes: 15, emails: 1, inbox: 18},
	// Before the first bar a day in the house of fourteen was 5 to 8 pushes,
	// 35 to 42 a week.
	"fourteen": {pushesADay: 6, pushes: 28, emails: 0, inbox: 53},
}

// must is news someone would miss: words that are in its title, the way it
// came, and by when.
type must struct {
	home, who string
	how       string
	says      []string
	day       int // anyDay: whose turn comes first is not said
	from, by  string
}

const anyDay = -1

var musts = []must{
	// The one who sent the link hears that it worked, by name.
	{"couple", "Anna", "push", []string{"Ben", "Linden 4"}, 0, "18:50", "18:51"},
	{"flatmates", "Mia", "push", []string{"Tom", "Flat 3B"}, 0, "18:40", "18:41"},
	{"flatmates", "Mia", "push", []string{"Lea", "Flat 3B"}, 0, "21:15", "21:16"},
	{"family", "Carmen", "push", []string{"Rosa", "Casa Ruiz"}, 1, "10:30", "10:31"},
	{"fourteen", "Daan", "push", []string{"Emma", "Weesperhuis"}, 0, "18:04", "18:05"},
	{"fourteen", "Daan", "inbox", []string{"Jesse", "Weesperhuis"}, 0, "18:00", "20:00"},
	// Money says who paid how much, what for, and the reader's share.
	{"couple", "Anna", "push", []string{"Ben", "23,40", "Groceries", "11,70"}, 0, "19:25", "19:35"},
	{"flatmates", "Lea", "push", []string{"Mia", "2", "Internet", "Council tax", "59,3"}, 1, "08:40", "08:50"},
	{"couple", "Ben", "push", []string{"Miete", "980.00", "490.00"}, 5, "12:00", "12:05"},
	{"couple", "Anna", "push", []string{"Miete", "980,00", "490,00"}, 5, "12:00", "12:05"},
	// A payment and its answer.
	{"couple", "Anna", "push", []string{"Ben", "30,00"}, 4, "20:15", "20:16"},
	{"couple", "Ben", "push", []string{"Anna", "30.00"}, 4, "20:40", "20:41"},
	{"flatmates", "Lea", "push", []string{"Mia", "45,00", "nicht"}, 4, "20:45", "20:46"},
	// Dinner, with its day.
	{"couple", "Anna", "push", []string{"Ben", "Lasagne (Donnerstag)", "Curry (Samstag)"}, 2, "18:30", "18:40"},
	{"family", "Pablo", "push", []string{"Luis", "Tortilla", "Paella (domingo)"}, 1, "21:00", "21:10"},
	// What was added while they were elsewhere, by name; the midnight's in the
	// morning.
	{"couple", "Ben", "push", []string{"Anna", "Kaffee, Butter"}, 5, "10:30", "10:40"},
	{"flatmates", "Mia", "push", []string{"Lea", "Tofu, Nudeln"}, 2, "07:00", "07:05"},
	// Their own turn, on its morning; a reminder at its time; Monday's week.
	{"flatmates", "Lea", "push", []string{"Deine Aufgabe"}, anyDay, "09:00", "09:05"},
	{"couple", "Anna", "push", []string{"Deine Aufgabe", "Spülmaschine"}, anyDay, "09:00", "09:05"},
	// The morning of the swap, in one push with whatever else is theirs.
	{"flatmates", "Mia", "push", []string{"Yours from today:"}, 5, "09:00", "09:05"},
	{"flatmates", "Lea", "push", []string{"Ab heute bei dir:"}, 5, "09:00", "09:05"},
	{"couple", "Ben", "push", []string{"Klempner anrufen"}, 7, "08:30", "08:35"},
	{"family", "Carmen", "push", []string{"Casa Ruiz"}, 7, "09:00", "09:20"},
}

func (wk *week) hold() {
	for _, h := range wk.homes {
		top := ceilings[h.kind]
		for _, s := range h.people {
			perDay, pushes := s.count("push")
			_, emails := s.count("email")
			_, inbox := s.count("inbox")
			for day, n := range perDay {
				if n > top.pushesADay {
					wk.t.Errorf("%s (%s) got %d pushes on day %d, at most %d", s.called, h.kind, n, day, top.pushesADay)
				}
			}
			if pushes > top.pushes || emails > top.emails || inbox > top.inbox {
				wk.t.Errorf("%s (%s) got %d pushes, %d emails and %d inbox lines in the week, at most %d, %d and %d",
					s.called, h.kind, pushes, emails, inbox, top.pushes, top.emails, top.inbox)
			}
			for i, one := range s.seen {
				if one.how == "push" || one.how == "email" {
					wk.holdOne(s, i, one)
				}
			}
		}
	}
	for _, m := range musts {
		if !wk.arrived(m) {
			wk.t.Errorf("%s (%s) never got a %s that says %q on day %d between %s and %s", m.who, m.home, m.how, m.says, m.day, m.from, m.by)
		}
	}
}

// holdOne holds one push or email to what any of them must be.
func (wk *week) holdOne(s *soul, i int, one heard) {
	at := one.at.In(s.h.zone)
	where := s.called + " (" + s.h.kind + "), " + at.Format("Mon 15:04") + ", " + one.how + " " + one.title
	if one.how == "push" {
		if hour := at.Hour(); hour >= 22 || hour < 7 {
			wk.t.Errorf("%s: in the night", where)
		}
		if one.title == "" || one.body == "" || one.data["screen"] == "" || one.data["group_id"] != s.h.id {
			wk.t.Errorf("%s: %q, opening %q: says or opens nothing", where, one.body, one.data["screen"])
		}
	}
	var sent models.NotificationCopy
	_ = json.Unmarshal([]byte(one.data["copy"]), &sent)
	if sent.Params["actor_name"] == s.called {
		wk.t.Errorf("%s: about their own doing", where)
	}
	for _, before := range s.seen[:i] {
		// A chore that comes round every day may say so every day.
		if (before.how == "push" || before.how == "email") && before.title == one.title && before.body == one.body && one.at.Sub(before.at) < 20*time.Hour {
			wk.t.Errorf("%s: twice, the first at %s", where, before.at.In(s.h.zone).Format("Mon 15:04"))
		}
	}
}

func (wk *week) arrived(m must) bool {
	for _, h := range wk.homes {
		for _, s := range h.people {
			if h.kind != m.home || s.called != m.who {
				continue
			}
		next:
			for _, one := range s.seen {
				at := one.at.In(h.zone)
				if clock := at.Format("15:04"); one.how != m.how || clock < m.from || clock > m.by ||
					m.day != anyDay && at.Format(time.DateOnly) != h.moment(m.day, 12, 0).Format(time.DateOnly) {
					continue
				}
				for _, word := range m.says {
					if !strings.Contains(one.title+" "+one.body, word) {
						continue next
					}
				}
				return true
			}
		}
	}
	return false
}
