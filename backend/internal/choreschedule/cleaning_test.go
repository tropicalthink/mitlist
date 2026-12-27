package choreschedule

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
)

func somebody(n int) []uuid.UUID {
	ids := make([]uuid.UUID, n)
	for i := range ids {
		ids[i] = uuid.UUID{15: byte(i + 1)}
	}
	return ids
}

// Every home of 2 to 14 people with 1 to 14 areas: every week every area has
// somebody and nobody is overlooked, and over a time round it is fair.
func TestCleaningIsFairInEveryHome(t *testing.T) {
	for n := 2; n <= 14; n++ {
		for m := 1; m <= 14; m++ {
			for _, share := range []bool{false, true} {
				name := fmt.Sprintf("%d people, %d areas, share %v", n, m, share)
				people := somebody(n)
				round := n
				if share && m < n {
					round = m
				}
				had := map[uuid.UUID][]int{}
				idle, longest := map[uuid.UUID]int{}, 0
				var before map[uuid.UUID][]int
				for w := 0; w < 6*round; w++ {
					if w%round == 0 {
						for id, times := range had {
							if slices.Min(times) != w/round || slices.Max(times) != w/round {
								t.Fatalf("%s: after %d weeks %s had the areas %v times", name, w, id, times)
							}
						}
					}
					now := map[uuid.UUID][]int{}
					for i, held := range Holders(people, m, w, share) {
						if len(held) == 0 {
							t.Fatalf("%s: nobody has area %d in week %d", name, i, w)
						}
						if most := (n + m - 1) / m; !share && len(held) != 1 || share && len(held) > most {
							t.Fatalf("%s: %d people on area %d in week %d", name, len(held), i, w)
						}
						for _, id := range held {
							now[id] = append(now[id], i)
							if had[id] == nil {
								had[id] = make([]int, m)
							}
							had[id][i]++
						}
					}
					for _, id := range people {
						if load := len(now[id]); load < m/n || load > (m+n-1)/n {
							t.Fatalf("%s: %d areas for one person in week %d", name, load, w)
						}
						if share && len(now[id]) == 0 {
							t.Fatalf("%s: somebody sits out week %d", name, w)
						}
						if len(now[id]) > 0 {
							idle[id] = 0
						} else {
							idle[id]++
							longest = max(longest, idle[id])
						}
						// Everybody moves on: the same area twice running
						// only where there is one.
						if m > 1 && before != nil {
							for _, i := range now[id] {
								if slices.Contains(before[id], i) && !(share && w%m == 0) {
									t.Fatalf("%s: somebody has area %d twice running in week %d", name, i, w)
								}
							}
						}
					}
					before = now
				}
				if spread := (n+m-1)/m - 1; m < n && !share && longest > spread {
					t.Errorf("%s: %d weeks off in a row, where %d would do", name, longest, spread)
				}
			}
		}
	}
}

// Who shares an area does not stay together for good, and over time everybody
// is on an area alone, or with one more, as often as everybody else.
func TestSharingPairsChange(t *testing.T) {
	for n := 3; n <= 14; n++ {
		for m := 2; m < n; m++ {
			people := somebody(n)
			with := map[uuid.UUID]map[uuid.UUID]bool{}
			company := map[uuid.UUID]int{}
			again := 0
			before := Holders(people, m, -1, true)
			for w := 0; w < n*m; w++ {
				now := Holders(people, m, w, true)
				for i, held := range now {
					for _, a := range held {
						if slices.Contains(before[i], a) {
							again++
						}
						company[a] += len(held) - 1
						for _, b := range held {
							if a != b {
								if with[a] == nil {
									with[a] = map[uuid.UUID]bool{}
								}
								with[a][b] = true
							}
						}
					}
				}
				before = now
			}
			// Two areas: whoever is to share with somebody else has the same one
			// twice at some time. With more it hardly happens.
			if m > 2 && again*8 > n*n*m {
				t.Errorf("%d people, %d areas: the same area twice running %d times in %d weeks", n, m, again, n*m)
			}
			for _, id := range people {
				if len(with[id]) < 2 {
					t.Errorf("%d people, %d areas: %s always shares with the same one", n, m, id)
				}
				if company[id] != company[people[0]] {
					t.Errorf("%d people, %d areas: one shares %d times, another %d", n, m, company[id], company[people[0]])
				}
			}
		}
	}
}

