package sse

import (
	"net"
	"strconv"
	"sync"
	"time"

	"github.com/mitlist-app/mitlist/internal/safego"
)

// writeBudget is how long a write to a stream may take. A half-open
// connection's stuck write fails after it, and the stream ends.
const writeBudget = 15 * time.Second

// Stream is one app's open connection, taken over from the HTTP server. Most
// of them say nothing most of the time, so all that one costs then is the
// connection and a goroutine that waits for the app to hang up: what is to be
// sent is kept until a goroutine made for it has written it.
type Stream struct {
	userID string
	// wants says which types of events it takes; nil is all of them.
	wants func(eventType string) bool

	mu      sync.Mutex
	conn    net.Conn
	chunked bool
	waiting [][]byte
	// writing: a goroutine is at it, or the stream has not opened yet.
	writing bool
	ended   bool
	// replayed holds the ids the replay sent, which may be told live as well.
	replayed map[string]struct{}
}

// NewStream makes userID's stream. It keeps what it hears until Open.
func NewStream(userID string, wants func(eventType string) bool) *Stream {
	return &Stream{userID: userID, wants: wants, writing: true}
}

// Open sends opening over conn, then everything heard since NewStream but
// the replayed events, then what comes. gone is called once the app has hung
// up or the stream has ended. chunked frames what is sent for HTTP/1.1.
func (s *Stream) Open(conn net.Conn, chunked bool, head, opening []byte, replayed map[string]struct{}, gone func()) {
	s.mu.Lock()
	s.conn, s.chunked, s.replayed = conn, chunked, replayed
	heard := s.waiting
	s.waiting = make([][]byte, 0, len(heard)+1)
	s.waiting = append(s.waiting, opening)
	for _, wire := range heard {
		if _, again := replayed[idOf(wire)]; !again {
			s.waiting = append(s.waiting, wire)
		}
	}
	s.mu.Unlock()
	safego.Go("write to a live stream", func() { s.write(head) })
	safego.Go("wait for a live stream to end", func() {
		s.wait()
		gone()
	})
}

// idOf reads a frame's id back, "" if it has none.
func idOf(wire []byte) string {
	const field = "id: "
	if len(wire) < len(field) || string(wire[:len(field)]) != field {
		return ""
	}
	for i, c := range wire {
		if c == '\n' {
			return string(wire[len(field):i])
		}
	}
	return ""
}

// wait returns when the app hangs up, or the connection is closed.
func (s *Stream) wait() {
	var one [1]byte
	for {
		if _, err := s.conn.Read(one[:]); err != nil {
			break
		}
	}
	s.mu.Lock()
	s.ended = true
	s.waiting = nil
	s.mu.Unlock()
	_ = s.conn.Close()
}

// Hear takes a frame the hub has for the household.
func (s *Stream) Hear(f *Frame) bool {
	s.mu.Lock()
	_, again := s.replayed[f.ID]
	s.mu.Unlock()
	wire := f.Wire
	if s.wants != nil {
		wire = f.Thin
	}
	if !again && (s.wants == nil || s.wants(f.Type)) && !s.Say(wire) {
		return false
	}
	// The household's own events say when this person stops being a member.
	// The stream sends that event, which moves their app off the household,
	// and ends there.
	if f.Type == "group:deleted" || f.Former != "" && f.Former == s.userID {
		s.End()
	}
	return true
}

// Say sends wire, frames as they go over the connection. False says that the
// app is too far behind.
func (s *Stream) Say(wire []byte) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.ended {
		return true
	}
	if len(s.waiting) >= streamBuffer {
		return false
	}
	s.waiting = append(s.waiting, wire)
	s.startLocked()
	return true
}

// End lets what waits go out and closes the connection.
func (s *Stream) End() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if !s.ended {
		s.ended = true
		s.startLocked()
	}
}

// Ended reports whether the stream takes nothing more.
func (s *Stream) Ended() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.ended
}

// ForgetReplay lets go of the replayed ids, once their events cannot still be
// on their way here.
func (s *Stream) ForgetReplay() {
	s.mu.Lock()
	s.replayed = nil
	s.mu.Unlock()
}

func (s *Stream) startLocked() {
	if s.writing {
		return
	}
	s.writing = true
	safego.Go("write to a live stream", func() { s.write(nil) })
}

// write sends what waits until nothing does, after head, which is not part
// of the body.
func (s *Stream) write(head []byte) {
	for {
		s.mu.Lock()
		out := s.waiting
		s.waiting = nil
		over := len(out) == 0
		ended := s.ended
		if over && !ended {
			s.writing = false
		}
		s.mu.Unlock()
		if over && !ended {
			return
		}
		if s.send(head, out, ended) != nil || ended {
			// Whoever waits for the app to hang up hears of it.
			_ = s.conn.Close()
			return
		}
		head = nil
	}
}

func (s *Stream) send(head []byte, frames [][]byte, last bool) error {
	size := 0
	for _, f := range frames {
		size += len(f)
	}
	parts := make(net.Buffers, 0, len(frames)+3)
	if s.chunked && size > 0 {
		head = append(strconv.AppendInt(head, int64(size), 16), "\r\n"...)
	}
	if len(head) > 0 {
		parts = append(parts, head)
	}
	parts = append(parts, frames...)
	if s.chunked && size > 0 {
		parts = append(parts, []byte("\r\n"))
	}
	if s.chunked && last {
		parts = append(parts, []byte("0\r\n\r\n"))
	}
	if err := s.conn.SetWriteDeadline(time.Now().Add(writeBudget)); err != nil {
		return err
	}
	_, err := parts.WriteTo(s.conn)
	return err
}
