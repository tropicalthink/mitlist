package watch

import (
	"math"
	"math/rand/v2"
	"testing"

	"github.com/stretchr/testify/require"
)

// simGate is one gate of a made-up service: how many people come a day, how
// many of them usually get in, and how many tries a day come from robots
// that never do (in bursts, each from an address of its own).
type simGate struct {
	gate   Gate
	perDay float64
	share  float64
	robots float64
}

func poisson(r *rand.Rand, mean float64) int {
	if mean > 50 {
		return max(0, int(math.Round(mean+math.Sqrt(mean)*r.NormFloat64())))
	}
	l, k, p := math.Exp(-mean), 0, 1.0
	for p > l {
		k++
		p *= r.Float64()
	}
	return k - 1
}

type simResult struct {
	alarms  int // while nothing was wrong
	told    int // the day someone was told, after the breakage; -1 for never
	refused int // people turned away by then
}

// live runs a gate hour by hour, asleep at night, quieter at weekends, some
// days twice as busy as others. From day broken on nobody gets in.
func (s simGate) live(r *rand.Rand, days, broken int) simResult {
	type day struct{ passed, tried float64 }
	history := make([]day, 0, days)
	res := simResult{told: -1}
	score, open, quietHours := 0.0, false, 0.0
	for d := range days {
		down := broken >= 0 && d >= broken
		if down && open && res.told < 0 {
			res.told = d
		}
		var passed, tried float64
		for i := max(0, d-28); i < d-1; i++ {
			passed += history[i].passed
			tried += history[i].tried
		}
		p := usualShare(s.gate, passed, tried)
		busy := 0.5 + r.Float64()
		if d%7 >= 5 {
			busy *= 0.6
		}
		burst := -1
		if s.robots > 0 && r.Float64() < 0.15 {
			burst = r.IntN(24)
		}
		var today day
		for h := range 24 {
			people := 0
			if h >= 7 && h < 23 {
				people = poisson(r, s.perDay*busy/16)
			}
			var t tally
			for range people {
				if !down && r.Float64() < s.share {
					t.passed++
				} else {
					t.failed++
				}
			}
			if down && res.told < 0 {
				res.refused += people
			}
			if h == burst {
				t.failed += poisson(r, s.robots/0.15)
			}
			today.passed += float64(t.passed)
			today.tried += float64(t.passed + t.failed)
			if t == (tally{}) {
				quietHours++
			} else {
				quietHours = 0
			}
			t.failed = believable(t.failed, 0, tried/(28*24))
			score = nextScore(score, p, t)
			alarm := !open && score >= alarmAt || d > 28 && isSilent(tried/28, quietHours)
			if alarm {
				open, quietHours = true, 0
				if !down {
					res.alarms++
				} else if res.told < 0 {
					res.told = d
				}
			} else if open && score <= alarmAt*gateCloseFraction && t.passed > 0 {
				open = false
			}
		}
		history = append(history, today)
	}
	return res
}

var simGates = []simGate{
	{GateGuestPhone, 3, 0.9, 0}, {GateGuestWeb, 2, 0.7, 1}, {GateEmailProven, 1, 0.6, 0},
	{GateSignInPass, 3, 0.7, 2}, {GateSignInGoogle, 2, 0.85, 0}, {GateSignInApple, 1, 0.85, 0},
	{GateRefresh, 25, 0.96, 0}, {GateUpload, 3, 0.95, 0}, {GatePush, 12, 0.85, 0},
}

// Two hundred years of a service with nothing wrong, at a third of today's
// size, today's and ten times that.
func TestSimulatedYearsRaiseFewFalseAlarms(t *testing.T) {
	r := rand.New(rand.NewPCG(1, 2))
	for _, size := range []float64{1.0 / 3, 1, 10} {
		const years = 200
		total := 0
		for _, g := range simGates {
			g.perDay *= size
			g.robots *= size
			sum := 0
			for range years {
				sum += g.live(r, 365, -1).alarms
			}
			total += sum
			t.Logf("%4.1fx people, %-16s %.3f false alarms a year", size, g.gate, float64(sum)/years)
		}
		perYear := float64(total) / years
		t.Logf("%4.1fx people, all gates: %.2f false alarms a year", size, perYear)
		require.Less(t, perYear, 1.0)
	}
}

// From one day on nobody gets in, as when App Check was switched on under
// names nothing read. How many people are turned away before someone is told?
func TestSimulatedBreakagesAreTold(t *testing.T) {
	r := rand.New(rand.NewPCG(3, 4))
	for _, g := range simGates {
		const runs = 300
		var refused, days, mostRefused, mostDays, missed int
		for range runs {
			res := g.live(r, 120, 60)
			if res.told < 0 {
				missed++
				continue
			}
			late := res.told - 60
			refused, days = refused+res.refused, days+late
			mostRefused, mostDays = max(mostRefused, res.refused), max(mostDays, late)
		}
		mean := float64(refused) / runs
		t.Logf("%-16s told after %4.1f refused people (most %d), %4.1f days (most %d)",
			g.gate, mean, mostRefused, float64(days)/runs, mostDays)
		require.Zero(t, missed, g.gate)
		require.Less(t, mean, 25.0, g.gate)
	}
}
