package repositories

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/internal/models"
)

// WeeklySummaryRepository aggregates household activity into weekly counts.
type WeeklySummaryRepository struct {
	pool *pgxpool.Pool
}

// NewWeeklySummaryRepository creates a new WeeklySummaryRepository.
func NewWeeklySummaryRepository(pool *pgxpool.Pool) *WeeklySummaryRepository {
	return &WeeklySummaryRepository{pool: pool}
}

// weeklyEventsCTE is the single definition of "household activity". It is the
// same five-source union the activity feed and the weekly digest job use, so
// the summary screen counts the same kinds of events as the notification that
// opened it (the exact totals can still differ, because the digest's window is
// fixed at job time while the screen's rolls with the request).
//
// $1 group, $2 window start (inclusive), $3 window end (exclusive). Every
// source is read through an index on its household and time, so the cost
// follows the household's activity in the window.
//
// Note on recipes: they are user-scoped, not group-scoped (see migration
// 000001), so a recipe is attributed to every household its author belongs to.
// A recipe written by someone in three households counts once in each. That is
// how the activity feed and the digest have always counted it; changing it here
// alone would desync the screen from the push.
const weeklyEventsCTE = `
	WITH events AS (
		SELECT 'lists' AS category, li.created_at AS at, li.added_by AS user_id
		FROM lists l
		JOIN list_items li ON li.list_id = l.id
		WHERE l.group_id = $1 AND li.created_at >= $2 AND li.created_at < $3
		UNION ALL
		SELECT 'expenses', e.created_at, e.payer_id
		FROM expenses e
		WHERE e.group_id = $1 AND e.created_at >= $2 AND e.created_at < $3
		UNION ALL
		SELECT 'chores', cc.completed_at, cc.completed_by
		FROM chore_completions cc
		WHERE cc.group_id = $1 AND cc.completed_at >= $2 AND cc.completed_at < $3
		UNION ALL
		SELECT 'meals', mp.created_at, mp.cook_user_id
		FROM meal_plans mp
		WHERE mp.group_id = $1 AND mp.created_at >= $2 AND mp.created_at < $3
		UNION ALL
		SELECT 'recipes', rcp.created_at, rcp.user_id
		FROM recipes rcp
		JOIN group_memberships gm ON gm.user_id = rcp.user_id
		WHERE gm.group_id = $1 AND (gm.left_at IS NULL OR rcp.created_at < gm.left_at) AND rcp.created_at >= $2 AND rcp.created_at < $3
	)`

// CountWeeklyEvents reads the household's activity in [start, end) once and
// returns it counted by category, week, day and actor, plus the number of
// current members. currentStart splits the previous week from the current
// one; days are calendar days in zone (an IANA name) and are set for the
// current week only.
//
// The day is the timestamp AT TIME ZONE zone: date_trunc/::date on a bare
// TIMESTAMPTZ would bucket in the Postgres session's TimeZone instead.
func (r *WeeklySummaryRepository) CountWeeklyEvents(
	ctx context.Context, groupID uuid.UUID, start, currentStart, end time.Time, zone string,
) (buckets []models.WeeklyEventBucket, memberCount int, err error) {
	query := weeklyEventsCTE + `
		SELECT m.members, b.category, b.current, b.day, b.user_id, b.n
		FROM (SELECT COUNT(*) AS members FROM group_memberships WHERE group_id = $1 AND left_at IS NULL) m
		LEFT JOIN (
			SELECT category,
				at >= $4 AS current,
				CASE WHEN at >= $4 THEN (at AT TIME ZONE $5::text)::date END AS day,
				user_id,
				COUNT(*) AS n
			FROM events
			GROUP BY 1, 2, 3, 4
		) b ON true
	`
	rows, err := r.pool.Query(ctx, query, groupID, start, end, currentStart, zone)
	if err != nil {
		return nil, 0, fmt.Errorf("query weekly events: %w", err)
	}
	defer rows.Close()

	for rows.Next() {
		var category *string
		var current *bool
		var day *time.Time
		var userID *uuid.UUID
		var n *int
		if err := rows.Scan(&memberCount, &category, &current, &day, &userID, &n); err != nil {
			return nil, 0, fmt.Errorf("scan weekly events: %w", err)
		}
		if category == nil {
			continue // no activity in either week
		}
		b := models.WeeklyEventBucket{Category: *category, Current: *current, UserID: userID, Count: *n}
		if day != nil {
			b.Day = *day
		}
		buckets = append(buckets, b)
	}
	if err := rows.Err(); err != nil {
		return nil, 0, fmt.Errorf("weekly event rows: %w", err)
	}
	return buckets, memberCount, nil
}