// cleaningVectors is what the app has to work out as this does.
type cleaningVectors struct {
	About   string         `json:"about"`
	Holders []holdersCase  `json:"holders"`
	Swapped []swappedCase  `json:"swapped"`
	Covered []coveredCase  `json:"covered"`
	Settled []settledCase  `json:"settled"`
	Away    []awayCase     `json:"away_most"`
	First   []firstCase    `json:"first_week"`
	Moved   []movedCase    `json:"swaps_on"`
	Passed  []passedCase   `json:"passed"`
	Turns   []weekTurnCase `json:"week_turn"`
	Weeks   []weekCase     `json:"weeks"`
}

type (
	holdersCase struct {
		People int     `json:"people"`
		Areas  int     `json:"areas"`
		Week   int     `json:"week"`
		Share  bool    `json:"share"`
		Want   [][]int `json:"want"`
	}
	swappedCase struct {
		Holders [][]int  `json:"holders"`
		Swaps   [][2]int `json:"swaps"`
		Want    [][]int  `json:"want"`
	}
	coveredCase struct {
		Holders  [][]int `json:"holders"`
		People   []int   `json:"people"`
		Away     []int   `json:"away"`
		Settled  []bool  `json:"settled,omitempty"` // areas that stay as they are
		Want     [][]int `json:"want"`
		Covering []int   `json:"covering"` // -1: nobody
	}
	settledCase struct {
		People  []int   `json:"people"`
		Living  []int   `json:"living"`
		Have    [][]int `json:"have"`
		Share   bool    `json:"share"`
		Want    []int   `json:"want"`
		Changed bool    `json:"changed"`
	}
	awayCase struct {
		Days  [][2]string `json:"days"`
		From  string      `json:"from"`
		Until string      `json:"until"`
		Want  bool        `json:"want"`
	}
	firstCase struct {
		Today string `json:"today"`
		Day   int    `json:"day"` // 0 is Sunday
		Every int    `json:"every"`
		On    string `json:"on"`
		Swaps string `json:"swaps"`
	}
	movedCase struct {
		Swaps string `json:"swaps"`
		Today string `json:"today"`
		Day   int    `json:"day"`
		Want  string `json:"want"`
	}
	passedCase struct {
		Swaps string `json:"swaps"`
		Today string `json:"today"`
		Every int    `json:"every"`
		Weeks int    `json:"weeks"`
		On    string `json:"on"`
	}
	weekCase struct {
		Every    int                 `json:"every"`
		Share    bool                `json:"share"`
		Everyone bool                `json:"everyone"`
		People   []int               `json:"people"`
		NextNo   int                 `json:"next_no"`
		Areas    int                 `json:"areas"`
		Swaps    string              `json:"swaps"`
		Swapped  map[string][]int    `json:"swapped"` // two by two
		Living   []int               `json:"living"`
		Away     map[string][]string `json:"away"` // who (a number), from, to, from, to
		Ahead    int                 `json:"ahead"`
		On       string              `json:"on"`
		Until    string              `json:"until"`
		Want     [][]int             `json:"want"`
		Covering []int               `json:"covering"`
	}
	weekTurnCase struct {
		Area uuid.UUID `json:"area"`
		On   string    `json:"on"`
		Want uuid.UUID `json:"want"`
	}
)

func numbers(held [][]uuid.UUID) [][]int {
	out := make([][]int, len(held))
	for i, ids := range held {
		out[i] = make([]int, len(ids))
		for j, id := range ids {
			out[i][j] = int(id[15]) - 1
		}
	}
	return out
}

func number(id uuid.UUID) int { return int(id[15]) - 1 }

func person(i int) uuid.UUID { return uuid.UUID{15: byte(i + 1)} }

func persons(ids []int) []uuid.UUID {
	out := make([]uuid.UUID, len(ids))
	for i, n := range ids {
		out[i] = person(n)
	}
	return out
}

func held(ids [][]int) [][]uuid.UUID {
	out := make([][]uuid.UUID, len(ids))
	for i, h := range ids {
		out[i] = persons(h)
	}
	return out
}

