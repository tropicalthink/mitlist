package storm

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
)

// ---------------------------------------------------------------------------
// The whole database, as one string
// ---------------------------------------------------------------------------

// what a request may leave behind without having changed anything.
var passing = map[string]string{
	"request_idempotency": "", "auth_sessions": "", "auth_login_limits": "", "auth_access_revocations": "", "storm_clock": "", "schema_migrations": "", "sse_event_retention": "",
	// how the server itself is doing (internal/watch, internal/people)
	"daily_counts": "", "gate_counts": "", "gate_states": "", "service_states": "", "outages": "", "numbers_sent": "",
	// a letter is worked on by itself, whenever it is due; who is owed one is said at once
	"letters":                 "'data','state','trouble','attempts','generation','code_at','due_at','lease','leased_until','done_at','judged'",
	"users":                   "'last_active_at','guest_last_seen_at'",
	"integration_credentials": "'last_used_at','last_used_ip','last_user_agent'",
}

func (w *world) digestSQL() string {
	var parts []string
	for _, table := range w.strings("SELECT tablename::text FROM pg_tables WHERE schemaname = 'public' ORDER BY 1") {
		skip, known := passing[table]
		if known && skip == "" {
			continue
		}
		row := "to_jsonb(t)"
		if skip != "" {
			row += " - ARRAY[" + skip + "]"
		}
		parts = append(parts, fmt.Sprintf("SELECT '%s=' || count(*) || ' ' || COALESCE(md5(string_agg(md5((%s)::text), '' ORDER BY md5((%s)::text))), '') FROM %s t", table, row, row, table))
	}
	return strings.Join(parts, " UNION ALL ")
}

// still waits until nothing changes any more (what goes on after an answer:
// notifications, digests) and answers the database's digest.
func (w *world) still() string {
	w.once.Do(func() {
		w.digest = w.digestSQL()
		// How a request ended may be written down just after its answer.
		w.owed = "SELECT 'a request' WHERE EXISTS (SELECT 1 FROM request_idempotency WHERE state = 'processing' AND created_at > 'epoch')"
		if len(w.strings("SELECT 'letters' WHERE to_regclass('public.letters') IS NOT NULL")) > 0 {
			w.owed += " UNION ALL SELECT 'a letter' WHERE EXISTS (SELECT 1 FROM letters WHERE state = 'waiting' AND kind IN ('push', 'moved_out', 'claim_told') AND due_at <= now() AND useful_until > now())"
		}
	})
	last := ""
	for try := 0; ; try++ {
		rows := w.strings(w.digest)
		slices.Sort(rows)
		now := strings.Join(rows, "\n")
		if now == last && len(w.strings(w.owed)) == 0 || try > 400 {
			return now
		}
		last = now
		time.Sleep(15 * time.Millisecond)
	}
}

func differ(a, b string) string {
	was := strings.Split(a, "\n")
	var out []string
	for i, line := range strings.Split(b, "\n") {
		if i < len(was) && was[i] != line {
			name, _, _ := strings.Cut(line, "=")
			from, to := strings.Fields(was[i]), strings.Fields(line)
			out = append(out, fmt.Sprintf("%s (%s to %s rows)", name, strings.TrimPrefix(from[0], name+"="), strings.TrimPrefix(to[0], name+"=")))
		}
	}
	return strings.Join(out, ", ")
}

// ---------------------------------------------------------------------------
// What must be true of the rows
// ---------------------------------------------------------------------------

const lives = "EXISTS (SELECT 1 FROM group_memberships m WHERE m.left_at IS NULL AND m.group_id = %s AND m.user_id = %s)"

