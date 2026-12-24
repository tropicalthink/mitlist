package people

import (
	_ "embed"
	"strings"
)

// What an address says about whoever gave it.
const (
	MailboxNone      = "" // a guest, or nothing to remark on
	MailboxThrowaway = "throwaway"
	MailboxReserved  = "reserved"
	MailboxRobot     = "robot"
	MailboxOwn       = "own"
)

// Services that hand out addresses for a few minutes, one domain a line. Short
// on purpose: the ones people meet, not the tens of thousands that exist.
//
//go:embed throwaway_domains.txt
var throwawayFile string

var throwawayDomains = domainSet(throwawayFile)

// Google Play's pre-launch report signs in with these.
var robotDomains = domainSet("cloudtestlabaccounts.com\ncloudtestlabaccounts.google.com")

// Kept for examples and tests by RFC 2606 and RFC 6761: no mail arrives.
var reservedDomains = domainSet("example.com\nexample.org\nexample.net\ntest\nexample\ninvalid\nlocalhost\nlocal")

func domainSet(lines string) map[string]bool {
	set := map[string]bool{}
	for line := range strings.Lines(lines) {
		if d := strings.TrimSpace(line); d != "" && !strings.HasPrefix(d, "#") {
			set[d] = true
		}
	}
	return set
}

// within reports whether domain is in the set or below a domain of it.
func within(set map[string]bool, domain string) bool {
	for {
		if set[domain] {
			return true
		}
		_, rest, ok := strings.Cut(domain, ".")
		if !ok {
			return false
		}
		domain = rest
	}
}

// classify says what an address tells, and whether its name reads like a
// test. own is the domain the service writes from.
func classify(email, own string) (mailbox string, testName bool) {
	name, domain, ok := strings.Cut(strings.ToLower(strings.TrimSpace(email)), "@")
	if !ok {
		return MailboxNone, false
	}
	switch {
	case own != "" && within(map[string]bool{own: true}, domain):
		return MailboxOwn, false
	case within(robotDomains, domain):
		return MailboxRobot, false
	case within(reservedDomains, domain):
		return MailboxReserved, false
	case within(throwawayDomains, domain):
		mailbox = MailboxThrowaway
	}
	return mailbox, readsLikeTest(name)
}

var testWords = domainSet("test\ntests\ntester\ntesting\ntestuser\ntestaccount\ntestmail\ndemo\nasdf\nasdfgh\nqwerty\nqwertz\nfoo\nbar\nfoobar\nabc\nabcd\nxxx\nqa\ndummy\nfake")

// readsLikeTest looks at whole words only: "test+1", "my.test", "demo2", not
// "testa" (a surname) or "contest".
func readsLikeTest(name string) bool {
	for word := range strings.FieldsFuncSeq(name, func(r rune) bool { return r == '.' || r == '_' || r == '-' || r == '+' }) {
		if testWords[strings.TrimRight(word, "0123456789")] {
			return true
		}
	}
	return false
}

// publicMail are providers anyone has an address with, so a service that
// writes from one does not own its domain.
var publicMail = domainSet("gmail.com\ngooglemail.com\noutlook.com\nhotmail.com\nyahoo.com\nicloud.com\ngmx.de\ngmx.net\nweb.de\nproton.me\nprotonmail.com\nt-online.de")

// ownDomain is the domain of the address the service writes from, unless
// anyone can have an address there.
func ownDomain(mailFrom string) string {
	_, domain, _ := strings.Cut(strings.ToLower(strings.TrimSpace(mailFrom)), "@")
	if publicMail[domain] {
		return ""
	}
	return domain
}
