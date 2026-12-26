// Package watch knows whether what mitlist needs from outside, and what it
// has to get done itself, is working, and tells a person once when it is not.
//
// Every place that uses an outside service says how it went (Note). A board
// in each process keeps the last success, the last failure, how many in a
// row and of what kind; never an address, a token or a message. Where a
// service can be asked something harmless, it is asked at start and now and
// then, sooner after a failure, so an outage nobody has run into is found
// and a repaired one heals by itself.
//
// Per server: the board, its counts and its checks. Each server writes its
// view to service_states every few seconds. Shared: outages (one row, one
// report and one end report however many servers see it) and the gates
// (gates.go: whether people still get in).
//
// Nothing here blocks or fails a start or a request, and no health check
// that decides traffic or restarts reads it.
package watch

import (
	"context"
	"errors"
	"sync"
	"time"

	"github.com/mitlist-app/mitlist/internal/safego"
)

// Service is one thing watched.
type Service string

const (
	MailSES      Service = "mail_ses"
	MailSMTP     Service = "mail_smtp"
	MailSendGrid Service = "mail_sendgrid"
	MailBrevo    Service = "mail_brevo"
	PushFCM      Service = "push_fcm"
	PushAPNs     Service = "push_apns"
	PushRelay    Service = "push_relay"
	PushWeb      Service = "push_web"
	Turnstile    Service = "turnstile"
	AppCheck     Service = "app_check"
	Storage      Service = "storage"
	SignInGoogle Service = "signin_google"
	SignInApple  Service = "signin_apple"
	FXRates      Service = "fx_rates"
	YouTube      Service = "youtube"
	FlareSolverr Service = "flaresolverr"
	ErrorReports Service = "error_reports"
	Backups      Service = "backups"
	Disk         Service = "disk"
)

// Mail are the ways an email can go out.
var Mail = []Service{MailSES, MailSMTP, MailSendGrid, MailBrevo}

// jobPrefix starts the name of a scheduled job as a watched service.
const jobPrefix = "job_"

// Job is the watched service a scheduled job stands for.
func Job(name string) Service { return Service(jobPrefix + name) }

// Check asks a service something harmless. ErrNoNews says nothing either way.
type Check func(ctx context.Context) error

const (
	checkTimeout = 20 * time.Second
	// afterFailure is how soon a first failure is looked into.
	afterFailure = 10 * time.Second
	// whileDown is how often a service that is down is asked whether it is
	// back, and stillDown how often once it has been down for an hour.
	whileDown = time.Minute
	stillDown = 5 * time.Minute
	// minUnreachable keeps a blip (a deploy, a dropped route) from counting:
	// no answer has to last this long.
	minUnreachable = 45 * time.Second
	// tryAgain is how long after its last refusal a service whose checks go
	// well is used again, to see: once nobody may use it, nothing else would
	// find out that it was repaired.
	tryAgain = 15 * time.Minute
)

type entry struct {
	inUse    bool
	lastOK   time.Time
	lastFail time.Time
	// firstFail is when the present run of failures began.
	firstFail time.Time
	row       int
	kind      Kind
	down      bool
	// maybe: still down as far as anyone knows, but worth a try (tryAgain).
	maybe bool

	check    Check
	every    time.Duration
	nextLook time.Time
	looking  bool

	// told is what was last written for the other servers to read.
	told     told
	toldAt   time.Time
	elseDown Kind // another server says it is down, for a cause all share
	elseAt   time.Time
}

type told struct {
	down   bool
	kind   Kind
	row    int
	okSeen bool
}

// Board is one process's view of everything watched.
type Board struct {
	mu      sync.Mutex
	entries map[Service]*entry
	now     func() time.Time
	changed chan struct{}
	// onRecovery runs, on its own, when a service that was down works again.
	onRecovery []func(Service)
}

// NewBoard returns an empty board.
func NewBoard() *Board {
	return &Board{entries: map[Service]*entry{}, now: time.Now, changed: make(chan struct{}, 1)}
}

// here is the process's own board: the services note on it wherever they
// are, as metrics do on the default registry.
var here = NewBoard()

// Here is the process's own board.
func Here() *Board { return here }

// Note records on the process's board how using a service went; nil is well.
func Note(s Service, err error) { here.Note(s, err) }

// Down reports whether the process's board holds a service for down.
func Down(s Service) bool { return here.Down(s) }

func (b *Board) entry(s Service) *entry {
	e := b.entries[s]
	if e == nil {
		e = &entry{}
		b.entries[s] = e
	}
	return e
}

// InUse says a service is set up here, so its state is told even before it
// is first used. A check, when there is one, runs at once and then at every.
func (b *Board) InUse(s Service, every time.Duration, check Check) {
	b.mu.Lock()
	defer b.mu.Unlock()
	e := b.entry(s)
	e.inUse, e.check, e.every = true, check, every
	e.nextLook = b.now()
}

// Broken says a service is set up here in a way that cannot work, such as a
// key that is no key: it is down until the next start.
func (b *Board) Broken(s Service, err error) {
	b.InUse(s, time.Hour, func(context.Context) error { return As(Credentials, err) })
}

