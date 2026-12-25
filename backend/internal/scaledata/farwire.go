package scaledata

import (
	"net"
	"sync"
	"time"
)

// Wire is a network between a server and its Postgres that takes time: every
// byte arrives Delay later, each way, however many are on the way. It counts
// what a request costs on it: a flight is a message sent to Postgres and the
// wait for its answer, and a flight that starts after another one's answer
// came in is one round trip further along.
type Wire struct {
	ln     net.Listener
	target string
	Delay  time.Duration

	mu    sync.Mutex
	conns map[*wireConn]bool
	count Trips
	quiet time.Time
	// epoch tells the flights of a request from ones begun before Reset.
	epoch int
}

// Trips is what crossed a Wire since its last Reset.
type Trips struct {
	// Deep is the longest chain of flights that waited for each other: the
	// round trips a request takes, one after another.
	Deep int
	// Flights is all of them, those side by side too.
	Flights int
	// Slow is the flights Postgres itself took at least SlowFlight for: with
	// commit_delay set, the commits that wait for the other server.
	Slow int
}

// SlowFlight is how long Postgres must have thought for a flight to be Slow.
const SlowFlight = 9 * time.Millisecond

type wireConn struct {
	client, server net.Conn
	waiting        bool // a flight is out
	depth, epoch   int
	arrived        time.Time // when the flight reached Postgres
	thought        bool
}

// NewWire listens on loopback for connections to the Postgres at target.
func NewWire(target string, delay time.Duration) (*Wire, error) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	w := &Wire{ln: ln, target: target, Delay: delay, conns: map[*wireConn]bool{}}
	go w.serve()
	return w, nil
}

// Addr is where the server under test connects to.
func (w *Wire) Addr() string { return w.ln.Addr().String() }

// Close ends the wire and every connection on it.
func (w *Wire) Close() {
	_ = w.ln.Close()
	w.Cut()
}

// Cut ends every open connection, as a restart of Postgres does.
func (w *Wire) Cut() {
	w.mu.Lock()
	defer w.mu.Unlock()
	for c := range w.conns {
		_ = c.client.Close()
		_ = c.server.Close()
		delete(w.conns, c)
	}
}

// Reset starts counting afresh.
func (w *Wire) Reset() {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.count, w.epoch = Trips{}, w.epoch+1
}

// Count is what crossed since Reset.
func (w *Wire) Count() Trips {
	w.mu.Lock()
	defer w.mu.Unlock()
	return w.count
}

// Quiet waits until nothing has crossed for d, so what a request left to do
// after its answer is done.
func (w *Wire) Quiet(d time.Duration) {
	for {
		w.mu.Lock()
		left := d - time.Since(w.quiet)
		w.mu.Unlock()
		if left <= 0 {
			return
		}
		time.Sleep(left)
	}
}

func (w *Wire) serve() {
	for {
		client, err := w.ln.Accept()
		if err != nil {
			return
		}
		go func() {
			server, err := net.Dial("tcp", w.target)
			if err != nil {
				_ = client.Close()
				return
			}
			c := &wireConn{client: client, server: server}
			w.mu.Lock()
			w.conns[c] = true
			w.mu.Unlock()
			go w.pump(c, client, server, w.sent, nil)
			w.pump(c, server, client, w.thinks, w.answered)
			w.mu.Lock()
			delete(w.conns, c)
			w.mu.Unlock()
		}()
	}
}

type parcel struct {
	data []byte
	due  time.Time
}

// pump carries bytes from src to dst, each Delay after it was sent. left is
// told when a message leaves src, landed just before it is handed to dst.
func (w *Wire) pump(c *wireConn, src, dst net.Conn, left, landed func(*wireConn)) {
	way := make(chan parcel, 1024)
	go func() {
		defer close(way)
		for {
			buf := make([]byte, 64<<10)
			n, err := src.Read(buf)
			if n > 0 {
				left(c)
				way <- parcel{buf[:n], time.Now().Add(w.Delay)}
			}
			if err != nil {
				return
			}
		}
	}()
	for p := range way {
		if wait := time.Until(p.due); wait > 0 {
			time.Sleep(wait)
		}
		if landed != nil {
			landed(c)
		}
		if _, err := dst.Write(p.data); err != nil {
			break
		}
	}
	_ = src.Close()
	_ = dst.Close()
	for range way {
	}
}

func (w *Wire) sent(c *wireConn) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.quiet = time.Now()
	if c.waiting && c.epoch == w.epoch {
		return // more of the same message
	}
	c.waiting, c.thought, c.epoch = true, false, w.epoch
	c.arrived = time.Now().Add(w.Delay)
	c.depth = w.count.Deep + 1
	w.count.Flights++
}

func (w *Wire) thinks(c *wireConn) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if c.waiting && !c.thought && c.epoch == w.epoch {
		c.thought = true
		if time.Since(c.arrived) >= SlowFlight {
			w.count.Slow++
		}
	}
}

func (w *Wire) answered(c *wireConn) {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.quiet = time.Now()
	if !c.waiting || c.epoch != w.epoch {
		return // a notification, or an answer from before Reset
	}
	c.waiting = false
	w.count.Deep = max(w.count.Deep, c.depth)
}
