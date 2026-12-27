package storm

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/notifcopy"
)

// The first week of ordinary households, as it reaches the people in them:
// a couple, three flatmates, a family of five of whom two only read, and a
// house of fourteen live from the evening the first of them makes a list to
// the same evening a week later, against the whole server and every job. Each
// push and email is kept as it left the server, with its time on that
// person's clock and in their language.
//
// The week is written down in week_houses_test.go, hour by hour, so that it
// reads like one. What a person may at most get, and what must reach them, is
// in week_bar_test.go: the ceilings only go down.
//
//	MITLIST_STORM=1 TEST_DATABASE_URL=... go test ./internal/storm -run TestFirstWeek -count=1 -v
//
//	WEEK_OUT=/path  every person's week as a text file, and every email as HTML

// soul is someone in the week.
type soul struct {
	*person
	h      *household
	called string // their first name
	lang   string
	how    string // "phone", or "browser": no pushes reach them there
	mails  int
	seen   []heard
}

// heard is one thing that reached someone.
type heard struct {
	at          time.Time
	how         string // "push", "email", "inbox", "widget"
	kind        string // the notification's type, or the email's subject
	title, body string
	html        string
	data        map[string]string
}

// household is one of the week's homes.
type household struct {
	wk       *week
	kind     string
	name     string
	currency string
	id       string
	zone     *time.Location
	people   []*soul
	lists    map[string]string // name to id
	chores   map[string]string
	recipes  map[string]string
	items    map[string][]string // list name to the ids of its open lines
	day      time.Time           // the first day's midnight there
}

type week struct {
	t      *testing.T
	w      *world
	post   *postbox
	homes  []*household
	script []scene
	r      int // jobs run: the two servers take turns
}

type scene struct {
	at  time.Time
	run func()
}

// on plans something for "18:05" on a day of the week, the first being 0.
func (h *household) on(day int, clock string, run func()) {
	var hour, minute int
	if _, err := fmt.Sscanf(clock, "%d:%d", &hour, &minute); err != nil {
		h.wk.t.Fatal(err)
	}
	h.wk.script = append(h.wk.script, scene{h.moment(day, hour, minute), run})
}

func (h *household) moment(day, hour, minute int) time.Time {
	return time.Date(h.day.Year(), h.day.Month(), h.day.Day()+day, hour, minute, 0, 0, h.zone)
}

func (wk *week) home(kind, name, zone, currency string) *household {
	loc, err := time.LoadLocation(zone)
	if err != nil {
		wk.t.Fatal(err)
	}
	h := &household{wk: wk, kind: kind, name: name, currency: currency, zone: loc, day: time.Date(2027, time.March, 1, 0, 0, 0, 0, loc),
		lists: map[string]string{}, chores: map[string]string{}, recipes: map[string]string{}, items: map[string][]string{}}
	wk.homes = append(wk.homes, h)
	return h
}

func (h *household) soul(called, lang, how string) *soul {
	s := &soul{h: h, called: called, lang: lang, how: how, person: &person{name: called}}
	h.people = append(h.people, s)
	return s
}

// do is one request of a person's app, which must work.
func (s *soul) do(method, path string, body any) answer {
	s.h.wk.t.Helper()
	// A person's requests go over one connection, so to one server.
	n := s.h.wk.w.nodes[slices.Index(s.h.people, s)%2]
	head := map[string]string{}
	if method != "GET" {
		head["Idempotency-Key"] = uuid.NewString()
	}
	token, _ := s.tokens()
	a := send(n, token, method, path, head, body, 0)
	if a.status == 401 && s.refreshed(n, token) {
		token, _ = s.tokens()
		a = send(n, token, method, path, head, body, 0)
	}
	if !a.ok() {
		s.h.wk.t.Fatalf("%s: %s %s %v -> %s", s.called, method, path, body, a.short())
	}
	return a
}

// starts is a first launch: a guest, a home and a list, as the app makes
// them behind the first line typed.
func (s *soul) starts() {
	s.guests(nil)
	h := s.h
	h.id = s.do("POST", "/groups", m{"name": h.name, "currency": h.currency, "time_zone": h.zone.String()}).field("id")
	h.list(s, "Groceries", "shopping")
}