var laws = []string{
	"SELECT 'the shares of expense ' || e.id || ' are ' || COALESCE(SUM(s.amount), 0) || ' of ' || e.base_amount FROM expenses e LEFT JOIN splits s ON s.expense_id = e.id GROUP BY e.id HAVING COALESCE(SUM(s.amount), 0) <> e.base_amount OR COUNT(s.id) = 0 OR MIN(s.amount) < 0 OR e.base_amount <= 0",
	"SELECT 'someone is twice in expense ' || s.expense_id FROM splits s GROUP BY s.expense_id, s.user_id HAVING COUNT(*) > 1",
	"SELECT 'a share outside its household ' || s.id FROM splits s JOIN expenses e ON e.id = s.expense_id WHERE s.group_id IS DISTINCT FROM e.group_id",
	"SELECT 'the payer share is not settled in ' || e.id FROM expenses e JOIN splits s ON s.expense_id = e.id WHERE s.is_settled <> (s.user_id = e.payer_id)",
	"SELECT 'an expense at home has a rate ' || e.id FROM expenses e JOIN groups g ON g.id = e.group_id WHERE e.currency = g.currency AND e.amount <> e.base_amount",
	"SELECT 'made twice: expense ' || description FROM expenses WHERE description NOT IN (SELECT description FROM recurring_expenses) GROUP BY description HAVING COUNT(*) > 1",
	"SELECT 'a repeating bill is charged twice: ' || description || ' ' || date FROM expenses GROUP BY group_id, description, date HAVING COUNT(*) > 1",
	"SELECT 'made twice: list ' || name FROM lists GROUP BY name HAVING COUNT(*) > 1",
	"SELECT 'made twice: chore ' || name FROM chores GROUP BY name HAVING COUNT(*) > 1",
	"SELECT 'made twice: note ' || content FROM pinwall_posts GROUP BY content HAVING COUNT(*) > 1",
	"SELECT 'made twice: dinner ' || note FROM meal_plans WHERE note IS NOT NULL GROUP BY note HAVING COUNT(*) > 1",
	"SELECT 'made twice: section ' || name FROM household_sections GROUP BY name HAVING COUNT(*) > 1",
	"SELECT 'someone lives there whose account is gone: ' || u.id FROM group_memberships m JOIN users u ON u.id = m.user_id WHERE m.left_at IS NULL AND u.deleted_at IS NOT NULL",
	"SELECT 'made twice: household ' || name FROM groups GROUP BY name HAVING COUNT(*) > 1",
	"SELECT 'made twice: subtask ' || title FROM chore_subtasks GROUP BY title HAVING COUNT(*) > 1",
	`SELECT 'money under a merged name ' || m.user_id FROM group_memberships m WHERE m.merged_into IS NOT NULL AND (
		EXISTS (SELECT 1 FROM expenses e WHERE e.group_id = m.group_id AND m.user_id IN (e.payer_id, e.created_by))
		OR EXISTS (SELECT 1 FROM splits s WHERE s.group_id = m.group_id AND s.user_id = m.user_id)
		OR EXISTS (SELECT 1 FROM settlements s WHERE s.group_id = m.group_id AND m.user_id IN (s.from_user_id, s.to_user_id, s.created_by))
		OR EXISTS (SELECT 1 FROM recurring_expenses r WHERE r.group_id = m.group_id AND (r.payer_id = m.user_id OR r.split_inputs::text LIKE '%' || m.user_id || '%')))`,
	// What the guest's own phone is saving in the very moment of the merge
	// keeps their name: hence the two seconds.
	`SELECT 'under a merged name ' || m.user_id || ': ' || x.what FROM group_memberships m, LATERAL (
		SELECT 'a line ' || i.name AS what FROM list_items i JOIN lists l ON l.id = i.list_id WHERE l.group_id = m.group_id AND m.user_id IN (i.added_by, i.claimed_by, i.checked_by) AND i.updated_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a turn ' || a.status || ' ' || c.name AS what FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE c.group_id = m.group_id AND m.user_id IN (a.user_id, a.handed_from)
			AND NOT EXISTS (SELECT 1 FROM chore_completions d WHERE d.assignment_id = a.id AND d.completed_at >= m.left_at - interval '2 seconds')
		UNION ALL SELECT 'a done chore ' || d.id::text AS what FROM chore_completions d WHERE d.group_id = m.group_id AND d.completed_by = m.user_id AND d.completed_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'thanks for ' || t.assignment_id::text AS what FROM chore_thanks t WHERE t.group_id = m.group_id AND t.user_id = m.user_id AND t.created_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a tick ' || s.title AS what FROM chore_subtasks s JOIN chores c ON c.id = s.chore_id WHERE c.group_id = m.group_id AND s.ticked_by = m.user_id AND s.updated_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a rotation ' || c.name AS what FROM chores c WHERE c.group_id = m.group_id AND c.assignment_config::text LIKE '%' || m.user_id || '%'
		UNION ALL SELECT 'a dinner ' || p.id::text AS what FROM meal_plans p WHERE p.group_id = m.group_id AND m.user_id IN (p.cook_user_id, p.created_by)
		UNION ALL SELECT 'a cook ' || k.id::text AS what FROM recipe_cooks k WHERE k.group_id = m.group_id AND k.user_id = m.user_id AND k.created_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a note ' || n.content AS what FROM pinwall_posts n WHERE n.group_id = m.group_id AND n.user_id = m.user_id AND n.created_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a recipe ' || r.title AS what FROM recipes r WHERE r.group_id = m.group_id AND r.user_id = m.user_id AND r.created_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a cookbook ' || b.name AS what FROM collections b WHERE b.group_id = m.group_id AND b.user_id = m.user_id AND b.created_at < m.left_at - interval '2 seconds'
		UNION ALL SELECT 'a section ' || h.name AS what FROM household_section_members s JOIN household_sections h ON h.id = s.section_id WHERE h.group_id = m.group_id AND s.user_id = m.user_id
		UNION ALL SELECT 'time away ' || w.starts_on::text AS what FROM member_away w WHERE w.group_id = m.group_id AND w.user_id = m.user_id) x
		WHERE m.merged_into IS NOT NULL`,
	"SELECT 'a payment to oneself ' || id FROM settlements WHERE from_user_id = to_user_id",
	"SELECT 'nobody lives in ' || g.id FROM groups g WHERE NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = g.id AND m.left_at IS NULL)" +
		// The last one's account was deleted, or their lost guest retired.
		" AND NOT EXISTS (SELECT 1 FROM group_memberships m JOIN users u ON u.id = m.user_id WHERE m.group_id = g.id AND u.deleted_at IS NOT NULL)",
	`SELECT 'money of someone who never lived there ' || x.u FROM (SELECT group_id g, payer_id u FROM expenses UNION SELECT group_id, user_id FROM splits UNION SELECT group_id, from_user_id FROM settlements UNION SELECT group_id, to_user_id FROM settlements) x
		WHERE NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = x.g AND m.user_id = x.u)`,
	// An area of the cleaning plan is given on by whoever reads it next, or
	// the job: home.plan holds that nobody ever sees it with them.
	"SELECT 'an open turn of someone who left: ' || c.name || ' ' || a.user_id FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE a.status = 'pending' AND c.plan_id IS NULL AND NOT " + fmt.Sprintf(lives, "c.group_id", "a.user_id"),
	"SELECT 'two open turns at one moment: ' || c.name || ' ' || a.due_date FROM chore_assignments a JOIN chores c ON c.id = a.chore_id WHERE a.status = 'pending' GROUP BY c.name, a.due_date HAVING COUNT(*) > 1",
	"SELECT 'a turn finished twice: ' || assignment_id FROM chore_completions GROUP BY assignment_id HAVING COUNT(*) > 1",
	"SELECT 'finished without a completion: ' || a.id FROM chore_assignments a WHERE a.status = 'completed' AND NOT EXISTS (SELECT 1 FROM chore_completions d WHERE d.assignment_id = a.id)",
	"SELECT 'thanks for a turn that is not done, or to oneself: ' || t.assignment_id FROM chore_thanks t WHERE NOT EXISTS (SELECT 1 FROM chore_completions d WHERE d.assignment_id = t.assignment_id AND d.group_id = t.group_id AND d.completed_by <> t.user_id)",
	"SELECT 'ended without saying what was ticked: ' || a.id FROM chore_assignments a WHERE a.status IN ('completed', 'skipped') AND a.ticks IS NULL",
	"SELECT 'an open turn has ended ticks: ' || a.id FROM chore_assignments a WHERE a.status = 'pending' AND a.ticks IS NOT NULL",
	"SELECT 'a tick from before its turn: ' || s.title FROM chore_subtasks s JOIN chore_assignments a ON a.chore_id = s.chore_id WHERE s.completed AND a.status IN ('completed', 'skipped') AND a.completed_at > s.updated_at + interval '2 seconds'",
	"SELECT 'a completion of an open turn: ' || a.id FROM chore_assignments a JOIN chore_completions d ON d.assignment_id = a.id WHERE a.status = 'pending'",
	"SELECT 'an open line claimed by someone who left: ' || i.name FROM list_items i JOIN lists l ON l.id = i.list_id WHERE i.claimed_by IS NOT NULL AND NOT i.checked AND i.deleted_at IS NULL AND NOT " + fmt.Sprintf(lives, "l.group_id", "i.claimed_by"),
	"SELECT 'a dinner to be cooked by someone who left: ' || p.id FROM meal_plans p WHERE p.date > now() AND p.cook_user_id IS NOT NULL AND NOT " + fmt.Sprintf(lives, "p.group_id", "p.cook_user_id"),
	"SELECT 'ticked at no time: ' || name FROM list_items WHERE checked <> (checked_at IS NOT NULL)",
	"SELECT 'a receipt on a line that is not ticked: ' || name FROM list_items WHERE NOT checked AND ticked_by_expense_id IS NOT NULL",
	"SELECT 'a calendar shared with a household its owner left: ' || c.name FROM external_calendar_shares s JOIN external_calendars c ON c.id = s.calendar_id WHERE NOT " + fmt.Sprintf(lives, "s.group_id", "c.user_id"),
	"SELECT 'an open claim about or by someone who left: ' || c.id FROM member_claims c WHERE c.ended_at IS NULL AND NOT (" + fmt.Sprintf(lives, "c.group_id", "c.guest_id") + " AND " + fmt.Sprintf(lives, "c.group_id", "c.claimer_id") + ")",
	"SELECT 'a line for a dinner of another household ' || i.id FROM list_items i JOIN lists l ON l.id = i.list_id JOIN meal_plans p ON p.id = i.for_meal_plan_id WHERE p.group_id <> l.group_id",
	"SELECT 'a line for a chore of another household ' || i.id FROM list_items i JOIN lists l ON l.id = i.list_id JOIN chores p ON p.id = i.for_chore_id WHERE p.group_id <> l.group_id",
	"SELECT 'a line charged in another household ' || i.id FROM list_items i JOIN lists l ON l.id = i.list_id JOIN expenses p ON p.id IN (i.generated_expense_id, i.ticked_by_expense_id) WHERE p.group_id <> l.group_id",
	"SELECT 'a list in a section of another household ' || l.id FROM lists l JOIN household_sections s ON s.id = l.section_id WHERE s.group_id <> l.group_id",
	`SELECT 'told after leaving: ' || n.type || ' ' || n.title || ': ' || n.body FROM notifications n JOIN group_memberships m ON m.group_id = n.group_id AND m.user_id = n.user_id
		WHERE m.left_at IS NOT NULL AND n.created_at > m.left_at + interval '1 minute' AND n.type NOT LIKE 'settlement%'`,
	"SELECT 'told about a household never lived in: ' || n.type FROM notifications n WHERE n.group_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM group_memberships m WHERE m.group_id = n.group_id AND m.user_id = n.user_id)",
	"SELECT 'an event that says nothing: ' || event_type FROM sse_events WHERE payload IS NULL",
	"SELECT 'a request is held as under way: ' || idempotency_key FROM request_idempotency WHERE state = 'processing' AND created_at > 'epoch'",
}

