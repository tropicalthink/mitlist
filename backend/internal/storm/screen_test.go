package storm

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

// screen is a list open on a phone: read once, and from then on written down
// from what the live events say of it (contracts/live). It asks again only
// when one says nothing.
type screen struct {
	l          *life
	p          *phone
	node       int
	home, list string
	stop       context.CancelFunc

	mu    sync.Mutex
	lines map[string]liveLine
	went  map[string]string // when a line went, "" when nothing is left of it
	last  int64
	asked int
	ended bool
	fault string
}

type liveLine struct {
	ID        string    `json:"id"`
	ListID    string    `json:"list_id"`
	Name      string    `json:"name"`
	Position  int       `json:"position"`
	UpdatedAt time.Time `json:"updated_at"`
	Tag       int64     `json:"tag"`
}

func (l *life) open(p *phone, node int, home, list string) *screen {
	ctx, cancel := context.WithCancel(context.Background())
	s := &screen{l: l, p: p, node: node, home: home, list: list, stop: cancel, went: map[string]string{}}
	req, _ := http.NewRequestWithContext(ctx, "GET", l.w.nodes[node].base+"/api/v1/events?presence=delta&group_id="+home, nil)
	token, _ := p.tokens()
	req.Header.Set("Authorization", "Bearer "+token)
	res, err := http.DefaultClient.Do(req)
	if err != nil || res.StatusCode != 200 {
		l.w.t.Fatalf("%s cannot follow the live events: %v %v", p.name, res, err)
	}
	s.read()
	go func() {
		defer res.Body.Close()
		frames := bufio.NewScanner(res.Body)
		frames.Buffer(nil, 4<<20)
		var id int64
		for frames.Scan() {
			line := frames.Text()
			if v, ok := strings.CutPrefix(line, "id: "); ok {
				id, _ = strconv.ParseInt(v, 10, 64)
			}
			if v, ok := strings.CutPrefix(line, "data: "); ok {
				s.hear([]byte(v))
			}
			if line == "" {
				s.mu.Lock()
				s.last = max(s.last, id)
				s.mu.Unlock()
			}
		}
		s.mu.Lock()
		s.ended = true
		s.mu.Unlock()
	}()
	return s
}

// read asks for the whole list.
func (s *screen) read() {
	token, _ := s.p.tokens()
	a := send(s.l.w.nodes[s.node], token, "GET", "/lists/"+s.list+"/items?limit=500", nil, nil, 0)
	var lines []liveLine
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := json.Unmarshal(a.body, &lines); err != nil || !a.ok() {
		if s.p.left.Load() == 0 {
			s.fault = "cannot read the list: " + a.short()
		}
		return
	}
	s.asked++
	s.lines = map[string]liveLine{}
	for _, line := range lines {
		s.lines[line.ID] = line
	}
}

func (s *screen) hear(raw []byte) {
	var e struct {
		Type     string
		Payload  map[string]string
		Contents *struct {
			Items []liveLine
			Gone  []struct {
				ID        string
				UpdatedAt *time.Time `json:"updated_at"`
			}
		}
	}
	if json.Unmarshal(raw, &e) != nil || !strings.HasPrefix(e.Type, "list:") || e.Payload["list_id"] != s.list {
		return
	}
	if e.Contents == nil {
		s.read()
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, gone := range e.Contents.Gone {
		have, there := s.lines[gone.ID]
		if there && gone.UpdatedAt != nil && have.UpdatedAt.After(*gone.UpdatedAt) {
			continue // put back since
		}
		delete(s.lines, gone.ID)
		s.went[gone.ID] = ""
		if gone.UpdatedAt != nil {
			s.went[gone.ID] = gone.UpdatedAt.Format(time.RFC3339Nano)
		}
	}
	for _, line := range e.Contents.Items {
		if line.ListID != s.list {
			s.fault = "a line of another list came with " + string(raw)
		}
		if have, there := s.lines[line.ID]; there && have.UpdatedAt.After(line.UpdatedAt) {
			continue
		}
		if at, _ := time.Parse(time.RFC3339Nano, s.went[line.ID]); !at.IsZero() && !line.UpdatedAt.After(at) {
			continue
		}
		s.lines[line.ID] = line
	}
}

// check compares what is on the screen with the list as it is, once every
// event has come.
func (s *screen) check() {
	l := s.l
	defer s.stop()
	out := s.p.left.Load() > 0
	head := l.w.count("SELECT COALESCE(max(id), 0) FROM sse_events WHERE group_id = $1", s.home)
	for try := 0; ; try++ {
		s.mu.Lock()
		done := s.last >= head && !out || s.ended
		s.mu.Unlock()
		if done {
			break
		}
		if try > 500 {
			l.wrong("%s on server %d: event %d of %d is the last heard, out %v", s.p.name, s.node, s.last, head, out)
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	s.mu.Lock()
	seen, fault, ended, asked := s.lines, s.fault, s.ended, s.asked
	s.mu.Unlock()
	if fault != "" {
		l.wrong("%s on server %d: %s", s.p.name, s.node, fault)
	}
	if out {
		return
	}
	if ended {
		l.wrong("the live events of %s ended", s.p.name)
		return
	}
	s.read()
	for id, line := range s.lines {
		if have, ok := seen[id]; !ok {
			l.wrong("%s on server %d (asked %d times) does not see line %s (%s)", s.p.name, s.node, asked, id, line.Name)
		} else if have.Tag != line.Tag {
			l.wrong("%s on server %d (asked %d times) sees line %s as %v, it is %v", s.p.name, s.node, asked, id, have, line)
		}
	}
	var held int64
	for id, line := range seen {
		if _, ok := s.lines[id]; !ok {
			l.wrong("%s on server %d (asked %d times) still sees line %s (%s)", s.p.name, s.node, asked, id, line.Name)
		}
		held = (held + line.Tag) % (1 << 52)
	}
	token, _ := s.p.tokens()
	a := send(l.w.nodes[s.node], token, "GET", fmt.Sprintf("/lists/sync?group_id=%s&held=%s", s.home, strconv.FormatInt(held, 36)), nil, nil, 0)
	var synced struct {
		Lists []struct {
			Items *[]liveLine
		}
	}
	if err := json.Unmarshal(a.body, &synced); err != nil || len(synced.Lists) != 1 {
		l.wrong("%s cannot sync the lists: %s", s.p.name, a.short())
	} else if len(seen) > 0 && synced.Lists[0].Items != nil {
		l.wrong("%s holds the list as it is and is sent it again: %s", s.p.name, a.short())
	}
}
