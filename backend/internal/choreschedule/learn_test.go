package choreschedule

import (
	"os"
	"regexp"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

var learnNow = time.Date(2027, 5, 2, 20, 0, 0, 0, time.UTC) // a Sunday

// doneBefore is a chore done by who, the given numbers of days ago.
func doneBefore(who uuid.UUID, daysAgo ...int) (marks []Mark) {
	for _, d := range daysAgo {
		marks = append(marks, Mark{By: who, At: learnNow.AddDate(0, 0, -d)})
	}
	return marks
}

func learnFrom(p Plan, reader uuid.UUID, shares map[uuid.UUID]Share) *Offer {
	p.ID, p.Active = uuid.New(), true
	if p.Since.IsZero() {
		p.Since = learnNow.AddDate(0, 0, -69)
	}
	// The household is alive: somebody does the dishes.
	dishes := Plan{ID: uuid.New(), Active: true, Rule: Rule{Frequency: "daily"}, Marks: doneBefore(uuid.New(), 3, 2, 1), Since: learnNow.AddDate(0, 0, -5)}
	if id, offer, ok := Learn([]Plan{p, dishes}, reader, shares, learnNow); ok && id == p.ID {
		return &offer
	}
	return nil
}

func TestLearn(t *testing.T) {
	ana, ben := uuid.New(), uuid.New()
	both := []uuid.UUID{ana, ben}
	thursdays := Rule{Frequency: "weekly", Interval: 1, PeriodConfig: []string{"thursday"}}
	even := map[uuid.UUID]Share{ana: {Points: 20, Owed: 20}, ben: {Points: 20, Owed: 20}}

	tests := map[string]struct {
		plan   Plan
		reader uuid.UUID
		shares map[uuid.UUID]Share
		want   *Offer
	}{
		"every ten days for two months": {
			plan: Plan{Name: "Clean the bathroom", Rule: thursdays, Marks: doneBefore(ana, 52, 41, 31, 21, 11, 1)},
			want: &Offer{Kind: OfferRhythm, EveryDays: 10, Times: 6},
		},
		"about every two weeks is two weeks": {
			plan: Plan{Name: "Mop", Rule: thursdays, Marks: doneBefore(ana, 58, 43, 30, 15, 2)},
			want: &Offer{Kind: OfferRhythm, EveryDays: 14, Times: 5},
		},
		"as planned, a day early or late": {
			plan: Plan{Name: "Vacuum", Rule: thursdays, Marks: doneBefore(ana, 37, 31, 23, 16, 10, 3)},
		},
		"now and then is no rhythm": {
			plan: Plan{Name: "Mop", Rule: thursdays, Marks: doneBefore(ana, 60, 40, 35, 20, 17, 2)},
		},
		"always on Sunday": {
			plan: Plan{Name: "Change the sheets", Rule: thursdays, Marks: doneBefore(ana, 28, 21, 14, 7, 0)},
			want: &Offer{Kind: OfferWeekday, Weekday: "sunday", Times: 5},
		},
		"the bins go out the evening before, and their day is not the household's to choose": {
			plan: Plan{Name: "Take out the bins", Rule: thursdays, Marks: doneBefore(ana, 28, 21, 14, 7, 0)},
		},
		"never done since it was planned": {
			plan: Plan{Name: "Dust", Rule: thursdays, Since: learnNow.AddDate(0, 0, -36)},
			want: &Offer{Kind: OfferPutAway, QuietDays: 36},
		},
		"not done for five weeks, but done before": {
			plan: Plan{Name: "Mop", Rule: thursdays, Marks: doneBefore(ana, 45, 36)},
		},
		"waved away once is waved away for good": {
			plan: Plan{Name: "Dust", Rule: thursdays, Since: learnNow.AddDate(0, 0, -36), Declined: []string{OfferPutAway}},
		},
		"changed last week, it has all to learn again": {
			plan: Plan{Name: "Bathroom", Rule: thursdays, Since: learnNow.AddDate(0, 0, -7), Marks: doneBefore(ana, 52, 41, 31, 21, 11, 1)},
		},
		"always the same person, who does no more than their share": {
			plan:   Plan{Name: "Water the plants", Rule: thursdays, People: both, Assignment: AssignRoundRobin, Marks: doneBefore(ben, 38, 31, 24, 17, 10, 3)},
			reader: ben, shares: even,
			want: &Offer{Kind: OfferMine, Times: 6},
		},
		"nobody is told about somebody else": {
			plan:   Plan{Name: "Water the plants", Rule: thursdays, People: both, Assignment: AssignRoundRobin, Marks: doneBefore(ben, 38, 31, 24, 17, 10, 3)},
			reader: ana, shares: even,
		},
		"who does most already is not asked to do it for ever": {
			plan:   Plan{Name: "Water the plants", Rule: thursdays, People: both, Assignment: AssignRoundRobin, Marks: doneBefore(ana, 38, 31, 24, 17, 10, 3)},
			reader: ana, shares: map[uuid.UUID]Share{ana: {Points: 60, Owed: 33}, ben: {Points: 6, Owed: 33}},
		},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			assert.Equal(t, tt.want, learnFrom(tt.plan, tt.reader, tt.shares))
		})
	}
}