func date(s string) time.Time {
	d, err := time.Parse(time.DateOnly, s)
	if err != nil {
		panic(err)
	}
	return d
}

func weeksVectors() cleaningVectors {
	v := cleaningVectors{About: "The cleaning plan, worked out the same by the server (choreschedule/cleaning.go) and the app (utils/cleaning_plan.dart). People and areas are numbers from 0. Written by UPDATE_CLEANING_VECTORS=1 go test ./internal/choreschedule -run CleaningVectors"}
	for _, n := range []int{1, 2, 3, 4, 5, 7, 12} {
		for _, m := range []int{1, 2, 3, 4, 5, 8, 10} {
			for _, share := range []bool{false, true} {
				for _, w := range []int{0, 1, n, 3*m + 1} {
					v.Holders = append(v.Holders, holdersCase{n, m, w, share, numbers(Holders(somebody(n), m, w, share))})
				}
			}
		}
	}
	for _, c := range []swappedCase{
		{Holders: [][]int{{0}, {1}, {2}}, Swaps: [][2]int{{0, 1}}},
		{Holders: [][]int{{0}, {1}, {2}}, Swaps: [][2]int{{0, 1}, {1, 2}}},
		{Holders: [][]int{{0}, {1}, {0}, {1}}, Swaps: [][2]int{{1, 0}}},
		{Holders: [][]int{{0}, {1}}, Swaps: [][2]int{{0, 3}}},
		{Holders: [][]int{{0, 2}, {1}}, Swaps: [][2]int{{2, 1}}},
		{Holders: [][]int{{0, 2}, {1}}, Swaps: [][2]int{{4, 5}}},
	} {
		swaps := []Swap{}
		for _, s := range c.Swaps {
			swaps = append(swaps, Swap{person(s[0]), person(s[1])})
		}
		c.Want = numbers(Swapped(held(c.Holders), swaps))
		v.Swapped = append(v.Swapped, c)
	}
	for _, c := range []coveredCase{
		{Holders: [][]int{{1}, {2}, {3}}, People: []int{0, 1, 2, 3}, Away: []int{2}},
		{Holders: [][]int{{0}, {1}, {2}}, People: []int{0, 1, 2}, Away: []int{1}},
		{Holders: [][]int{{0}, {1}, {0}, {1}, {0}}, People: []int{0, 1, 2}, Away: []int{0}},
		{Holders: [][]int{{0, 2}, {1}}, People: []int{0, 1, 2}, Away: []int{2}},
		{Holders: [][]int{{0, 2}, {1}}, People: []int{0, 1, 2}, Away: []int{0, 2}},
		{Holders: [][]int{{0}, {1}}, People: []int{0, 1}, Away: []int{0, 1}},
		{Holders: [][]int{{0}, {}}, People: []int{0, 1}, Away: []int{0}},
		{Holders: [][]int{{0}, {1}}, People: []int{0, 1}, Away: []int{}},
		{Holders: [][]int{{0}, {1}, {0}}, People: []int{0, 1, 2}, Away: []int{0}, Settled: []bool{true, false, false}},
	} {
		away := map[uuid.UUID]bool{}
		for _, i := range c.Away {
			away[person(i)] = true
		}
		now, covering := Covered(held(c.Holders), persons(c.People), away, c.Settled)
		c.Want, c.Covering = numbers(now), []int{}
		for _, id := range covering {
			c.Covering = append(c.Covering, number(id))
		}
		v.Covered = append(v.Covered, c)
	}
	for _, c := range []settledCase{
		{People: []int{0, 1, 2, 3}, Living: []int{3, 2, 1, 0}, Have: [][]int{{0}, {1}, {2}}},
		{People: []int{0, 1, 2, 3}, Living: []int{0, 2, 3}, Have: [][]int{{0}, {1}, {2}}},
		{People: []int{0, 1, 2}, Living: []int{0, 1, 2, 4, 3}, Have: [][]int{{0}, {1}, {2}}},
		{People: []int{0, 1, 2}, Living: []int{5}, Have: [][]int{{0}, {1}, {2}}},
		{People: []int{0, 1, 2, 3, 4}, Living: []int{0, 1, 2, 3}, Have: [][]int{{0, 2}, {1, 3, 4}}, Share: true},
		{People: []int{0, 1}, Living: []int{1, 0, 2}, Have: [][]int{{1}, {0}, {1}, {0}}},
		{People: []int{0, 1, 2, 3}, Living: []int{0, 1, 3, 4}, Have: [][]int{{3}, {}, {1}}},
	} {
		order, changed := Settled(persons(c.People), persons(c.Living), held(c.Have), c.Share)
		c.Changed, c.Want = changed, []int{}
		for _, id := range order {
			c.Want = append(c.Want, number(id))
		}
		v.Settled = append(v.Settled, c)
	}
	for _, c := range []awayCase{
		{Days: [][2]string{{"2027-01-04", "2027-01-07"}}, From: "2027-01-04", Until: "2027-01-11"},
		{Days: [][2]string{{"2027-01-04", "2027-01-06"}}, From: "2027-01-04", Until: "2027-01-11"},
		{Days: [][2]string{{"2027-01-06", "2027-01-08"}}, From: "2027-01-06", Until: "2027-01-11"},
		{Days: [][2]string{{"2026-12-20", "2027-01-05"}, {"2027-01-08", "2027-02-01"}}, From: "2027-01-04", Until: "2027-01-11"},
		{Days: [][2]string{{"2027-01-08", "2027-02-01"}}, From: "2027-01-04", Until: "2027-01-18"},
		{Days: [][2]string{}, From: "2027-01-04", Until: "2027-01-11"},
	} {
		days := []DateRange{}
		for _, d := range c.Days {
			days = append(days, DateRange{date(d[0]), date(d[1])})
		}
		c.Want = AwayMost(days, date(c.From), date(c.Until))
		v.Away = append(v.Away, c)
	}
	for _, today := range []string{"2027-01-04", "2027-01-06", "2027-01-08", "2027-01-09", "2027-01-10", "2027-03-28"} {
		for _, c := range []firstCase{{Day: 1, Every: 1}, {Day: 0, Every: 1}, {Day: 5, Every: 2}, {Day: 1, Every: 4}} {
			on, swaps := FirstWeek(date(today), time.Weekday(c.Day), c.Every)
			c.Today, c.On, c.Swaps = today, on.Format(time.DateOnly), swaps.Format(time.DateOnly)
			v.First = append(v.First, c)
		}
	}
	for day := range 7 {
		for _, today := range []string{"2027-01-06", "2027-01-10"} {
			v.Moved = append(v.Moved, movedCase{"2027-01-11", today, day, SwapsOn(date("2027-01-11"), date(today), time.Weekday(day)).Format(time.DateOnly)})
		}
	}
	for _, c := range []passedCase{
		{Swaps: "2027-01-11", Today: "2027-01-10", Every: 1}, {Swaps: "2027-01-11", Today: "2027-01-11", Every: 1},
		{Swaps: "2027-01-11", Today: "2027-02-03", Every: 1}, {Swaps: "2027-01-11", Today: "2027-02-08", Every: 2},
		{Swaps: "2027-03-22", Today: "2027-04-05", Every: 1}, {Swaps: "2027-01-11", Today: "2027-01-24", Every: 4},
	} {
		weeks, on := Passed(date(c.Swaps), date(c.Today), c.Every)
		if c.Weeks = weeks; weeks > 0 {
			c.On = on.Format(time.DateOnly)
		}
		v.Passed = append(v.Passed, c)
	}
	for _, c := range []weekCase{
		{Every: 1, Everyone: true, People: []int{0, 1, 2, 3}, NextNo: 1, Areas: 3, Swaps: "2027-01-11", Living: []int{0, 1, 2, 3}},
		{Every: 1, Everyone: true, People: []int{0, 1, 2, 3}, NextNo: 1, Areas: 3, Swaps: "2027-01-11", Living: []int{0, 1, 3}},
		{Every: 1, Everyone: true, People: []int{0, 1, 2, 3}, NextNo: 1, Areas: 3, Swaps: "2027-01-11", Living: []int{0, 1, 2, 3},
			Away: map[string][]string{"1": {"2027-01-12", "2027-01-19"}}},
		{Every: 1, Everyone: true, People: []int{0, 1, 2, 3}, NextNo: 3, Areas: 3, Swaps: "2027-01-11", Living: []int{0, 1, 2, 3, 4},
			Swapped: map[string][]int{"2027-01-18": {0, 2}, "2027-01-11": {1, 7}}},
		{Every: 2, Everyone: false, People: []int{2, 0}, NextNo: 5, Areas: 4, Swaps: "2027-03-21", Living: []int{0, 1, 2}},
		{Every: 2, Everyone: false, People: []int{2, 0}, NextNo: 5, Areas: 4, Swaps: "2027-03-21", Living: []int{1}},
		{Every: 1, Everyone: true, Share: true, People: []int{0, 1, 2, 3, 4}, NextNo: 7, Areas: 3, Swaps: "2027-01-11", Living: []int{0, 1, 2, 3, 4},
			Away: map[string][]string{"0": {"2027-01-11", "2027-01-31"}, "3": {"2027-01-01", "2027-01-12", "2027-01-16", "2027-01-18"}}},
		{Every: 1, Everyone: true, People: []int{0}, NextNo: 1, Areas: 4, Swaps: "2027-01-11", Living: []int{0},
			Away: map[string][]string{"0": {"2027-01-01", "2027-02-12"}}},
	} {
		plan := Cleaning{Every: c.Every, Share: c.Share, Everyone: c.Everyone, People: persons(c.People), NextNo: c.NextNo,
			Areas: c.Areas, Swaps: date(c.Swaps), Swapped: map[string][]Swap{}}
		for on, two := range c.Swapped {
			plan.Swapped[on] = []Swap{{person(two[0]), person(two[1])}}
		}
		away := map[uuid.UUID][]DateRange{}
		for who, days := range c.Away {
			for i := 0; i < len(days); i += 2 {
				away[person(int(who[0]-'0'))] = append(away[person(int(who[0]-'0'))], DateRange{date(days[i]), date(days[i+1])})
			}
		}
		for ahead := 1; ahead <= 3; ahead++ {
			w := plan.Week(ahead, persons(c.Living), away)
			c.Ahead, c.On, c.Until = ahead, w.On.Format(time.DateOnly), w.Until.Format(time.DateOnly)
			c.Want, c.Covering = numbers(w.Holders), []int{}
			for _, id := range w.Covering {
				c.Covering = append(c.Covering, number(id))
			}
			v.Weeks = append(v.Weeks, c)
		}
	}
	for _, on := range []string{"2027-01-04", "2027-01-11"} {
		area := uuid.MustParse("6f1c9a52-7d0e-4b57-9a35-0c5b0f8f3a11")
		v.Turns = append(v.Turns, weekTurnCase{area, on, WeekTurn(area, date(on))})
	}
	return v
}

