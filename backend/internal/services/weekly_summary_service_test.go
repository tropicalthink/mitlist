package services

import (
	"context"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
)

type fakeWeeklyRepo struct {
	buckets []models.WeeklyEventBucket
	members int

	householdZone string

	gotStart, gotCurrentStart, gotEnd time.Time
	gotZone                           string

	story     models.WeekStory
	storyZone string
}

func (f *fakeWeeklyRepo) CountWeeklyEvents(_ context.Context, _ uuid.UUID, start, currentStart, end time.Time, zone string) ([]models.WeeklyEventBucket, int, error) {
	f.gotStart, f.gotCurrentStart, f.gotEnd, f.gotZone = start, currentStart, end, zone
	return f.buckets, f.members, nil
}

func (f *fakeWeeklyRepo) WeekStory(_ context.Context, _ uuid.UUID, _ time.Time, zone string) (models.WeekStory, error) {
	f.storyZone = zone
	return f.story, nil
}

func (f *fakeWeeklyRepo) HouseholdTimeZone(context.Context, uuid.UUID) (string, error) {
	if f.householdZone == "" {
		return "UTC", nil
	}
	return f.householdZone, nil
}

type fakeMemberChecker struct{ member bool }

func (f *fakeMemberChecker) GetMembership(_ context.Context, groupID, userID uuid.UUID) (*models.GroupMembership, error) {
	if !f.member {
		return nil, &notAMemberError{}
	}
	return &models.GroupMembership{GroupID: groupID, UserID: userID, Role: "member"}, nil
}

type notAMemberError struct{}

func (e *notAMemberError) Error() string { return "not a member" }

// pinnedNow is a Wednesday, so the seven-day window straddles a month boundary
// in neither direction — keeps the expected dates easy to read.
var pinnedNow = time.Date(2026, 8, 26, 15, 4, 5, 0, time.UTC)

func newTestService(repo WeeklySummaryRepo) *WeeklySummaryService {
	s := NewWeeklySummaryService(repo, &fakeMemberChecker{member: true})
	s.now = func() time.Time { return pinnedNow }
	return s
}

func TestWeeklySummary_FillsEveryCategoryInOrder(t *testing.T) {
	me, sam := uuid.New(), uuid.New()
	day := time.Date(2026, 8, 25, 0, 0, 0, 0, time.UTC)
	repo := &fakeWeeklyRepo{
		// Deliberately partial and out of order: only two of five categories,
		// reversed relative to the display order.
		buckets: []models.WeeklyEventBucket{
			{Category: models.WeeklyCategoryChores, Current: true, Day: day, UserID: &me, Count: 4},
			{Category: models.WeeklyCategoryChores, Current: true, Day: day, UserID: &sam, Count: 7},
			{Category: models.WeeklyCategoryChores, UserID: &sam, Count: 5},
			{Category: models.WeeklyCategoryLists, Current: true, Day: day, UserID: &me, Count: 8},
			{Category: models.WeeklyCategoryLists, Current: true, Day: day, UserID: &sam, Count: 13},
			{Category: models.WeeklyCategoryLists, UserID: &me, Count: 17},
		},
	}
	svc := newTestService(repo)

	got, err := svc.GetWeeklySummary(context.Background(), &models.User{ID: me}, uuid.New(), "")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	if len(got.Categories) != len(models.WeeklyCategoryOrder) {
		t.Fatalf("expected %d categories, got %d", len(models.WeeklyCategoryOrder), len(got.Categories))
	}
	for i, want := range models.WeeklyCategoryOrder {
		if got.Categories[i].Category != want {
			t.Errorf("category %d: want %q, got %q", i, want, got.Categories[i].Category)
		}
	}
	// Totals must sum the filled set, not just the rows the repo returned.
	if got.Total != 32 {
		t.Errorf("total: want 32, got %d", got.Total)
	}
	if got.Previous != 22 {
		t.Errorf("previous: want 22, got %d", got.Previous)
	}
	if got.Delta() != 10 {
		t.Errorf("delta: want 10, got %d", got.Delta())
	}
	want := map[string]models.WeeklyCategoryCount{
		models.WeeklyCategoryChores: {Category: models.WeeklyCategoryChores, Count: 11, Previous: 5, Mine: 4},
		models.WeeklyCategoryLists:  {Category: models.WeeklyCategoryLists, Count: 21, Previous: 17, Mine: 8},
	}
	for _, c := range got.Categories {
		if w, ok := want[c.Category]; ok && c != w {
			t.Errorf("%s: want %+v, got %+v", c.Category, w, c)
		}
	}
	// An absent category is zero, not missing.
	for _, c := range got.Categories {
		if c.Category == models.WeeklyCategoryMeals && (c.Count != 0 || c.Previous != 0) {
			t.Errorf("meals should be zero-filled, got %+v", c)
		}
	}
}

