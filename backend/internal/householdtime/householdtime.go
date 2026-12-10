// Package householdtime is a household's time zone: the calendar its days,
// weekdays and due dates are counted in. The zone itself is stored in the
// database (groups.time_zone, read through household_time_zone()).
package householdtime

import (
	"sync"
	"time"
	_ "time/tzdata" // zones resolve on hosts without a zoneinfo database
)

// Default is the zone of a household nobody has given one.
const Default = "UTC"

// Valid reports whether name is an IANA zone ("Europe/Berlin", "UTC").
func Valid(name string) bool {
	_, ok := lookup(name)
	return ok
}

// Location is name's zone, or UTC for a name that is empty or unknown here.
func Location(name string) *time.Location {
	if loc, ok := lookup(name); ok {
		return loc
	}
	return time.UTC
}

// loaded holds the zones read so far, by name. Only names that load are
// kept, so it holds at most the IANA zones.
var loaded sync.Map

// lookup reads a zone once (time.LoadLocation parses the zone file on every
// call: about 20 µs and 10 KB).
func lookup(name string) (*time.Location, bool) {
	if loc, ok := loaded.Load(name); ok {
		return loc.(*time.Location), true
	}
	if name == "" || name == "Local" || len(name) > 64 {
		return nil, false
	}
	loc, err := time.LoadLocation(name)
	if err != nil {
		return nil, false
	}
	loaded.Store(name, loc)
	return loc, true
}