func TestCleaningVectors(t *testing.T) {
	const path = "../../../contracts/cleaning/weeks_v1.json"
	var want bytes.Buffer
	v := weeksVectors()
	// One case a line, so that a change can be read.
	want.WriteString("{\n\"about\": ")
	line := func(x any) string {
		b, err := json.Marshal(x)
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	want.WriteString(line(v.About))
	list := func(name string, cases []string) {
		fmt.Fprintf(&want, ",\n%q: [", name)
		for i, c := range cases {
			if i > 0 {
				want.WriteString(",")
			}
			want.WriteString("\n" + c)
		}
		want.WriteString("\n]")
	}
	list("holders", lines(v.Holders, line))
	list("swapped", lines(v.Swapped, line))
	list("covered", lines(v.Covered, line))
	list("settled", lines(v.Settled, line))
	list("away_most", lines(v.Away, line))
	list("first_week", lines(v.First, line))
	list("swaps_on", lines(v.Moved, line))
	list("passed", lines(v.Passed, line))
	list("week_turn", lines(v.Turns, line))
	list("weeks", lines(v.Weeks, line))
	want.WriteString("\n}\n")
	if os.Getenv("UPDATE_CLEANING_VECTORS") != "" {
		if err := os.WriteFile(path, want.Bytes(), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	got, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(got, want.Bytes()) {
		t.Fatal("contracts/cleaning/weeks_v1.json is not what this works out: UPDATE_CLEANING_VECTORS=1 writes it anew, and the app has to agree")
	}
}

func lines[T any](cases []T, line func(any) string) []string {
	out := make([]string, len(cases))
	for i, c := range cases {
		out[i] = line(c)
	}
	return out
}