func (s *soul) guests(body m) {
	all := m{"language": s.lang, "time_zone": s.h.zone.String(), "first_name": s.called}
	for k, v := range body {
		all[k] = v
	}
	if !s.session(s.do("POST", "/auth/guest", all)) {
		s.h.wk.t.Fatalf("%s is no guest", s.called)
	}
	s.guest = true
	s.phone()
}

// phone registers the app's device, which happens at sign-in whether or not
// notifications were allowed.
func (s *soul) phone() {
	if s.how == "phone" {
		s.do("POST", "/auth/device-tokens", m{"token": "phone of " + s.called + " " + s.id, "platform": "android"})
	}
}

// signsUp makes an account with an address and the code mailed to it.
func (s *soul) signsUp() {
	s.email = strings.ToLower(s.called) + "." + s.h.kind + "@example.com"
	claim := s.do("POST", "/auth/register", m{"email": s.email, "password": password, "first_name": s.called, "last_name": ""}).field("claim")
	s.proves(claim)
	s.do("PATCH", "/auth/me", m{"language": s.lang, "time_zone": s.h.zone.String()})
}

// saves turns the guest into an account.
func (s *soul) saves() {
	s.email = strings.ToLower(s.called) + "." + s.h.kind + "@example.com"
	claim := s.do("POST", "/auth/guest/convert", m{"email": s.email, "password": password, "first_name": s.called, "last_name": ""}).field("claim")
	s.proves(claim)
}

// mailedCode is what an email's text part says after "the code is:".
var mailedCode = regexp.MustCompile(`: (\S+)\n`)

func (s *soul) proves(claim string) {
	letter := s.h.wk.post.mailTo(s.h.wk.t, s.email, 0)
	code := ""
	if found := mailedCode.FindStringSubmatch(letter.body); found != nil {
		code = found[1]
	}
	if !s.session(s.do("POST", "/auth/verify-email", m{"token": code, "claim": claim})) {
		s.h.wk.t.Fatalf("%s: the code %q proves nothing", s.called, code)
	}
	s.guest = false
	s.phone()
}

// joins opens an invite of by, as a guest unless they are someone already.
func (s *soul) joins(by *soul) {
	code := by.do("POST", "/groups/"+s.h.id+"/members", m{"role": "member"}).field("code")
	if s.id == "" {
		s.guests(m{})
	}
	s.do("POST", "/groups/join", m{"code": code})
}

func (h *household) list(by *soul, name, kind string) {
	h.lists[name] = by.do("POST", "/lists", m{"group_id": h.id, "name": name, "type": kind}).field("id")
}

// opens is someone looking at a list and nothing more.
func (s *soul) opens(list string) {
	s.do("GET", "/lists/"+s.h.lists[list]+"/items", nil)
	s.do("POST", "/lists/"+s.h.lists[list]+"/notifications/opened", nil)
}

// adds is one sitting: the things typed, and the app put away.
func (s *soul) adds(list string, things ...string) {
	s.opens(list)
	for _, name := range things {
		a := s.do("POST", "/lists/"+s.h.lists[list]+"/items", m{"name": name, "quantity": 1})
		s.h.items[list] = append(s.h.items[list], a.field("id"))
	}
	s.leaves()
}

// leaves is the app going to the background, which ends a sitting.
func (s *soul) leaves() {
	s.do("POST", "/notifications/flush", nil)
}

// shops ticks everything on a list and says what it cost.
func (s *soul) shops(list string, cents int64) {
	s.opens(list)
	for _, item := range s.h.items[list] {
		s.do("PATCH", "/lists/"+s.h.lists[list]+"/items/"+item, m{"checked": true})
	}
	s.h.items[list] = nil
	if cents > 0 {
		s.pays("Groceries", cents)
		return
	}
	s.leaves()
}

// pays adds an expense, shared by everyone or by those named.
func (s *soul) pays(what string, cents int64, with ...*soul) {
	if len(with) == 0 {
		with = s.h.living()
	}
	var splits []m
	for _, p := range with {
		splits = append(splits, m{"user_id": p.id})
	}
	s.do("POST", "/expenses", m{"group_id": s.h.id, "payer_id": s.id, "amount": cents, "description": what, "currency": s.h.currency,
		"date": s.h.wk.w.now().UTC().Format(time.RFC3339), "split_mode": "equal", "splits": splits})
	s.leaves()
}