// OnRecovery adds work to do as soon as a service that was down is back.
func (b *Board) OnRecovery(fn func(Service)) {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.onRecovery = append(b.onRecovery, fn)
}

// Note records how using a service went. A request its own caller gave up
// on says nothing about the service.
func (b *Board) Note(s Service, err error) { b.note(s, err, false) }

func (b *Board) note(s Service, err error, looked bool) {
	if errors.Is(err, ErrNoNews) || errors.Is(err, context.Canceled) {
		return
	}
	keyOnly := errors.Is(err, ErrKeyKnown)
	if keyOnly {
		err = nil
	}
	kind := Kind("")
	if err != nil {
		if kind = KindOf(err); kind == Recipient {
			err = nil // it answered, about this one address
		}
	}
	b.mu.Lock()
	e := b.entry(s)
	e.inUse = true
	now := b.now()
	wasDown := e.down
	if err == nil {
		// A check that succeeds proves the key and the way there, not that
		// the service does what it refuses to do for us.
		if looked && e.row > 0 && e.kind.unseen(keyOnly) {
			e.maybe = now.Sub(e.lastFail) >= tryAgain
			b.mu.Unlock()
			return
		}
		e.lastOK, e.row, e.down, e.maybe = now, 0, false, false
		e.kind, e.firstFail = "", time.Time{}
	} else {
		if e.row == 0 {
			e.firstFail = now
			if e.check != nil {
				if soon := now.Add(afterFailure); soon.Before(e.nextLook) {
					e.nextLook = soon
				}
			}
		}
		e.row++
		e.lastFail, e.kind, e.maybe = now, kind, false
		if e.row >= kind.needs() && (kind != Unreachable || now.Sub(e.firstFail) >= minUnreachable) {
			e.down = true
		}
	}
	turned := e.down != wasDown
	var back []func(Service)
	if wasDown && !e.down {
		back = b.onRecovery
	}
	b.mu.Unlock()
	if turned {
		b.nudge()
	}
	for _, fn := range back {
		safego.Go("after a service came back", func() { fn(s) })
	}
}

func (b *Board) nudge() {
	select {
	case b.changed <- struct{}{}:
	default:
	}
}

// Down reports whether a service is known not to work now: found out here,
// or by another server for a cause all of them share. Its outage can still
// be open when this says no: see tryAgain.
func (b *Board) Down(s Service) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.downLocked(s)
}

func (b *Board) downLocked(s Service) bool {
	e := b.entries[s]
	if e == nil {
		return false
	}
	return e.down && !e.maybe ||
		e.elseDown != "" && e.elseAt.After(e.lastOK) && b.now().Sub(e.elseAt) < tryAgain
}

// AllDown reports whether every one of the services in use here is down;
// false when none is in use.
func (b *Board) AllDown(services ...Service) bool {
	b.mu.Lock()
	defer b.mu.Unlock()
	any := false
	for _, s := range services {
		e := b.entries[s]
		if e == nil || !e.inUse {
			continue
		}
		if !b.downLocked(s) {
			return false
		}
		any = true
	}
	return any
}

// look runs the checks that are due, each on its own.
func (b *Board) look(ctx context.Context) {
	b.mu.Lock()
	now := b.now()
	type due struct {
		s     Service
		check Check
	}
	var list []due
	for s, e := range b.entries {
		if e.check == nil || e.looking || now.Before(e.nextLook) {
			continue
		}
		e.looking = true
		list = append(list, due{s, e.check})
	}
	b.mu.Unlock()
	for _, d := range list {
		safego.Go("look at "+string(d.s), func() {
			defer b.looked(d.s)
			ctx, cancel := context.WithTimeout(ctx, checkTimeout)
			defer cancel()
			err := d.check(ctx)
			// Our own deadline passing is the service not answering.
			if errors.Is(err, context.DeadlineExceeded) {
				err = As(Unreachable, errors.New("no answer in time"))
			}
			b.note(d.s, err, true)
		})
	}
}

// looked plans a service's next check: soon while it fails, else at its
// usual pace.
func (b *Board) looked(s Service) {
	b.mu.Lock()
	defer b.mu.Unlock()
	e, now := b.entry(s), b.now()
	e.looking = false
	wait := e.every
	switch {
	case e.down && now.Sub(e.firstFail) > time.Hour:
		wait = min(wait, stillDown)
	case e.down:
		wait = min(wait, whileDown)
	case e.row > 0:
		wait = min(wait, 2*afterFailure)
	}
	e.nextLook = now.Add(wait)
}

// View is what a board knows of one service.
type View struct {
	Service  Service
	Down     bool
	Kind     Kind
	Failures int
	LastOK   time.Time
	LastFail time.Time
	Since    time.Time
}

// Views is everything in use here.
func (b *Board) Views() []View {
	b.mu.Lock()
	defer b.mu.Unlock()
	var out []View
	for s, e := range b.entries {
		if e.inUse {
			out = append(out, View{s, e.down, e.kind, e.row, e.lastOK, e.lastFail, e.firstFail})
		}
	}
	return out
}