func (l *life) checkRows() {
	w := l.w
	for _, law := range laws {
		for _, line := range w.strings(law) {
			l.wrong("%s", line)
		}
	}
	for _, title := range w.strings("SELECT title FROM recipes GROUP BY title HAVING COUNT(*) > 1") {
		if !l.often[title] {
			l.wrong("made twice: recipe %s", title)
		}
	}
	for _, name := range w.strings("SELECT i.name FROM list_items i WHERE i.deleted_at IS NULL AND i.name LIKE 'zlin%' GROUP BY i.name HAVING COUNT(*) > 1") {
		if !l.often[name] {
			l.wrong("made twice: line %s", name)
		}
	}
}

// ---------------------------------------------------------------------------
// Money
// ---------------------------------------------------------------------------

type summary struct {
	Balances []struct {
		UserID string `json:"user_id"`
		Total  int64
	}
	Reimbursements []struct {
		From   string `json:"from_user_id"`
		To     string `json:"to_user_id"`
		Amount int64
	}
}

const netsSQL = `SELECT g::text, u::text, SUM(a)::bigint FROM (
	SELECT group_id g, payer_id u, base_amount a FROM expenses
	UNION ALL SELECT e.group_id, s.user_id, -s.amount FROM splits s JOIN expenses e ON e.id = s.expense_id
	UNION ALL SELECT group_id, from_user_id, amount FROM settlements WHERE status = 'confirmed'
	UNION ALL SELECT group_id, to_user_id, -amount FROM settlements WHERE status = 'confirmed') x GROUP BY 1, 2 HAVING SUM(a) <> 0 ORDER BY 1, 2`

