package main

import (
	"encoding/json"
	"maps"
	"net/http"
	"net/url"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync"
)

// The app of today as the crowd uses it: it asks what it wants to know at one
// moment in one request, with the marks of what it has, keeps the lists it
// read, and is told what changed on them (contracts/live). MITLIST_PEOPLE_APP=old
// is the one before: a request for each thing, and one for every news.
var oldApp = os.Getenv("MITLIST_PEOPLE_APP") == "old"

// phone is what an app keeps between two openings.
type phone struct {
	mu    sync.Mutex
	marks map[string]string           // by path
	lines map[string]map[string]int64 // the tags of each list's lines
}

type lineNow struct {
	ID     string `json:"id"`
	ListID string `json:"list_id"`
	Tag    int64  `json:"tag"`
}

func (a *phone) keep(lines ...lineNow) {
	a.mu.Lock()
	defer a.mu.Unlock()
	for _, l := range lines {
		if l.Tag == 0 {
			continue
		}
		if a.lines[l.ListID] == nil {
			a.lines[l.ListID] = map[string]int64{}
		}
		a.lines[l.ListID][l.ID] = l.Tag
	}
}

func (a *phone) drop(list, line string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	delete(a.lines[list], line)
}

// on is what the phone has of list.
func (a *phone) on(list string) []string {
	a.mu.Lock()
	defer a.mu.Unlock()
	return slices.Collect(maps.Keys(a.lines[list]))
}

// sync is the question for every list, saying what is here.
func (p *resident) sync() peopleRequest {
	p.app.mu.Lock()
	defer p.app.mu.Unlock()
	var held []string
	for _, lines := range p.app.lines {
		var sum int64
		for _, tag := range lines {
			sum = (sum + tag) & (1<<52 - 1)
		}
		held = append(held, strconv.FormatInt(sum, 36))
	}
	return peopleRequest{"GET /lists/sync", "/lists/sync?group_id=" + p.group + "&held=" + url.QueryEscape(strings.Join(held, ",")), nil}
}

// gather is all as one request.
func (p *resident) gather(all ...peopleRequest) peopleRequest {
	p.app.mu.Lock()
	defer p.app.mu.Unlock()
	reads := make([]map[string]string, len(all))
	for i, r := range all {
		reads[i] = map[string]string{"path": r.path}
		if mark := p.app.marks[r.path]; mark != "" {
			reads[i]["etag"] = mark
		}
	}
	return peopleRequest{"POST /reads", "/reads", map[string]any{"reads": reads}}
}

// read sends all as one request and keeps what comes back.
func (w *town) read(p *resident, all ...peopleRequest) {
	out := w.send(p, p.gather(all...))
	var got struct {
		Answers []struct {
			Status int             `json:"status"`
			ETag   string          `json:"etag"`
			Body   json.RawMessage `json:"body"`
		} `json:"answers"`
	}
	if json.Unmarshal(out, &got) != nil {
		return
	}
	for i, a := range got.Answers {
		if a.Status != http.StatusOK {
			if a.Status != http.StatusNotModified {
				w.note(all[i].name, 0, strconv.Itoa(a.Status))
			}
			continue
		}
		switch {
		case strings.HasPrefix(all[i].path, "/lists/sync"):
			var now struct {
				Lists []struct {
					ID    string    `json:"id"`
					Items []lineNow `json:"items"`
				} `json:"lists"`
			}
			_ = json.Unmarshal(a.Body, &now)
			for _, l := range now.Lists {
				if l.Items != nil {
					p.app.mu.Lock()
					p.app.lines[l.ID] = map[string]int64{}
					p.app.mu.Unlock()
					p.app.keep(l.Items...)
				}
			}
		default:
			p.app.mu.Lock()
			p.app.marks[all[i].path] = a.ETag
			p.app.mu.Unlock()
			if strings.HasPrefix(all[i].name, "GET /lists/{id}/items") {
				var lines []lineNow
				_ = json.Unmarshal(a.Body, &lines)
				p.app.keep(lines...)
			}
		}
	}
}

// moments are what the app asks when it opens, each in one request, in the
// order it asks (counted by frontend/test/flows/opening_requests_test.dart).
func (p *resident) moments() [][]peopleRequest {
	first, then := p.opening()
	by := map[string]peopleRequest{}
	for _, r := range slices.Concat(first, then) {
		by[strings.TrimPrefix(r.name, "GET ")] = r
	}
	pick := func(names ...string) (out []peopleRequest) {
		for _, name := range names {
			out = append(out, by[name])
		}
		return out
	}
	return [][]peopleRequest{
		pick("/auth/me", "/groups"),
		append(pick("/groups/{groupID}/grocery/graph", "/groups/{id}/home"), p.sync()),
		pick("/notifications/unread-count", "/finance/settlements", "/groups/{id}/members", "/groups/{id}/claims", "/activity"),
		pick("/recurring-expenses"),
		pick("/chores/current", "/billing/status", "/expenses", "/finance/summary"),
	}
}

func (w *town) openGathered(p *resident) {
	_, then := p.opening()
	var wg sync.WaitGroup
	defer wg.Wait()
	for _, r := range then {
		if r.path == "/oauth/providers" || r.path == "/widget/snapshot" {
			wg.Go(func() { w.send(p, r) })
		}
	}
	for i, moment := range p.moments() {
		if i < 2 {
			w.read(p, moment...)
			continue
		}
		wg.Go(func() { w.read(p, moment...) })
	}
}

// told takes over what an event says changed; false when it does not say.
func (p *resident) told(listID string, contents json.RawMessage) bool {
	if oldApp || len(contents) == 0 {
		return false
	}
	var now struct {
		Items []lineNow `json:"items"`
		Gone  []struct {
			ID string `json:"id"`
		} `json:"gone"`
	}
	if json.Unmarshal(contents, &now) != nil {
		return false
	}
	p.app.keep(now.Items...)
	for _, g := range now.Gone {
		p.app.drop(listID, g.ID)
	}
	return true
}
