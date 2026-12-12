package notifcopy

import (
	"encoding/json"
	"strconv"
	"strings"
	"time"
)

// weekStoryBody says the Monday summary's week (models.WeekStory, sent as
// params) in language, as the app's weekStoryBody does without relative
// days: "Last week: 6 chores done, 14 things bought. This week: Rent due
// Friday, 4 meals planned." A bill is named by its weekday, so the words stay
// true whenever the inbox is read. ok is false when there is nothing to say.
func weekStoryBody(m messages, params map[string]string, language string) (string, bool) {
	n := func(key string) int {
		v, _ := strconv.Atoi(strings.TrimSpace(params[key]))
		return v
	}
	counted := func(message string, count int) string {
		s, err := format(message, map[string]string{"count": strconv.Itoa(count)})
		if err != nil {
			return ""
		}
		return s
	}
	var done []string
	for _, p := range []struct {
		message string
		count   int
	}{
		{m.weekStoryChoresDone, n("chores_done")},
		{m.weekStoryItemsBought, n("items_bought")},
		{m.weekStoryMealsHad, n("meals_had")},
	} {
		if p.count > 0 {
			done = append(done, counted(p.message, p.count))
		}
	}
	var ahead []string
	var bills []struct {
		Name string `json:"name"`
		Due  string `json:"due"`
	}
	if raw := strings.TrimSpace(params["bills"]); raw != "" {
		_ = json.Unmarshal([]byte(raw), &bills)
	}
	for _, bill := range bills {
		due, err := time.Parse("2006-01-02", bill.Due)
		if err != nil || bill.Name == "" {
			continue
		}
		s, err := format(m.weekStoryBillOn, map[string]string{"name": bill.Name, "day": weekdayName(language, due.Weekday())})
		if err == nil {
			ahead = append(ahead, s)
		}
	}
	if c := n("chores_ahead"); c > 0 {
		ahead = append(ahead, counted(m.weekStoryChoresAhead, c))
	}
	if c := n("meals_ahead"); c > 0 {
		ahead = append(ahead, counted(m.weekStoryMealsAhead, c))
	}
	var out []string
	if len(done) > 0 {
		if s, err := format(m.weekStoryLastWeek, map[string]string{"parts": strings.Join(done, ", ")}); err == nil {
			out = append(out, s)
		}
	}
	if len(ahead) > 0 {
		if s, err := format(m.weekStoryThisWeek, map[string]string{"parts": strings.Join(ahead, ", ")}); err == nil {
			out = append(out, s)
		}
	}
	return strings.Join(out, " "), len(out) > 0
}

// weekdays are the day names the app's DateFormat.EEEE writes, Sunday first.
var weekdays = map[string][7]string{
	"en": {"Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"},
	"de": {"Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"},
	"fr": {"dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"},
	"es": {"domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"},
	"nl": {"zondag", "maandag", "dinsdag", "woensdag", "donderdag", "vrijdag", "zaterdag"},
}

func weekdayName(language string, day time.Weekday) string {
	names, ok := weekdays[language]
	if !ok {
		names = weekdays["en"]
	}
	return names[day]
}