func (h *household) living() (all []*soul) {
	for _, p := range h.people {
		if p.id != "" {
			all = append(all, p)
		}
	}
	return all
}

// settles pays someone back.
func (s *soul) settles(to *soul, cents int64) (payment string) {
	return s.do("POST", "/finance/settlements", m{"group_id": s.h.id, "from_user_id": s.id, "to_user_id": to.id, "amount": cents}).field("id")
}

func (s *soul) bill(what string, cents int64, due time.Time) {
	var splits []m
	for _, p := range s.h.living() {
		splits = append(splits, m{"user_id": p.id})
	}
	s.do("POST", "/recurring-expenses", m{"group_id": s.h.id, "payer_id": s.id, "amount": cents, "description": what, "currency": s.h.currency,
		"frequency": "monthly", "next_due": due.Format(time.RFC3339), "is_active": true, "split_mode": "equal", "split_inputs": splits})
}

// chore is what the app's form sends: a daily one is due from the next day on,
// a weekly one on its weekday.
func (s *soul) chore(name, frequency string, first time.Time, turns ...*soul) {
	days := []string{}
	if frequency == "weekly" {
		days = []string{strings.ToLower(first.Weekday().String())}
	}
	var who []string
	for _, p := range turns {
		who = append(who, p.id)
	}
	s.h.chores[name] = s.do("POST", "/chores", m{"group_id": s.h.id, "name": name, "rotation_type": "none", "frequency": frequency, "period_interval": 1,
		"period_config": days, "track_date_only": true, "rollover": true, "is_active": true, "supplies": []string{}, "assignment_type": "round-robin", "assignment_config": who}).field("id")
}

// plansCleaning makes a cleaning plan (plans/076) that swaps on a day of this
// week; the chore it is made from goes into it.
func (s *soul) plansCleaning(swaps time.Time, takes string, areas ...string) {
	var all []m
	for i, name := range areas {
		all = append(all, m{"id": uuid.NewString(), "name": name, "position": i})
	}
	var people []string
	for _, p := range s.h.people {
		people = append(people, p.id)
	}
	s.do("PUT", "/cleaning-plans/"+uuid.NewString(), m{"group_id": s.h.id, "every_weeks": 1, "share": false, "everyone": true, "people": people,
		"week_on": s.h.wk.w.now().In(s.h.zone).Format(time.DateOnly), "swaps_on": swaps.Format(time.DateOnly), "areas": all, "takes": []string{s.h.chores[takes]}})
}

// doesChores finishes the turns that are theirs and due by tonight.
func (s *soul) doesChores() (done int) {
	var current []struct {
		Chore   struct{ ID string } `json:"chore"`
		Pending []struct {
			ID      string    `json:"id"`
			UserID  string    `json:"user_id"`
			DueDate time.Time `json:"due_date"`
		} `json:"pending"`
	}
	a := s.do("GET", "/chores/current?group_id="+s.h.id, nil)
	found := map[string]map[string]any{}
	index(parse(a.body), found)
	_ = json.Unmarshal(a.body, &current)
	tonight := householdtime.Midnight(s.h.wk.w.now().In(s.h.zone), 1)
	for _, id := range sortedKeys(found) {
		turn := found[id]
		due, err := time.Parse(time.RFC3339, fmt.Sprint(turn["due_date"]))
		if turn["status"] == "pending" && turn["chore_id"] != nil && turn["user_id"] == s.id && err == nil && due.Before(tonight) {
			s.do("POST", fmt.Sprintf("/chores/%v/complete", turn["chore_id"]), m{"assignment_id": id})
			done++
		}
	}
	return done
}

func (s *soul) recipe(title string, needs ...string) {
	var ingredients []m
	for _, name := range needs {
		ingredients = append(ingredients, m{"name": name})
	}
	s.h.recipes[title] = s.do("POST", "/recipes", m{"group_id": s.h.id, "visibility": "household", "title": title, "servings": 2,
		"ingredients": ingredients, "steps": []m{{"description": "Cook it."}}}).field("id")
}

