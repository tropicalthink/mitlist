package faults

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"regexp"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// mailbox is Amazon SES as the hosted service's key meets it: it may send
// and is told nothing else.
type mailbox struct {
	*httptest.Server
	mode  atomic.Int32
	tried atomic.Int32
	mu    sync.Mutex
	mails map[string][]string // address -> codes
}

const (
	sesWorks int32 = iota
	sesDeadKey
	sesHangs
)

var codeInMail = regexp.MustCompile(`\b[A-HJ-NP-Z2-9]{8}\b`)

func newMailbox(t *testing.T) *mailbox {
	m := &mailbox{mails: map[string][]string{}}
	no := func(w http.ResponseWriter, code, message string) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("X-Amzn-ErrorType", code)
		w.WriteHeader(http.StatusForbidden)
		_, _ = fmt.Fprintf(w, `{"message":%q}`, message)
	}
	m.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		send := strings.HasSuffix(r.URL.Path, "/outbound-emails")
		if send {
			m.tried.Add(1)
		}
		body, _ := io.ReadAll(r.Body)
		switch m.mode.Load() {
		case sesDeadKey:
			no(w, "UnrecognizedClientException", "The security token included in the request is invalid.")
			return
		case sesHangs:
			<-r.Context().Done()
			return
		}
		if !send {
			no(w, "AccessDeniedException", "not authorized to perform: ses:GetAccount")
			return
		}
		var mail struct {
			Destination struct{ ToAddresses []string }
			Content     struct {
				Simple struct {
					Body struct{ Text struct{ Data string } }
				}
			}
		}
		_ = json.Unmarshal(body, &mail)
		m.mu.Lock()
		to := mail.Destination.ToAddresses[0]
		m.mails[to] = append(m.mails[to], codeInMail.FindString(mail.Content.Simple.Body.Text.Data))
		m.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"MessageId":"m"}`)
	}))
	t.Cleanup(func() { m.CloseClientConnections(); m.Close() })
	return m
}

func (m *mailbox) codes(to string) []string {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.Clone(m.mails[to])
}

func (m *mailbox) env() []string {
	return []string{
		"AWS_SES_REGION=eu-central-1", "AWS_SES_ACCESS_KEY_ID=fake", "AWS_SES_SECRET_ACCESS_KEY=fake",
		"AWS_ENDPOINT_URL_SESV2=" + m.URL, "AWS_EC2_METADATA_DISABLED=true",
	}
}

// tracker is GlitchTip: it keeps the reports of outages.
type tracker struct {
	*httptest.Server
	mu   sync.Mutex
	seen []string
}

var outageReport = regexp.MustCompile(`(not working since|working again)[^"]*`)

func newTracker(t *testing.T) *tracker {
	k := &tracker{}
	k.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		if said := outageReport.FindString(string(body)); said != "" {
			k.mu.Lock()
			k.seen = append(k.seen, said)
			k.mu.Unlock()
		}
		_, _ = io.WriteString(w, "{}")
	}))
	t.Cleanup(k.Close)
	return k
}

func (k *tracker) reports() []string { k.mu.Lock(); defer k.mu.Unlock(); return slices.Clone(k.seen) }

func (k *tracker) dsn() string { return strings.Replace(k.URL, "http://", "http://key@", 1) + "/1" }

func (n *node) get(path string, admin bool) (int, string) {
	req, _ := http.NewRequest("GET", n.base+path, nil)
	if admin {
		req.SetBasicAuth("faults", "faults")
	}
	res, err := client.Do(req)
	if err != nil {
		return 0, ""
	}
	defer res.Body.Close()
	body, _ := io.ReadAll(res.Body)
	return res.StatusCode, string(body)
}

func (n *node) emailDown() bool {
	_, body := n.get("/api/v1/oauth/providers", false)
	return strings.Contains(body, `"email_down":true`)
}

func stranger(t *testing.T) *phone { return &phone{t: t, roams: true} }

func signUp(p *phone, n *node, email string) answer {
	return p.do(n, "POST", "/auth/register", "", map[string]any{"email": email, "password": "Correct-horse-9", "first_name": "Ada"})
}