// nets are everyone's balances, worked out here from the rows.
func (w *world) nets() map[string]map[string]int64 {
	rows, err := w.db.Query(context.Background(), netsSQL)
	if err != nil {
		w.t.Fatal(err)
	}
	out := map[string]map[string]int64{}
	var g, u string
	var n int64
	if _, err := pgx.ForEachRow(rows, []any{&g, &u, &n}, func() error {
		if out[g] == nil {
			out[g] = map[string]int64{}
		}
		out[g][u] = n
		return nil
	}); err != nil {
		w.t.Fatal(err)
	}
	return out
}

func (l *life) checkMoney(h *home, nets map[string]int64) {
	first := ""
	for i, p := range append(slices.Clone(h.members), h.past...) {
		a := l.get(i%2, p, "/finance/summary?group_id="+h.id, nil)
		var s summary
		if !a.ok() || json.Unmarshal(a.body, &s) != nil {
			l.wrong("%s cannot read the balances: %s", p.name, a.short())
			continue
		}
		left := map[string]int64{}
		var sum int64
		for _, b := range s.Balances {
			left[b.UserID] = b.Total
			sum += b.Total
		}
		if i >= len(h.members) {
			// Someone who left reads their own balance, no one else's.
			if left[p.id] != nets[p.id] {
				l.wrong("%s left with %d and reads %d: %s", p.name, nets[p.id], left[p.id], a.short())
			}
			a := l.get(i%2, p, "/expenses?limit=500&group_id="+h.id, nil)
			var all []struct {
				ID     string
				Payer  string `json:"payer_id"`
				Splits []struct {
					User string `json:"user_id"`
				}
			}
			_ = json.Unmarshal(a.body, &all)
			for _, e := range all {
				if e.Payer != p.id && !slices.ContainsFunc(e.Splits, func(s struct {
					User string `json:"user_id"`
				}) bool {
					return s.User == p.id
				}) {
					l.wrong("%s left and reads expense %s, which they are not in", p.name, e.ID)
				}
			}
			mine := l.w.count("SELECT count(*) FROM expenses e WHERE e.group_id = $1 AND (e.payer_id = $2 OR EXISTS (SELECT 1 FROM splits s WHERE s.expense_id = e.id AND s.user_id = $2))", h.id, p.id)
			if a.ok() && int64(len(all)) != min(mine, 500) {
				l.wrong("%s left and reads %d of the %d expenses they are in", p.name, len(all), mine)
			}
			continue
		}
		if sum != 0 {
			l.wrong("the balances %s reads add up to %d: %s", p.name, sum, a.short())
		}
		for _, u := range sortedKeys(nets) {
			if left[u] != nets[u] {
				l.wrong("%s reads that the balance of %s is %d, the rows say %d", p.name, u, left[u], nets[u])
			}
		}
		for _, r := range s.Reimbursements {
			left[r.From] += r.Amount
			left[r.To] -= r.Amount
			if r.Amount <= 0 {
				l.wrong("a payment of %d is suggested", r.Amount)
			}
		}
		for _, u := range sortedKeys(left) {
			if left[u] != 0 {
				l.wrong("after every suggested payment %s still has %d: %s", u, left[u], a.short())
			}
		}
		sort.Slice(s.Balances, func(i, j int) bool { return s.Balances[i].UserID < s.Balances[j].UserID })
		if view := fmt.Sprint(s.Balances); first == "" {
			first = view
		} else if view != first {
			l.wrong("two members read different balances: %s and %s", first, view)
		}
	}
}