// plans puts dinners on days of the week.
func (s *soul) plans(dinners map[int]string) {
	for _, day := range slices.Sorted(func(yield func(int) bool) {
		for d := range dinners {
			if !yield(d) {
				return
			}
		}
	}) {
		s.do("POST", "/meal-plans", m{"group_id": s.h.id, "date": s.h.moment(day, 0, 0).Format("2006-01-02"), "slot": "dinner",
			"recipe_id": s.h.recipes[dinners[day]], "servings": 2})
	}
	s.leaves()
}

func (s *soul) pins(words string, remind time.Time) {
	body := m{"group_id": s.h.id, "content": words}
	if !remind.IsZero() {
		body["remind_at"] = remind.UTC().Format(time.RFC3339)
	}
	s.do("POST", "/pinwall/posts", body)
}

// ---------------------------------------------------------------------------
// The week goes by
// ---------------------------------------------------------------------------

// TestFirstWeek lives the week once and holds it to the bar.
func TestFirstWeek(t *testing.T) {
	post, settings := newPostbox(t)
	w := newWorld(t, settings...)
	post.w = w
	wk := &week{t: t, w: w, post: post}
	wk.couple()
	wk.flatmates()
	wk.family()
	wk.fourteen()

	sort.SliceStable(wk.script, func(i, j int) bool { return wk.script[i].at.Before(wk.script[j].at) })
	w.reset(wk.script[0].at.Add(-time.Hour))
	wk.passes(time.Date(2027, time.March, 8, 21, 0, 0, 0, time.UTC))
	wk.gather()
	wk.write()
	wk.hold()
}

// passes lets time go by until the end, in steps of five minutes by day and
// of a quarter of an hour in the dead of night: what is due happens, then the
// jobs that have a turn run.
func (wk *week) passes(end time.Time) {
	last := map[string]time.Time{}
	at := wk.script[0].at.Add(-10 * time.Minute).UTC().Truncate(5 * time.Minute)
	for next := 0; at.Before(end); {
		for next < len(wk.script) && !wk.script[next].at.After(at) {
			// Each at its own minute, not all at the end of the five.
			wk.w.setClock(wk.script[next].at)
			wk.script[next].run()
			wk.settle()
			next++
		}
		wk.w.setClock(at)
		for _, job := range []struct {
			name  string
			every time.Duration
			shift time.Duration
		}{
			{"list-notification-digest", 0, 0}, {"activity-notification-digest", 0, 0}, {"pinwall-reminder", 0, 0}, {"list-reminder", 0, 0},
			{"member-claims", 10 * time.Minute, 0}, {"chore-days", 15 * time.Minute, 0},
			{"recurring-expense", time.Hour, 0}, {"chore-reminder", time.Hour, 0}, {"weekly-summary", time.Hour, 0},
			{"member-stays", time.Hour, 5 * time.Minute}, {"onboarding-tips", time.Hour, 20 * time.Minute},
			{"chore-scheduler", 24 * time.Hour, 5 * time.Minute}, {"guest-cleanup", 24 * time.Hour, 195 * time.Minute},
			{"reengagement", 24 * time.Hour, 1000 * time.Minute},
		} {
			turn := at
			if job.every > 0 {
				turn = at.Add(-job.shift).Truncate(job.every)
			}
			if last[job.name].Equal(turn) {
				continue
			}
			if !last[job.name].IsZero() || job.every == 0 {
				wk.r++
				wk.w.job(wk.r%2, job.name)
			}
			last[job.name] = turn
		}
		wk.settle()
		step := 5 * time.Minute
		if hour := at.Hour(); hour >= 0 && hour < 5 {
			step = 15 * time.Minute
		}
		at = at.Add(step)
	}
}

// settle waits until what was just done has been told: pushes and mails leave
// a moment after the answer.
func (wk *week) settle() {
	for calm, before := 0, -1; calm < 2; time.Sleep(4 * time.Millisecond) {
		now := len(wk.post.all())
		if now == before {
			calm++
		} else {
			calm = 0
		}
		before = now
	}
}