// November 2026: the mail key stopped working and for six weeks everyone
// who signed up was told that a code was on its way. Now it is known within
// a minute on every server, told to a person once, said to whoever needs an
// email, and over by itself when the key works again.
func TestADeadMailKeyIsNoticedToldAndHeals(t *testing.T) {
	w, ses, glitch := newWorld(t), newMailbox(t), newTracker(t)
	env := append(ses.env(), "SENTRY_DSN="+glitch.dsn())
	a, b := w.start(w.url, env...), w.start(w.url, env...)
	p := stranger(t)

	require.Equal(t, 202, signUp(p, a, "before@example.com").status)
	eventually(t, 15*time.Second, "a code", func() bool { return len(ses.codes("before@example.com")) == 1 })
	require.False(t, a.emailDown() || b.emailDown(), "a key that may only send is a good key")

	ses.mode.Store(sesDeadKey)
	died := time.Now()
	waiting := signUp(p, a, "waiting@example.com")
	require.Equal(t, 202, waiting.status, "nobody knew yet")
	eventually(t, 60*time.Second, "both servers know", func() bool { return a.emailDown() && b.emailDown() })
	t.Logf("known on both servers after %s", time.Since(died).Round(time.Second))

	for _, n := range []*node{a, b} {
		for _, email := range []string{"before@example.com", "nobody@example.com"} {
			got := signUp(p, n, email)
			require.Equal(t, 503, got.status, "%s", got.body)
			require.Equal(t, "right_now", got.field("reason"))
			require.Equal(t, 503, p.do(n, "POST", "/auth/password-reset", "", map[string]any{"email": email}).status)
		}
		for _, health := range []string{"/healthz", "/readyz"} {
			status, _ := n.get(health, false)
			require.Equal(t, 200, status, "%s is about this server, not about Amazon", health)
		}
		status, body := n.get("/internal/outages", true)
		require.Equal(t, 503, status)
		require.Contains(t, body, "mail_ses")
		require.NotContains(t, body, "example.com")
		status, _ = n.get("/internal/outages", false)
		require.Equal(t, 401, status)
	}
	eventually(t, 30*time.Second, "one report", func() bool { return len(glitch.reports()) > 0 })
	// Days go by: the waiting letter is tried now and then, nothing piles up.
	w.exec("UPDATE outages SET opened_at = opened_at - interval '5 days'")
	time.Sleep(8 * time.Second)
	require.Len(t, glitch.reports(), 1, "one report, however many servers and sends")
	require.Zero(t, w.one("SELECT count(*) FROM letters WHERE state = 'waiting' AND data::text LIKE '%before@%'"))

	// The owner puts the key right; it still may only send.
	ses.mode.Store(sesWorks)
	mended := time.Now()
	eventually(t, 6*time.Minute, "the letter that waited", func() bool { return len(ses.codes("waiting@example.com")) > 0 })
	eventually(t, time.Minute, "both servers take sign-ups again", func() bool { return !a.emailDown() && !b.emailDown() })
	t.Logf("healed after %s", time.Since(mended).Round(time.Second))
	codes := ses.codes("waiting@example.com")
	require.Len(t, codes, 1)
	proven := p.do(b, "POST", "/auth/verify-email", "", map[string]any{"token": codes[0], "claim": waiting.field("claim")})
	require.Equal(t, 200, proven.status, "%s", proven.body)
	require.Equal(t, 202, signUp(p, b, "after@example.com").status)

	w.exec("UPDATE outages SET last_fail_at = now() - interval '11 minutes'")
	eventually(t, 30*time.Second, "the end is told", func() bool { return len(glitch.reports()) > 1 })
	time.Sleep(6 * time.Second)
	reports := glitch.reports()
	require.Len(t, reports, 2)
	require.Contains(t, reports[1], "working again")
	for _, n := range []*node{a, b} {
		status, _ := n.get("/internal/outages", true)
		require.Equal(t, 200, status)
		require.NotContains(t, n.log.String(), "example.com", "no address in a log")
	}
}

