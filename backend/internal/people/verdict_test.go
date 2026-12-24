package people

import (
	"strings"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

var testNow = time.Date(2026, 12, 24, 18, 0, 0, 0, time.UTC)

func days(n float64) time.Time { return testNow.Add(-time.Duration(n * float64(day))) }

func TestJudge(t *testing.T) {
	cases := []struct {
		name string
		s    Signals
		is   Is
		sure string
		// says must be among the reasons.
		says string
	}{
		{"a flatmate who uses it every week", Signals{Created: days(60), LastSeen: days(1), DaysSeen: 14, LargestHome: 3, Items: 80}, Real, Sure, "Lives with 2 other people"},
		{"alone, but made a habit of it", Signals{Created: days(20), LastSeen: days(2), DaysSeen: 5, LargestHome: 1, Items: 30}, Real, Fairly, "Used it on 5 different days"},
		{"a guest with a habit is as real", Signals{Guest: true, Created: days(20), LastSeen: days(2), DaysSeen: 9, LargestHome: 1, Items: 30}, Real, Sure, "9 different days"},
		{"two people on their second day", Signals{Created: days(1.5), LastSeen: days(0), DaysSeen: 2, LargestHome: 2, Items: 6}, Real, Fairly, "Lives with one other person"},
		{"paying and silent", Signals{Created: days(200), LastSeen: days(90), DaysSeen: 2, Paying: true}, Real, Sure, "Pays for mitlist"},

		{"an hour old", Signals{Created: days(0.04), LastSeen: days(0.03), DaysSeen: 1, LargestHome: 1, Items: 4}, Early, "", "Started within the last hour"},
		{"two days old, nothing done", Signals{Created: days(2), LastSeen: days(2), DaysSeen: 1}, Early, "", "Started 2 days ago"},
		{"a week old, looked in twice", Signals{Created: days(7), LastSeen: days(3), DaysSeen: 2, LargestHome: 1, Items: 5}, Trying, Fairly, "Last seen 3 days ago"},
		{"a week old, one day only", Signals{Created: days(7), LastSeen: days(7), DaysSeen: 1, LargestHome: 1, Items: 5}, Trying, Guess, "Never came back"},

		{"one look last month", Signals{Created: days(40), LastSeen: days(40), DaysSeen: 1, LargestHome: 1, Items: 2}, Quiet, Fairly, "Last seen 40 days ago"},
		{"one look, not even an item: most of everybody", Signals{Created: days(40), LastSeen: days(40), DaysSeen: 1}, Quiet, Fairly, "Never came back"},
		{"used it for months and stopped", Signals{Created: days(200), LastSeen: days(45), DaysSeen: 40, LargestHome: 2, Items: 300}, Quiet, Sure, "Last seen 45 days ago"},
		{"on holiday, not gone", Signals{Created: days(200), LastSeen: days(20), DaysSeen: 40, LargestHome: 2, Items: 300}, Real, Sure, "40 different days"},

		{"a store robot", Signals{Mailbox: MailboxRobot, Created: days(1), LastSeen: days(1), DaysSeen: 1, Items: 9}, Test, Sure, "store's test robot"},
		{"example.com", Signals{Mailbox: MailboxReserved, Created: days(90), LastSeen: days(1), DaysSeen: 30, Items: 9}, Test, Sure, "cannot get mail"},
		{"test1@ who came once", Signals{TestName: true, Created: days(10), LastSeen: days(10), DaysSeen: 1}, Test, Guess, "reads like a test"},
		{"test1@ who lives there", Signals{TestName: true, Created: days(90), LastSeen: days(1), DaysSeen: 30, LargestHome: 2, Items: 90}, Real, Sure, "reads like a test"},
		{"our own domain", Signals{Mailbox: MailboxOwn, Created: days(90), LastSeen: days(1), DaysSeen: 30}, Ours, Fairly, "service itself"},

		{"a throw-away address, never used", Signals{Mailbox: MailboxThrowaway, Created: days(5), LastSeen: days(5), DaysSeen: 1}, Spam, Guess, "throw-away"},
		{"a throw-away address in a flood", Signals{Mailbox: MailboxThrowaway, Burst: 60, BurstUsual: 0.2, Created: days(5), LastSeen: days(5), DaysSeen: 1}, Spam, Fairly, "One of 60 accounts"},
		{"a careful person with a throw-away address", Signals{Mailbox: MailboxThrowaway, Created: days(30), LastSeen: days(1), DaysSeen: 9, LargestHome: 2, Items: 50}, Real, Sure, "throw-away"},
		{"a file dump", Signals{StorageBytes: 800 << 20, Created: days(4), LastSeen: days(1), DaysSeen: 3, LargestHome: 1, Items: 1}, Spam, Guess, "Stores 800 MB"},
		{"an invite machine", Signals{Invites: 90, Created: days(4), LastSeen: days(3), DaysSeen: 1, LargestHome: 1}, Spam, Guess, "90 invites"},

		// What must not be called spam.
		{"a crowd sent by an article, most of whom only look", Signals{Guest: true, Burst: 90, BurstUsual: 0.1, Created: days(5), LastSeen: days(5), DaysSeen: 1}, Trying, Guess, "One of 90 accounts"},
		{"a class starting together", Signals{Burst: 25, BurstUsual: 0.5, Created: days(1.2), LastSeen: days(1.1), DaysSeen: 1, LargestHome: 1, Items: 3}, Early, "", "One of 25 accounts"},
		{"a busy evening is not a flood", Signals{Burst: 40, BurstUsual: 20, Created: days(5), LastSeen: days(5), DaysSeen: 1}, Trying, Guess, "Never came back"},
		{"a big family with many photos", Signals{StorageBytes: 700 << 20, Created: days(300), LastSeen: days(1), DaysSeen: 80, LargestHome: 5, Items: 900}, Real, Sure, "4 other people"},
		{"a host who invites the whole house", Signals{Invites: 40, Created: days(30), LastSeen: days(1), DaysSeen: 9, LargestHome: 12, Items: 20}, Real, Sure, "11 other people"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			v := Judge(&c.s, testNow)
			require.Equal(t, c.is, v.Is, "%+v", v)
			require.Equal(t, c.sure, v.Sure)
			var said []string
			for _, r := range v.Reasons {
				said = append(said, r.Text)
			}
			require.Contains(t, strings.Join(said, "; "), c.says)
			require.Equal(t, v.Is, v.Reasons[0].Leans, "the first reason speaks for the verdict: %+v", v)
		})
	}
}