// HouseholdTimeZone is the IANA zone a household's days are counted in.
func (r *WeeklySummaryRepository) HouseholdTimeZone(ctx context.Context, groupID uuid.UUID) (string, error) {
	var zone string
	err := r.pool.QueryRow(ctx, `SELECT household_time_zone($1)`, groupID).Scan(&zone)
	return zone, err
}

// LoadWeekStory reads what the household's week comes to (models.WeekStory):
// the seven days before now and the seven from the start of today, with days
// counted in zone (an IANA name).
func LoadWeekStory(ctx context.Context, db DBTX, groupID uuid.UUID, now time.Time, zone string) (models.WeekStory, error) {
	var story models.WeekStory
	err := db.QueryRow(ctx, `
		WITH d AS (SELECT ($2::timestamptz AT TIME ZONE $3)::date AS today)
		SELECT
			(SELECT COUNT(*) FROM chore_completions
			 WHERE group_id = $1 AND completed_at >= $2::timestamptz - INTERVAL '7 days' AND completed_at < $2),
			(SELECT COUNT(*) FROM purchase_history
			 WHERE group_id = $1 AND purchased_at >= $2::timestamptz - INTERVAL '7 days' AND purchased_at < $2),
			(SELECT COUNT(*) FROM meal_plans mp, d
			 WHERE mp.group_id = $1 AND mp.date >= d.today - 7 AND mp.date < d.today),
			(SELECT COUNT(DISTINCT ca.chore_id)
			 FROM chore_assignments ca JOIN chores c ON c.id = ca.chore_id, d
			 WHERE c.group_id = $1 AND c.is_active AND ca.status = 'pending'
			   AND (ca.due_date AT TIME ZONE $3)::date >= d.today
			   AND (ca.due_date AT TIME ZONE $3)::date < d.today + 7),
			(SELECT COUNT(*) FROM meal_plans mp, d
			 WHERE mp.group_id = $1 AND mp.date >= d.today AND mp.date < d.today + 7)
	`, groupID, now, zone).Scan(
		&story.ChoresDone, &story.ItemsBought, &story.MealsHad, &story.ChoresAhead, &story.MealsAhead,
	)
	if err != nil {
		return story, fmt.Errorf("week story: %w", err)
	}
	rows, err := db.Query(ctx, `
		WITH d AS (SELECT ($2::timestamptz AT TIME ZONE $3)::date AS today)
		SELECT r.description, to_char((r.next_due AT TIME ZONE $3)::date, 'YYYY-MM-DD')
		FROM recurring_expenses r, d
		WHERE r.group_id = $1 AND r.is_active
		  AND (r.next_due AT TIME ZONE $3)::date >= d.today
		  AND (r.next_due AT TIME ZONE $3)::date < d.today + 7
		ORDER BY r.next_due, r.description
		LIMIT 3
	`, groupID, now, zone)
	if err != nil {
		return story, fmt.Errorf("week story bills: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var bill models.WeekBill
		if err := rows.Scan(&bill.Name, &bill.Due); err != nil {
			return story, fmt.Errorf("week story bill: %w", err)
		}
		story.BillsAhead = append(story.BillsAhead, bill)
	}
	return story, rows.Err()
}

// WeekStory is LoadWeekStory on the summary's pool.
func (r *WeeklySummaryRepository) WeekStory(ctx context.Context, groupID uuid.UUID, now time.Time, zone string) (models.WeekStory, error) {
	return LoadWeekStory(ctx, r.pool, groupID, now, zone)
}