// checkOften is what must hold after every single step.
func (l *life) checkOften() {
	now := map[string]string{}
	for g, n := range l.w.nets() {
		now[g] = fmt.Sprint(n)
	}
	if l.did != "money" && !l.moved && l.money != nil {
		for _, h := range l.homes {
			if !h.dead && l.money[h.id] != now[h.id] {
				l.wrong("money moved though nobody touched it: %s, then %s", l.money[h.id], now[h.id])
			}
		}
	}
	l.money, l.moved = now, false
	for _, f := range l.follow {
		f.check()
	}
}

// check is everything else, now and then and at the end.
func (l *life) check() {
	l.w.still()
	l.checkRows()
	nets := l.w.nets()
	for _, h := range l.homes {
		if !h.dead {
			l.checkMoney(h, nets[h.id])
			l.checkReads(h)
		}
	}
}

// checkReads holds what people were told is saved against what a housemate
// reads on either server.
func (l *life) checkReads(h *home) {
	p, o := h.members[0], h.members[len(h.members)-1]
	var living []string
	seen := map[string]map[string]any{}
	for i, v := range h.views() {
		a := l.get(i%2, o, v.path, nil)
		if a.status == 404 && strings.HasPrefix(v.name, "lines of") && l.mix.crowd {
			continue
		}
		if !a.ok() {
			l.wrong("%s cannot read %s: %s", o.name, v.path, a.short())
			continue
		}
		if v.name == "members" {
			for _, one := range parse(a.body).([]any) {
				living = append(living, fmt.Sprint(one.(map[string]any)["user_id"]))
			}
			want := ids(h.members)
			slices.Sort(want)
			slices.Sort(living)
			if !slices.Equal(want, living) {
				l.wrong("%s reads that %v live there, not %v", o.name, living, want)
			}
		}
		if v.name == "feed" || v.name == "calendar" || v.name == "claims" || v.name == "turns" {
			continue
		}
		index(parse(a.body), seen)
	}
	for _, t := range h.things {
		read := seen[t.id]
		switch {
		case t.kind == "subtask" || t.kind == "collection" || t.kind == "cook" || t.kind == "photo" || t.kind == "template" || t.filed:
		case t.kind == "payment" && !t.gone && read == nil:
			l.wrong("payment %s was saved and %s does not see it", t.id, o.name)
		case t.kind == "meal" && read == nil && !t.gone: // may lie outside the days read
		case t.gone && read != nil:
			l.wrong("%s %s is gone and %s still reads it: %v", t.kind, t.id, o.name, read)
		case !t.gone && read == nil:
			there := slices.ContainsFunc(l.w.strings("SELECT there.id FROM ("+kinds[t.kind]+") AS there(id, is_in)", h.id), func(id string) bool { return id == t.id })
			l.wrong("%s %s was saved by %s's household and %s does not see it (in the database: %v)", t.kind, t.id, p.name, o.name, there)
		case !t.gone && read != nil:
			for _, k := range sortedKeys(t.says) {
				if link, ok := t.says[k].(string); ok && read[k] == nil && strings.HasPrefix(k, "for_") {
					if o := h.find(link); o == nil || o.gone {
						continue // the dinner or chore it was for is gone
					}
				}
				if !same(t.says[k], read[k]) {
					l.wrong("%s %s: %s was saved as %v and reads %v", t.kind, t.id, k, t.says[k], read[k])
				}
			}
		}
	}
}

