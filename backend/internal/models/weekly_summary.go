package models

import (
	"time"

	"github.com/google/uuid"
)

// Weekly summary category keys. These are stable API values: the Flutter client
// maps them to icons and localized labels, so renaming one is a breaking change.
const (
	WeeklyCategoryLists    = "lists"
	WeeklyCategoryExpenses = "expenses"
	WeeklyCategoryChores   = "chores"
	WeeklyCategoryMeals    = "meals"
	WeeklyCategoryRecipes  = "recipes"
)

// WeeklyCategoryOrder is the display order the client renders categories in.
// Kept server-side so a future reordering does not need a client release.
var WeeklyCategoryOrder = []string{
	WeeklyCategoryLists,
	WeeklyCategoryExpenses,
	WeeklyCategoryChores,
	WeeklyCategoryMeals,
	WeeklyCategoryRecipes,
}

// WeeklyCategoryCount is one activity category over the reported week, with the
// same category's count in the preceding week for comparison.
type WeeklyCategoryCount struct {
	Category string `json:"category"`
	Count    int    `json:"count"`
	Previous int    `json:"previous"`
	// Mine is how many of Count the requesting user is attributed with.
	Mine int `json:"mine"`
}

// Delta is the week-over-week change for this category.
func (c WeeklyCategoryCount) Delta() int { return c.Count - c.Previous }

// WeeklyEventBucket counts household events of one category, in one week, on
// one day, by one actor: the shape the weekly summary is computed from.
type WeeklyEventBucket struct {
	Category string
	// Current is true for the reported week, false for the one before it.
	Current bool
	// Day is the client's calendar day of the events, set for the current
	// week only.
	Day time.Time
	// UserID is who the events are attributed to; nil for an unassigned meal.
	UserID *uuid.UUID
	Count  int
}

// WeeklyDayCount is one day's total, used for the sparkline. Always exactly
// seven entries, oldest first, including days with no activity.
type WeeklyDayCount struct {
	Date  time.Time `json:"date"`
	Count int       `json:"count"`
}

// WeekStory is what a household's week comes to (plans/067): what got done in
// the seven days behind and what is coming in the seven ahead, counted in
// things people recognise (chores, things bought, meals, bills), never in
// "activities". Days are the reader's (the job: the household's).
type WeekStory struct {
	ChoresDone  int `json:"chores_done"`
	ItemsBought int `json:"items_bought"`
	// MealsHad is meals that were on the plan for the past seven days.
	MealsHad    int `json:"meals_had"`
	ChoresAhead int `json:"chores_ahead"`
	MealsAhead  int `json:"meals_ahead"`
	// BillsAhead is the repeating bills due in the coming seven days, soonest
	// first, at most three.
	BillsAhead []WeekBill `json:"bills_ahead"`
}

// WeekBill is a repeating bill coming due; Due is its day, YYYY-MM-DD.
type WeekBill struct {
	Name string `json:"name"`
	Due  string `json:"due"`
}

// Done reports whether anything got done in the week behind.
func (s WeekStory) Done() bool { return s.ChoresDone+s.ItemsBought+s.MealsHad > 0 }

// Ahead reports whether anything is coming in the week ahead.
func (s WeekStory) Ahead() bool {
	return s.ChoresAhead+s.MealsAhead+len(s.BillsAhead) > 0
}

// WeeklySummary is the household's activity for the last seven days, compared
// against the seven days before that.
//
// The definition of "activity" matches the weekly digest notification exactly
// (see jobs.WeeklySummary). The windows are not identical, though: the digest
// counts a week fixed at job time while this counts a rolling week at request
// time, so the two numbers drift apart as the tap gets further from the push.
type WeeklySummary struct {
	GroupID string `json:"group_id"`

	// PeriodStart is inclusive, PeriodEnd exclusive.
	PeriodStart time.Time `json:"period_start"`
	PeriodEnd   time.Time `json:"period_end"`

	Total    int `json:"total"`
	Previous int `json:"previous"`
	// Mine is the requesting user's share of Total.
	Mine int `json:"mine"`
	// MinePrevious is the same user's share of Previous, so the client can say
	// whether *they* did more, not just the household.
	MinePrevious int `json:"mine_previous"`

	Categories []WeeklyCategoryCount `json:"categories"`
	Days       []WeeklyDayCount      `json:"days"`

	// ActiveMembers is how many distinct members are attributed with at least
	// one activity this week; MemberCount is the household size.
	ActiveMembers int `json:"active_members"`
	MemberCount   int `json:"member_count"`

	// Story is the week in words: done behind, coming ahead (plans/067). Older
	// apps ignore it.
	Story *WeekStory `json:"story,omitempty"`
}

// Delta is the household's week-over-week change.
func (s WeeklySummary) Delta() int { return s.Total - s.Previous }