func TestLabelByHandWins(t *testing.T) {
	s := Signals{Created: days(40), LastSeen: days(40), DaysSeen: 1, Label: Ours, LabelAt: days(1)}
	v := Judge(&s, testNow)
	require.Equal(t, Ours, v.Is)
	require.True(t, v.ByHand)
	require.Equal(t, Quiet, v.Rules, "what the rules would say stays visible")
	require.Equal(t, "Set by hand on 23 December 2026", v.Reasons[0].Text)
}

func TestClassify(t *testing.T) {
	for email, want := range map[string]struct {
		mailbox string
		test    bool
	}{
		"anna@mailinator.com":                 {MailboxThrowaway, false},
		"anna@eu.mailinator.com":              {MailboxThrowaway, false},
		"anna@notmailinator.com":              {MailboxNone, false},
		"x7k@cloudtestlabaccounts.com":        {MailboxRobot, false},
		"a@example.com":                       {MailboxReserved, false},
		"a@flat.test":                         {MailboxReserved, false},
		"hello@mitlist.me":                    {MailboxOwn, false},
		"hello@notmitlist.me":                 {MailboxNone, false},
		"test1@gmail.com":                     {MailboxNone, true},
		"anna+test@gmail.com":                 {MailboxNone, true},
		"Demo2@gmail.com":                     {MailboxNone, true},
		"marco.testa@gmail.com":               {MailboxNone, false},
		"contest@gmail.com":                   {MailboxNone, false},
		"abc7hj2k9x@privaterelay.appleid.com": {MailboxNone, false},
		"guest_1b2c@mitlist.local":            {MailboxReserved, false},
		"nonsense":                            {MailboxNone, false},
	} {
		mailbox, test := classify(email, "mitlist.me")
		require.Equal(t, want.mailbox, mailbox, email)
		require.Equal(t, want.test, test, email)
	}
	require.Equal(t, "", ownDomain("someone@gmail.com"), "anyone has an address at gmail.com")
	require.Equal(t, "mitlist.me", ownDomain("noreply@mitlist.me"))
}