// ---------------------------------------------------------------------------
// Following only the live events
// ---------------------------------------------------------------------------

// follower is an app that reads each page once and then again only when a
// live event says so.
type follower struct {
	l      *life
	p      *person
	h      *home
	node   int
	kept   map[string]string
	stop   context.CancelFunc
	mu     sync.Mutex
	events []string
	last   int64
	ended  bool
}

func (l *life) startFollowing() {
	h := l.homes[0]
	for i, p := range []*person{h.members[0], h.members[len(h.members)-1]} {
		f := &follower{l: l, p: p, h: h, node: i, kept: map[string]string{}}
		f.connect()
		l.follow = append(l.follow, f)
		if len(h.members) == 1 {
			break
		}
	}
}

func (f *follower) connect() {
	ctx, cancel := context.WithCancel(context.Background())
	f.stop = cancel
	req, _ := http.NewRequestWithContext(ctx, "GET", f.l.w.nodes[f.node].base+"/api/v1/events?presence=delta&group_id="+f.h.id, nil)
	token, _ := f.p.tokens()
	req.Header.Set("Authorization", "Bearer "+token)
	res, err := http.DefaultClient.Do(req)
	if err != nil || res.StatusCode != 200 {
		f.l.wrong("%s cannot follow the live events: %v %v", f.p.name, res, err)
		cancel()
		return
	}
	go func() {
		defer res.Body.Close()
		lines := bufio.NewScanner(res.Body)
		lines.Buffer(nil, 1<<20)
		var id int64
		for lines.Scan() {
			line := lines.Text()
			if v, ok := strings.CutPrefix(line, "id: "); ok {
				id, _ = strconv.ParseInt(v, 10, 64)
			}
			if line == "" { // the frame is whole
				f.mu.Lock()
				f.last = max(f.last, id)
				f.mu.Unlock()
			}
			if v, ok := strings.CutPrefix(line, "data: "); ok {
				var e struct{ Type string }
				_ = json.Unmarshal([]byte(v), &e)
				f.mu.Lock()
				f.events = append(f.events, e.Type)
				f.mu.Unlock()
			}
		}
		f.mu.Lock()
		f.ended = true
		f.mu.Unlock()
	}()
}