// gather gives everyone what reached them.
func (wk *week) gather() {
	time.Sleep(300 * time.Millisecond)
	byPhone, byMail := map[string]*soul{}, map[string]*soul{}
	for _, h := range wk.homes {
		for _, s := range h.people {
			byPhone["phone of "+s.called+" "+s.id] = s
			if s.email != "" {
				byMail[s.email] = s
			}
		}
	}
	for _, one := range wk.post.all() {
		switch {
		case one.email:
			if s := byMail[one.to]; s != nil {
				s.seen = append(s.seen, heard{at: one.at, how: "email", kind: one.title, title: one.title, body: one.body, html: one.html, data: one.data})
			}
		default:
			s := byPhone[one.to]
			if s == nil {
				wk.t.Fatalf("a push to nobody: %+v", one)
			}
			how := "push"
			if one.title == "" && one.body == "" {
				how = "widget"
			}
			s.seen = append(s.seen, heard{at: one.at, how: how, kind: one.data["entity_type"], title: one.title, body: one.body, data: one.data})
		}
	}
	for _, h := range wk.homes {
		for _, s := range h.people {
			var inbox []struct {
				Type      string    `json:"type"`
				Title     string    `json:"title"`
				Body      string    `json:"body"`
				CreatedAt time.Time `json:"created_at"`
				Data      struct {
					Copy   *models.NotificationCopy `json:"copy"`
					Screen string                   `json:"screen"`
				} `json:"data"`
			}
			_ = json.Unmarshal(s.do("GET", "/notifications?limit=200", nil).body, &inbox)
			for _, one := range inbox {
				title, body := one.Title, one.Body
				if one.Data.Copy != nil {
					if local, words, ok := notifcopy.Render(s.lang, *one.Data.Copy); ok {
						title, body = local, words
					}
				}
				s.seen = append(s.seen, heard{at: one.CreatedAt, how: "inbox", kind: one.Type, title: title, body: body, data: map[string]string{"screen": one.Data.Screen}})
			}
			sort.SliceStable(s.seen, func(i, j int) bool { return s.seen[i].at.Before(s.seen[j].at) })
		}
	}
}

// count is how much of one sort reached someone, by day of the week.
func (s *soul) count(how string) (perDay [8]int, total int) {
	for _, one := range s.seen {
		if one.how == how {
			day := int(one.at.In(s.h.zone).Sub(s.h.day).Hours() / 24)
			perDay[min(max(day, 0), 7)]++
			total++
		}
	}
	return perDay, total
}

// write prints the week, and leaves it in WEEK_OUT for reading.
func (wk *week) write() {
	out := os.Getenv("WEEK_OUT")
	var table strings.Builder
	for _, h := range wk.homes {
		fmt.Fprintf(&table, "\n%s, %s (%s)\n", h.kind, h.name, h.zone)
		for _, s := range h.people {
			pushes, p := s.count("push")
			mails, e := s.count("email")
			_, i := s.count("inbox")
			_, wi := s.count("widget")
			fmt.Fprintf(&table, "  %-9s %s %-7s pushes %2d %v  emails %d %v  inbox %2d  widget refreshes %d\n", s.called, s.lang, s.how, p, pushes, e, mails, i, wi)
			if out == "" {
				continue
			}
			var story strings.Builder
			fmt.Fprintf(&story, "%s of %s (%s), %s, on a %s\n\n", s.called, h.name, h.kind, s.lang, s.how)
			for _, one := range s.seen {
				if one.how == "widget" {
					continue
				}
				fmt.Fprintf(&story, "%s  %-5s  %s\n                       %s\n", one.at.In(h.zone).Format("Mon 02 15:04"), one.how, one.title, strings.ReplaceAll(strings.TrimSpace(one.body), "\n", "\n                       "))
				if one.html != "" {
					file := fmt.Sprintf("%s-%s-%s.html", h.kind, s.called, one.at.UTC().Format("0215"))
					_ = os.WriteFile(filepath.Join(out, file), []byte(one.html), 0o600)
				}
			}
			_ = os.WriteFile(filepath.Join(out, h.kind+"-"+s.called+".txt"), []byte(story.String()), 0o600)
		}
	}
	if out != "" {
		_ = os.WriteFile(filepath.Join(out, "table.txt"), []byte(table.String()), 0o600)
	}
	wk.t.Log(table.String())
}
