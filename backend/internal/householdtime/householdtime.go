// Package householdtime is a household's time zone: the calendar its days,
// weekdays and due dates are counted in. The zone itself is stored in the
// database (groups.time_zone, read through household_time_zone()).
package householdtime

import (
	"time"
	_ "time/tzdata" // zones resolve on hosts without a zoneinfo database
)

// Default is the zone of a household nobody has given one.
const Default = "UTC"

// Valid reports whether name is an IANA zone ("Europe/Berlin", "UTC").
func Valid(name string) bool {
	if name == "" || name == "Local" || len(name) > 64 {
		return false
	}
	_, err := time.LoadLocation(name)
	return err == nil
}

// Location is name's zone, or UTC for a name that is empty or unknown here.
func Location(name string) *time.Location {
	if !Valid(name) {
		return time.UTC
	}
	loc, _ := time.LoadLocation(name)
	return loc
}