// resume is the app coming back to the front after a while: it reads
// everything anew.
func (f *follower) resume() { f.kept = map[string]string{} }

func (f *follower) check() {
	l, h := f.l, f.h
	if f.stop == nil {
		return
	}
	if h.dead || !h.lives(f.p) || f.p.gone {
		for try := 0; ; try++ {
			f.mu.Lock()
			ended := f.ended
			f.mu.Unlock()
			if ended {
				break
			}
			if try > 300 {
				l.wrong("%s does not live there any more and still hears its live events", f.p.name)
				break
			}
			l.nap(10 * time.Millisecond)
		}
		f.stop()
		f.stop = nil
		return
	}
	l.w.still()
	head := l.w.count("SELECT COALESCE(max(id), 0) FROM sse_events WHERE group_id = $1", h.id)
	var events []string
	for try := 0; ; try++ {
		f.mu.Lock()
		if f.last >= head || f.ended || try > 500 {
			events, f.events = f.events, nil
			if f.ended {
				l.wrong("the live events of %s ended", f.p.name)
				f.stop()
				f.stop = nil
			} else if f.last < head {
				l.wrong("event %d never reached %s on server %d", head, f.p.name, f.node)
			}
			f.mu.Unlock()
			break
		}
		f.mu.Unlock()
		l.nap(10 * time.Millisecond)
	}
	for i, v := range h.views() {
		if v.name == "claims" {
			continue // a guest who came back ends one just by reading
		}
		a := l.get((f.node+i)%2, f.p, v.path, nil)
		if !a.ok() {
			l.wrong("%s cannot read %s: %s", f.p.name, v.path, a.short())
			continue
		}
		now := calmly(a.body)
		if v.name == "recipes" {
			now = calmly(onlyOf(h.id, a.body)) // their own of other households come along
		}
		was, ok := f.kept[v.name]
		for try := 0; try < 300 && ok && was != now && !slices.ContainsFunc(events, v.on); try++ {
			// On a very busy machine an event is stored a moment later.
			l.nap(10 * time.Millisecond)
			f.mu.Lock()
			events, f.events = append(events, f.events...), nil
			f.mu.Unlock()
		}
		if ok && was != now && !slices.ContainsFunc(events, v.on) {
			stored := l.w.strings("SELECT id::text || ' ' || event_type FROM sse_events WHERE group_id::text = '" + h.id + "' ORDER BY id DESC LIMIT 4")
			l.wrong("%s changed and no event told %s (heard %v, up to %d; stored last %v): %s", strings.Fields(v.name)[0], f.p.name, events, f.last, stored, change(was, now))
		}
		f.kept[v.name] = now
	}
}