// One question, then a week of peace, whoever asked and whatever was said.
func TestLearn_LeavesAHouseholdInPeace(t *testing.T) {
	dust := Plan{ID: uuid.New(), Name: "Dust", Active: true, Rule: Rule{Frequency: "weekly"}, Since: learnNow.AddDate(0, 0, -40)}
	dishes := Plan{ID: uuid.New(), Active: true, Rule: Rule{Frequency: "daily"}, Marks: doneBefore(uuid.New(), 3, 2, 1), Since: learnNow.AddDate(0, 0, -5)}
	_, _, ok := Learn([]Plan{dust, dishes}, uuid.New(), nil, learnNow)
	require.True(t, ok)

	yesterday := learnNow.AddDate(0, 0, -1)
	dishes.AnsweredAt = &yesterday
	_, _, ok = Learn([]Plan{dust, dishes}, uuid.New(), nil, learnNow)
	assert.False(t, ok, "asked again the day after an answer")

	dishes.AnsweredAt, dishes.Marks = nil, nil
	_, _, ok = Learn([]Plan{dust, dishes}, uuid.New(), nil, learnNow)
	assert.False(t, ok, "a household that does nothing just now is away, not in need of a new plan")
}

func TestJustDone(t *testing.T) {
	thursdays := Rule{Frequency: "weekly", Interval: 1, PeriodConfig: []string{"thursday"}}
	wednesday := time.Date(2027, 5, 5, 18, 0, 0, 0, time.UTC)
	next := NextDueForRule(wednesday, thursdays)
	assert.True(t, JustDone(thursdays, "Clean the bathroom", wednesday, *next), "cleaned on Wednesday, due again on Thursday")
	assert.False(t, JustDone(thursdays, "Müll rausbringen", wednesday, *next), "the bins are fetched on Thursday all the same")
	assert.False(t, JustDone(thursdays, "Clean the bathroom", wednesday.AddDate(0, 0, -5), *next), "six days are most of a week")
}

// The server knows the app's words for the bins, so a missed collection is
// never put off with the bathroom.
func TestCollectedKnowsTheAppsWordsForBins(t *testing.T) {
	source, err := os.ReadFile("../../../frontend/lib/utils/chore_catalog.dart")
	if err != nil {
		t.Skip("the app is not beside the server here")
	}
	bins := regexp.MustCompile(`(?s)id: 'bins',.*?words: \[(.*?)\],\s*names: \{(.*?)\}`).FindSubmatch(source)
	require.NotNil(t, bins)
	for _, word := range regexp.MustCompile(`'([^']+)'`).FindAllSubmatch(bins[1], -1) {
		assert.True(t, Collected(string(word[1])), "%s", word[1])
	}
	for _, name := range regexp.MustCompile(`: '([^']+)'`).FindAllSubmatch(bins[2], -1) {
		assert.True(t, Collected(string(name[1])), "%s", name[1])
	}
	assert.False(t, Collected("Clean the kitchen"))
}