func TestWeeklySummary_PadsSevenDaysIncludingQuietOnes(t *testing.T) {
	// Only two of the seven days saw activity.
	repo := &fakeWeeklyRepo{
		buckets: []models.WeeklyEventBucket{
			{Category: models.WeeklyCategoryLists, Current: true, Day: time.Date(2026, 8, 21, 0, 0, 0, 0, time.UTC), Count: 3},
			{Category: models.WeeklyCategoryChores, Current: true, Day: time.Date(2026, 8, 25, 0, 0, 0, 0, time.UTC), Count: 4},
			{Category: models.WeeklyCategoryMeals, Current: true, Day: time.Date(2026, 8, 25, 0, 0, 0, 0, time.UTC), Count: 5},
			// The week before is not charted.
			{Category: models.WeeklyCategoryMeals, Count: 6},
		},
	}
	svc := newTestService(repo)

	got, err := svc.GetWeeklySummary(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), "")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	if len(got.Days) != 7 {
		t.Fatalf("expected 7 days, got %d", len(got.Days))
	}
	// Seven days ending today: with now pinned to the 26th, the chart runs
	// from the 20th through the 26th. The partial tail of the window on the
	// 19th is not rendered.
	if gotFirst := got.Days[0].Date.Format("2006-01-02"); gotFirst != "2026-08-20" {
		t.Errorf("first day: want 2026-08-20, got %s", gotFirst)
	}
	if gotLast := got.Days[6].Date.Format("2006-01-02"); gotLast != "2026-08-26" {
		t.Errorf("last day: want 2026-08-26, got %s", gotLast)
	}
	byDate := map[string]int{}
	for _, d := range got.Days {
		byDate[d.Date.Format("2006-01-02")] = d.Count
	}
	if byDate["2026-08-21"] != 3 || byDate["2026-08-25"] != 9 {
		t.Errorf("known days not carried through: %v", byDate)
	}
	if byDate["2026-08-20"] != 0 {
		t.Errorf("quiet day should be 0, got %d", byDate["2026-08-20"])
	}
}

func TestWeeklySummary_WindowsAreAdjacentSevenDaySpans(t *testing.T) {
	repo := &fakeWeeklyRepo{}
	svc := newTestService(repo)

	if _, err := svc.GetWeeklySummary(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), ""); err != nil {
		t.Fatalf("unexpected error: %v", err)
	}

	if !repo.gotEnd.Equal(pinnedNow) {
		t.Errorf("end: want %v, got %v", pinnedNow, repo.gotEnd)
	}
	if want := pinnedNow.Add(-weekWindow); !repo.gotCurrentStart.Equal(want) {
		t.Errorf("currentStart: want %v, got %v", want, repo.gotCurrentStart)
	}
	if want := pinnedNow.Add(-2 * weekWindow); !repo.gotStart.Equal(want) {
		t.Errorf("start: want %v, got %v", want, repo.gotStart)
	}
	if repo.gotZone != "UTC" {
		t.Errorf("zone: want the household's UTC, got %q", repo.gotZone)
	}
}

