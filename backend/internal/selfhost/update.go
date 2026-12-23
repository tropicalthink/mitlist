package selfhost

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Updates knows the newest published version. It asks the image registry the
// server was installed from, the same address docker compose pull talks to,
// for its list of versions. The request names the image and nothing else: no
// version, no address, nothing about anyone here.
type Updates struct {
	image  string
	client *http.Client

	mu     sync.Mutex
	latest string
	date   time.Time // the registry's clock, for spotting a wrong one here
	drift  time.Duration
	asked  time.Time
	err    error
}

const updateEvery = 24 * time.Hour

// NewUpdates returns nil when the check is off (UPDATE_CHECK) or the image is
// one built here.
func (s *Server) NewUpdates() *Updates {
	host, _, ok := strings.Cut(s.cfg.Image, "/")
	if !s.cfg.UpdateCheck || !ok || !strings.ContainsAny(host, ".:") {
		return nil
	}
	return &Updates{image: s.cfg.Image + "-backend", client: &http.Client{Timeout: 10 * time.Second}}
}

// Latest is the newest version, asked for at most once a day (an hour after
// a failure). Empty when it is not known.
func (u *Updates) Latest(ctx context.Context) (string, error) {
	if u == nil {
		return "", nil
	}
	u.mu.Lock()
	defer u.mu.Unlock()
	age := time.Since(u.asked)
	if u.asked.IsZero() || age > updateEvery || u.err != nil && age > time.Hour {
		tags, err := u.fetchTags(ctx)
		u.asked, u.err = time.Now(), err
		if err == nil {
			u.latest = newestVersion(tags)
		}
	}
	return u.latest, u.err
}

// ClockDrift is how far this server's clock is from the registry's, once it
// has answered.
func (u *Updates) ClockDrift() (time.Duration, bool) {
	if u == nil {
		return 0, false
	}
	u.mu.Lock()
	defer u.mu.Unlock()
	return u.drift, !u.date.IsZero()
}

func (u *Updates) fetchTags(ctx context.Context) ([]string, error) {
	host, repo, _ := strings.Cut(u.image, "/")
	list := "https://" + host + "/v2/" + repo + "/tags/list?n=1000"
	res, err := u.get(ctx, list, "")
	if err != nil {
		return nil, err
	}
	if res.StatusCode == http.StatusUnauthorized {
		_ = res.Body.Close()
		token, err := u.token(ctx, res.Header.Get("WWW-Authenticate"))
		if err != nil {
			return nil, err
		}
		if res, err = u.get(ctx, list, token); err != nil {
			return nil, err
		}
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("the image registry answered %s", res.Status)
	}
	var body struct {
		Tags []string `json:"tags"`
	}
	if err := json.NewDecoder(io.LimitReader(res.Body, 4<<20)).Decode(&body); err != nil {
		return nil, fmt.Errorf("read the image registry's answer: %w", err)
	}
	return body.Tags, nil
}

func (u *Updates) get(ctx context.Context, address, token string) (*http.Response, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "mitlist-update-check")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := u.client.Do(req)
	if err != nil {
		return nil, err
	}
	if at, err := http.ParseTime(res.Header.Get("Date")); err == nil {
		u.date, u.drift = at, time.Since(at)
	}
	return res, nil
}

var challengePart = regexp.MustCompile(`(\w+)="([^"]*)"`)

// token fetches the read-only pass a registry hands to anyone.
func (u *Updates) token(ctx context.Context, challenge string) (string, error) {
	part := map[string]string{}
	for _, m := range challengePart.FindAllStringSubmatch(challenge, -1) {
		part[m[1]] = m[2]
	}
	realm, err := url.Parse(part["realm"])
	if err != nil || realm.Scheme != "https" {
		return "", errors.New("the image registry wants a login")
	}
	q := realm.Query()
	q.Set("service", part["service"])
	q.Set("scope", part["scope"])
	realm.RawQuery = q.Encode()
	res, err := u.get(ctx, realm.String(), "")
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	var body struct {
		Token string `json:"token"`
	}
	if res.StatusCode != http.StatusOK || json.NewDecoder(io.LimitReader(res.Body, 1<<20)).Decode(&body) != nil || body.Token == "" {
		return "", fmt.Errorf("the image registry does not show this image to everyone (%s)", res.Status)
	}
	return body.Token, nil
}

type semver [3]int

func parseVersion(tag string) (semver, bool) {
	var v semver
	parts := strings.Split(strings.TrimPrefix(tag, "v"), ".")
	if len(parts) != 3 {
		return v, false
	}
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil || n < 0 {
			return v, false
		}
		v[i] = n
	}
	return v, true
}

func (v semver) less(w semver) bool {
	for i := range v {
		if v[i] != w[i] {
			return v[i] < w[i]
		}
	}
	return false
}

func newestVersion(tags []string) string {
	var best semver
	name := ""
	for _, tag := range tags {
		if v, ok := parseVersion(tag); ok && (name == "" || best.less(v)) {
			best, name = v, strings.TrimPrefix(tag, "v")
		}
	}
	return name
}
