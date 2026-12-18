package notifcopy

import (
	"strconv"
	"time"
)

// shortMonths are the abbreviated month names the app's date format uses in
// each of its languages (package intl's SHORTMONTHS), so a push says the day
// as the inbox does.
var shortMonths = map[string][12]string{
	"en": {"Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"},
	"de": {"Jan.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sept.", "Okt.", "Nov.", "Dez."},
	"fr": {"janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."},
	"es": {"ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sept", "oct", "nov", "dic"},
	"nl": {"jan", "feb", "mrt", "apr", "mei", "jun", "jul", "aug", "sep", "okt", "nov", "dec"},
}

// shortDate writes a day (YYYY-MM-DD) as the app's DateFormat.MMMd does in
// language: "Dec 25", "25. Dez.", "25 déc.". Empty for a day it cannot read.
func shortDate(day, language string) string {
	d, err := time.Parse(time.DateOnly, day)
	if err != nil {
		return ""
	}
	months, ok := shortMonths[language]
	if !ok {
		return ""
	}
	month, n := months[d.Month()-1], strconv.Itoa(d.Day())
	switch language {
	case "en":
		return month + " " + n
	case "de":
		return n + ". " + month
	default:
		return n + " " + month
	}
}