// A code used to be mailed by a goroutine after the answer. A server that
// died in between owed it for ever, and nobody knew.
func TestACodeOutlivesTheServerThatOwesIt(t *testing.T) {
	w, ses := newWorld(t), newMailbox(t)
	ses.mode.Store(sesHangs)
	a := w.start(w.url, ses.env()...)
	const people = 25
	claims := make([]string, people)
	var wg sync.WaitGroup
	for i := range people {
		wg.Go(func() {
			got := signUp(stranger(t), a, fmt.Sprintf("p%d@example.com", i))
			assert.Equal(t, 202, got.status, "%s", got.body)
			claims[i] = got.field("claim")
		})
	}
	wg.Wait()
	eventually(t, 10*time.Second, "the server is in the middle of sending", func() bool { return ses.tried.Load() > 0 })
	a.kill()
	require.EqualValues(t, people, w.one("SELECT count(*) FROM letters WHERE state = 'waiting'"))
	require.Zero(t, w.one("SELECT count(*) FROM letters WHERE data::text LIKE '%Correct-horse%' OR data::text ~ '\"code\"'"))

	ses.mode.Store(sesWorks)
	// Two servers take over at once.
	nodes := []*node{w.launch(w.url, ses.env()...), w.launch(w.url, ses.env()...)}
	for _, n := range nodes {
		n.waitReady(90 * time.Second)
	}
	eventually(t, 2*time.Minute, "every letter", func() bool {
		return w.one("SELECT count(*) FROM letters WHERE state = 'waiting'") == 0
	})
	for i := range people {
		codes := ses.codes(fmt.Sprintf("p%d@example.com", i))
		if !assert.Len(t, codes, 1, "p%d", i) {
			continue
		}
		got := stranger(t).do(nodes[i%2], "POST", "/auth/verify-email", "", map[string]any{"token": codes[0], "claim": claims[i]})
		assert.Equal(t, 200, got.status, "%s", got.body)
	}
}

// How long the answers take that have to do with email, while mail goes out
// and while the provider holds every connection open. MITLIST_API_BIN runs
// the same against an older build.
func TestMailHoldsUpNoAnswer(t *testing.T) {
	w, ses := newWorld(t), newMailbox(t)
	n := w.start(w.url, ses.env()...)
	guests := make([]*phone, 40)
	for i := range guests {
		guests[i] = w.phone(n)
	}
	const rounds = 120
	measure := func(state string) map[string]time.Duration {
		worst := map[string]time.Duration{}
		run := func(what string, times int, one func(i int) answer) {
			took := make([]time.Duration, times)
			for i := range times {
				start := time.Now()
				got := one(i)
				took[i] = time.Since(start)
				require.Less(t, got.status, 400, "%s: %s", what, got.body)
			}
			slices.Sort(took)
			worst[what] = took[times*95/100]
			t.Logf("%-8s %-16s p50 %7s  p95 %7s", state, what, took[times/2].Round(10*time.Microsecond), took[times*95/100].Round(10*time.Microsecond))
		}
		p := stranger(t)
		run("sign-up", rounds, func(i int) answer { return signUp(p, n, fmt.Sprintf("%s%d@example.com", state, i)) })
		run("resend", rounds, func(i int) answer {
			return p.do(n, "POST", "/auth/verify-email/resend", "", map[string]any{"email": fmt.Sprintf("%s-r%d@example.com", state, i)})
		})
		run("password reset", rounds, func(i int) answer {
			return p.do(n, "POST", "/auth/password-reset", "", map[string]any{"email": fmt.Sprintf("%s-p%d@example.com", state, i)})
		})
		run("token refresh", len(guests), func(i int) answer {
			g := guests[i]
			got := (&phone{t: t, roams: true}).do(n, "POST", "/auth/token/refresh", "", map[string]any{"refresh_token": g.refresh})
			g.refresh = got.field("refresh_token")
			return got
		})
		return worst
	}
	works := measure("works")
	ses.mode.Store(sesHangs)
	hangs := measure("hangs")
	for what, took := range hangs {
		require.Less(t, took, works[what]+100*time.Millisecond, "%s waits for the mail provider", what)
	}
}