// onlyOf keeps the rows of one household: what someone keeps for themselves,
// or has elsewhere, is news to nobody.
func onlyOf(household string, raw []byte) []byte {
	var rows []map[string]any
	if json.Unmarshal(raw, &rows) != nil {
		return raw
	}
	rows = slices.DeleteFunc(rows, func(row map[string]any) bool { return row["group_id"] != household })
	kept, _ := json.Marshal(rows)
	return kept
}

var signed = regexp.MustCompile(`\?exp=.*$`)

// calmly is an answer without what changes by itself as time goes by.
func calmly(raw []byte) string {
	v := parse(raw)
	var walk func(any)
	walk = func(v any) {
		switch v := v.(type) {
		case []any:
			for _, e := range v {
				walk(e)
			}
		case map[string]any:
			for _, k := range []string{"last_seen_at", "can_remove", "can_ask_moved_out", "ask_quiet_until", "claimable"} {
				delete(v, k)
			}
			for k, e := range v {
				// The address of a photo is signed anew on each read.
				if s, ok := e.(string); ok {
					v[k] = signed.ReplaceAllString(s, "")
				}
				walk(e)
			}
		}
	}
	walk(v)
	var b bytes.Buffer
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false)
	_ = enc.Encode(v)
	return b.String()
}

func change(a, b string) string {
	i := 0
	for i < len(a) && i < len(b) && a[i] == b[i] {
		i++
	}
	cut := func(s string) string { return s[max(0, min(i-90, len(s))):min(len(s), i+130)] }
	return cut(a) + "  ==>  " + cut(b)
}
