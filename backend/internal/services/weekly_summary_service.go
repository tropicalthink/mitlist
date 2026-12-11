package services

import (
	"context"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
)

// WeeklySummaryRepo is the repository surface the weekly summary needs.
type WeeklySummaryRepo interface {
	CountWeeklyEvents(ctx context.Context, groupID uuid.UUID, start, currentStart, end time.Time, zone string) ([]models.WeeklyEventBucket, int, error)
	HouseholdTimeZone(ctx context.Context, groupID uuid.UUID) (string, error)
	WeekStory(ctx context.Context, groupID uuid.UUID, now time.Time, zone string) (models.WeekStory, error)
}

// WeeklySummaryService builds the household's week-over-week activity summary.
type WeeklySummaryService struct {
	repo      WeeklySummaryRepo
	groupRepo GroupMembershipChecker
	// now is injectable so tests can pin the week boundaries.
	now func() time.Time
}

// NewWeeklySummaryService creates a new WeeklySummaryService.
func NewWeeklySummaryService(repo WeeklySummaryRepo, groupRepo GroupMembershipChecker) *WeeklySummaryService {
	return &WeeklySummaryService{repo: repo, groupRepo: groupRepo, now: time.Now}
}

// weekWindow is the reporting period length. The digest job runs every seven
// days and reports the seven days behind it; the screen must agree.
const weekWindow = 7 * 24 * time.Hour

// GetWeeklySummary returns the last seven days of household activity compared
// against the seven days before that.
//
// zone is the IANA zone whose calendar days the daily sparkline counts in,
// the reader's device zone; empty means the household's. A zone, unlike a
// fixed UTC offset, keeps every day right across a daylight-saving change.
func (s *WeeklySummaryService) GetWeeklySummary(
	ctx context.Context, user *models.User, groupID uuid.UUID, zone string,
) (*models.WeeklySummary, error) {
	if err := requireGroupMember(ctx, s.groupRepo, groupID, user.ID); err != nil {
		return nil, err
	}
	if !householdtime.Valid(zone) {
		household, err := s.repo.HouseholdTimeZone(ctx, groupID)
		if err != nil {
			return nil, err
		}
		zone = household
	}

	end := s.now().UTC()
	currentStart := end.Add(-weekWindow)
	start := currentStart.Add(-weekWindow)

	buckets, memberCount, err := s.repo.CountWeeklyEvents(ctx, groupID, start, currentStart, end, zone)
	if err != nil {
		return nil, err
	}

	// Meal plans carry a nullable cook_user_id: an unassigned meal has no
	// actor, so it counts toward its category but not toward anyone's "mine"
	// or the active members.
	summary := &models.WeeklySummary{
		GroupID:     groupID.String(),
		PeriodStart: currentStart,
		PeriodEnd:   end,
		MemberCount: memberCount,
	}
	byCategory := make(map[string]models.WeeklyCategoryCount)
	byDay := make(map[time.Time]int)
	active := make(map[uuid.UUID]struct{})
	for _, b := range buckets {
		c := byCategory[b.Category]
		c.Category = b.Category
		mine := b.UserID != nil && *b.UserID == user.ID
		if b.Current {
			c.Count += b.Count
			byDay[b.Day] += b.Count
			if mine {
				c.Mine += b.Count
				summary.Mine += b.Count
			}
			if b.UserID != nil {
				active[*b.UserID] = struct{}{}
			}
		} else {
			c.Previous += b.Count
			if mine {
				summary.MinePrevious += b.Count
			}
		}
		byCategory[b.Category] = c
	}
	categories := make([]models.WeeklyCategoryCount, 0, len(byCategory))
	for _, c := range byCategory {
		categories = append(categories, c)
	}
	days := make([]models.WeeklyDayCount, 0, len(byDay))
	for day, n := range byDay {
		days = append(days, models.WeeklyDayCount{Date: day, Count: n})
	}
	summary.Categories = orderCategories(categories)
	summary.Days = padDays(days, end, householdtime.Location(zone))
	summary.ActiveMembers = len(active)
	for _, c := range summary.Categories {
		summary.Total += c.Count
		summary.Previous += c.Previous
	}
	story, err := s.repo.WeekStory(ctx, groupID, end, zone)
	if err != nil {
		return nil, err
	}
	summary.Story = &story
	return summary, nil
}

// orderCategories returns every known category in display order, filling in
// zeroes for the ones the query returned no row for. The client can then render
// a stable list without special-casing absent keys.
func orderCategories(found []models.WeeklyCategoryCount) []models.WeeklyCategoryCount {
	byKey := make(map[string]models.WeeklyCategoryCount, len(found))
	for _, c := range found {
		byKey[c.Category] = c
	}
	out := make([]models.WeeklyCategoryCount, 0, len(models.WeeklyCategoryOrder))
	for _, key := range models.WeeklyCategoryOrder {
		if c, ok := byKey[key]; ok {
			out = append(out, c)
			continue
		}
		out = append(out, models.WeeklyCategoryCount{Category: key})
	}
	return out
}

// padDays expands the sparse per-day rows into exactly seven consecutive days
// ending today (in loc, the reader's zone), oldest first. A quiet day must render as
// a zero-height bar rather than shifting the chart, so the gaps are filled here
// and not in the UI.
//
// The rolling [end-7d, end) window touches up to eight calendar days; the
// oldest, partial one is dropped so the chart always ends on today. Its events
// still count toward Total, so the bars can sum to slightly less than the
// headline.
func padDays(found []models.WeeklyDayCount, end time.Time, loc *time.Location) []models.WeeklyDayCount {
	byDay := make(map[string]int, len(found))
	for _, d := range found {
		byDay[d.Date.Format("2006-01-02")] = d.Count
	}

	last := end.In(loc)
	first := time.Date(last.Year(), last.Month(), last.Day(), 0, 0, 0, 0, loc).AddDate(0, 0, -6)

	out := make([]models.WeeklyDayCount, 0, 7)
	for i := 0; i < 7; i++ {
		day := first.AddDate(0, 0, i)
		out = append(out, models.WeeklyDayCount{
			Date:  day,
			Count: byDay[day.Format("2006-01-02")],
		})
	}
	return out
}