// "Mine" counts only the reader's own events; an unassigned meal counts toward
// the household but toward nobody, and is not an active member.
func TestWeeklySummary_CountsMineAndActiveMembers(t *testing.T) {
	me, sam, gone := uuid.New(), uuid.New(), uuid.New()
	day := time.Date(2026, 8, 24, 0, 0, 0, 0, time.UTC)
	repo := &fakeWeeklyRepo{
		members: 4,
		buckets: []models.WeeklyEventBucket{
			{Category: models.WeeklyCategoryLists, Current: true, Day: day, UserID: &me, Count: 2},
			{Category: models.WeeklyCategoryExpenses, Current: true, Day: day, UserID: &me, Count: 1},
			{Category: models.WeeklyCategoryMeals, Current: true, Day: day, Count: 3},
			{Category: models.WeeklyCategoryChores, Current: true, Day: day, UserID: &sam, Count: 4},
			{Category: models.WeeklyCategoryLists, UserID: &me, Count: 6},
			{Category: models.WeeklyCategoryLists, UserID: &gone, Count: 9},
		},
	}
	got, err := newTestService(repo).GetWeeklySummary(context.Background(), &models.User{ID: me}, uuid.New(), "")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if got.Mine != 3 || got.MinePrevious != 6 {
		t.Errorf("mine: want 3 now and 6 before, got %d and %d", got.Mine, got.MinePrevious)
	}
	if got.Total != 10 || got.Previous != 15 {
		t.Errorf("totals: want 10 now and 15 before, got %d and %d", got.Total, got.Previous)
	}
	if got.ActiveMembers != 2 || got.MemberCount != 4 {
		t.Errorf("members: want 2 of 4 active, got %d of %d", got.ActiveMembers, got.MemberCount)
	}
}

func TestWeeklySummary_RejectsNonMembers(t *testing.T) {
	svc := NewWeeklySummaryService(&fakeWeeklyRepo{}, &fakeMemberChecker{member: false})
	svc.now = func() time.Time { return pinnedNow }

	_, err := svc.GetWeeklySummary(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), "")
	if err == nil {
		t.Fatal("expected an error for a non-member, got nil")
	}
}

// The sparkline's seven days are calendar days of the reader's zone across a
// daylight-saving change: each starts at that zone's midnight, which a fixed
// offset taken on the last day gets wrong for the days before the change.
func TestWeeklySummary_DaysFollowZoneAcrossDST(t *testing.T) {
	berlin, _ := time.LoadLocation("Europe/Berlin")
	repo := &fakeWeeklyRepo{}
	svc := NewWeeklySummaryService(repo, &fakeMemberChecker{member: true})
	svc.now = func() time.Time { return time.Date(2027, time.March, 30, 12, 0, 0, 0, berlin) } // DST began Mar 28

	got, err := svc.GetWeeklySummary(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), "Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	if repo.gotZone != "Europe/Berlin" {
		t.Fatalf("zone passed to the query: %q", repo.gotZone)
	}
	if len(got.Days) != 7 {
		t.Fatalf("days: %d", len(got.Days))
	}
	for _, d := range got.Days {
		local := d.Date.In(berlin)
		if local.Hour() != 0 || local.Minute() != 0 {
			t.Errorf("day %s does not start at Berlin midnight", d.Date)
		}
	}
	if first := got.Days[0].Date.In(berlin).Format("2006-01-02"); first != "2027-03-24" {
		t.Errorf("first day %s, want 2027-03-24", first)
	}
}

// Without a zone from the reader the household's is used.
func TestWeeklySummary_DefaultsToHouseholdZone(t *testing.T) {
	repo := &fakeWeeklyRepo{householdZone: "Asia/Tokyo"}
	if _, err := newTestService(repo).GetWeeklySummary(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), ""); err != nil {
		t.Fatal(err)
	}
	if repo.gotZone != "Asia/Tokyo" {
		t.Fatalf("zone %q, want the household's", repo.gotZone)
	}
}

// The screen tells the week in things, as the Monday push does: what got done
// and what is coming, in the reader's days.
func TestWeeklySummary_CarriesTheWeekStory(t *testing.T) {
	story := models.WeekStory{
		ChoresDone: 6, ItemsBought: 14, MealsAhead: 4,
		BillsAhead: []models.WeekBill{{Name: "Rent", Due: "2026-08-28"}},
	}
	repo := &fakeWeeklyRepo{story: story}

	summary, err := newTestService(repo).GetWeeklySummary(context.Background(), &models.User{ID: uuid.New()}, uuid.New(), "Europe/Berlin")
	if err != nil {
		t.Fatal(err)
	}
	if summary.Story == nil || summary.Story.ChoresDone != 6 || summary.Story.BillsAhead[0].Name != "Rent" {
		t.Fatalf("story = %+v, want %+v", summary.Story, story)
	}
	if repo.storyZone != "Europe/Berlin" {
		t.Fatalf("story counted in %q, want the reader's zone", repo.storyZone)
	}
}
