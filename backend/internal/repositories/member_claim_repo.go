package repositories

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
	"slices"
)

// MemberClaimRepository stores "That was me" claims (plans/071, D-83) and
// merges a lost guest into the person who came back.
type MemberClaimRepository struct {
	db DBTX
}

// NewMemberClaimRepository creates the repository over a pool or a
// transaction.
func NewMemberClaimRepository(db DBTX) *MemberClaimRepository {
	return &MemberClaimRepository{db: db}
}

// ListMemberStanding reads the household's active members in move-in order
// (GroupRepository.ListMemberStanding).
func (r *MemberClaimRepository) ListMemberStanding(ctx context.Context, groupID uuid.UUID) ([]models.MemberStanding, error) {
	return NewGroupRepository(r.db).ListMemberStanding(ctx, groupID)
}

const memberClaimColumns = `id, group_id, guest_id, claimer_id, created_at, ended_at, COALESCE(outcome, ''), ended_by`

func scanMemberClaim(row pgx.Row) (models.MemberClaim, error) {
	var c models.MemberClaim
	err := row.Scan(&c.ID, &c.GroupID, &c.GuestID, &c.ClaimerID, &c.CreatedAt, &c.EndedAt, &c.Outcome, &c.EndedBy)
	return c, err
}

// OpenClaim returns the open claim on guestID in groupID, or pgx.ErrNoRows.
func (r *MemberClaimRepository) OpenClaim(ctx context.Context, groupID, guestID uuid.UUID) (models.MemberClaim, error) {
	return scanMemberClaim(r.db.QueryRow(ctx, `
		SELECT `+memberClaimColumns+`
		FROM member_claims
		WHERE group_id = $1 AND guest_id = $2 AND ended_at IS NULL`, groupID, guestID))
}

// ListOpenClaims returns the household's open claims, oldest first.
func (r *MemberClaimRepository) ListOpenClaims(ctx context.Context, groupID uuid.UUID) ([]models.MemberClaim, error) {
	rows, err := r.db.Query(ctx, `
		SELECT `+memberClaimColumns+`
		FROM member_claims
		WHERE group_id = $1 AND ended_at IS NULL
		ORDER BY created_at, id`, groupID)
	if err != nil {
		return nil, fmt.Errorf("list open claims: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (models.MemberClaim, error) { return scanMemberClaim(row) })
}

// LastRefusals is when a claim on each guest of groupID was last refused.
func (r *MemberClaimRepository) LastRefusals(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]time.Time, error) {
	rows, err := r.db.Query(ctx, `
		SELECT guest_id, max(ended_at) FROM member_claims
		WHERE group_id = $1 AND outcome = 'refused' AND ended_at IS NOT NULL
		GROUP BY guest_id`, groupID)
	if err != nil {
		return nil, fmt.Errorf("last refusals: %w", err)
	}
	refused := map[uuid.UUID]time.Time{}
	var guest uuid.UUID
	var at time.Time
	_, err = pgx.ForEachRow(rows, []any{&guest, &at}, func() error {
		refused[guest] = at
		return nil
	})
	return refused, err
}

// ClaimNow is a household and the open claim on one of its guests while the
// household is held against every other change of who lives in it.
type ClaimNow struct {
	Members []models.MemberStanding
	// Open is the open claim on the guest, if any.
	Open *models.MemberClaim
	// RefusedAt is when one was last refused, the zero time when none was.
	RefusedAt time.Time
	// GuestSeenAt is when the guest last used the app (else when the account
	// was made); nil for an account that is not a guest.
	GuestSeenAt *time.Time
}

// ClaimChange is what happens to a claim. The zero value changes nothing.
type ClaimChange struct {
	// ClaimedBy opens one.
	ClaimedBy *uuid.UUID
	// Outcome ends the open one (models.ClaimMerged and so on), said by
	// EndedBy; models.ClaimMerged also makes the guest's part of the
	// household the claimer's (merging).
	Outcome string
	EndedBy *uuid.UUID
	// News is the household's feed line about it.
	News *models.HouseholdChange
	// Along is saved with it: the live event that ends the guest's streams.
	Along []trip.Statement
}

// ChangeClaim decides about a claim on guestID and saves it, with everything
// that goes with it or not at all. decide is asked while the household is
// held; its refusal is ChangeClaim's error. It returns the claim it opened.
//
// It takes two round trips: what decide has to know, then the changes with
// their commit.
func (r *MemberClaimRepository) ChangeClaim(ctx context.Context, groupID, guestID uuid.UUID, decide func(ClaimNow) (ClaimChange, error)) (opened models.MemberClaim, err error) {
	var now ClaimNow
	var splits []repeatingSplit
	var rotations []heldRotation
	tx, err := hold(ctx, r.db, []trip.Statement{holdingHousehold(groupID)}, func(tx pgx.Tx) []func(context.Context) error {
		repo := NewMemberClaimRepository(tx)
		return []func(context.Context) error{
			func(ctx context.Context) (err error) {
				now.Members, err = repo.ListMemberStanding(ctx, groupID)
				return err
			},
			func(ctx context.Context) error {
				open, err := repo.OpenClaim(ctx, groupID, guestID)
				if errors.Is(err, pgx.ErrNoRows) {
					return nil
				}
				now.Open = &open
				return err
			},
			func(ctx context.Context) error {
				refused, err := repo.LastRefusals(ctx, groupID)
				now.RefusedAt = refused[guestID]
				return err
			},
			func(ctx context.Context) error {
				err := tx.QueryRow(ctx, `
					SELECT CASE WHEN is_guest THEN COALESCE(guest_last_seen_at, created_at) END
					FROM users WHERE id = $1`, guestID).Scan(&now.GuestSeenAt)
				if errors.Is(err, pgx.ErrNoRows) {
					return nil
				}
				return err
			},
			// What a merge reads before it writes.
			func(ctx context.Context) (err error) {
				splits, err = splitsNaming(ctx, tx, groupID, guestID)
				return err
			},
			func(ctx context.Context) (err error) {
				rotations, err = holdRotations(ctx, tx, "$1", groupID)
				return err
			},
		}
	})
	if err != nil {
		return opened, fmt.Errorf("change claim: %w", err)
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	change, err := decide(now)
	if err != nil {
		return opened, err
	}

	var writes []trip.Statement
	if by := change.ClaimedBy; by != nil {
		writes = append(writes, trip.Statement{SQL: `
			INSERT INTO member_claims (group_id, guest_id, claimer_id)
			VALUES ($1, $2, $3)
			RETURNING ` + memberClaimColumns, Args: []any{groupID, guestID, *by},
			Scan: func(row pgx.Row) (err error) {
				opened, err = scanMemberClaim(row)
				return err
			}}, noticeLetter(LetterClaimTold, groupID, guestID, *by, "13 days"))
	}
	if change.Outcome == models.ClaimMerged {
		merge, err := merging(groupID, guestID, now.Open.ClaimerID, splits)
		if err != nil {
			return opened, err
		}
		writes = append(merge, followingMerge(rotations, now.Members, guestID, now.Open.ClaimerID)...)
	}
	if change.Outcome != "" {
		writes = append(writes, trip.Statement{SQL: `
			UPDATE member_claims SET ended_at = now(), outcome = $2, ended_by = $3
			WHERE id = $1 AND ended_at IS NULL`, Args: []any{now.Open.ID, change.Outcome, change.EndedBy}})
	}
	if change.News != nil {
		writes = append(writes, householdChanged(*change.News))
	}
	if err := trip.Finish(ctx, tx, append(writes, change.Along...)...); err != nil {
		return opened, fmt.Errorf("change claim: %w", err)
	}
	return opened, nil
}

// followingMerge brings the household's rotations in line with a merge, whose
// chores limited to the guest are the claimer's now.
func followingMerge(rotations []heldRotation, before []models.MemberStanding, guestID, claimerID uuid.UUID) []trip.Statement {
	var members []uuid.UUID
	for _, m := range before {
		if m.UserID != guestID {
			members = append(members, m.UserID)
		}
	}
	for i := range rotations {
		if j := slices.Index(rotations[i].allowed, guestID); j >= 0 {
			rotations[i].allowed[j] = claimerID
		}
	}
	return following(rotations, members)
}

// ClaimsToSettle returns the open claims the job looks at now: those older
// than pairAfter (in a household of only the two they complete), and those
// whose guest was seen after the claim was made, or has an account by now. At
// most 200 at a time.
func (r *MemberClaimRepository) ClaimsToSettle(ctx context.Context, now time.Time, pairAfter time.Duration) ([]models.MemberClaim, error) {
	rows, err := r.db.Query(ctx, `
		SELECT `+memberClaimColumns+`
		FROM member_claims mc
		WHERE mc.ended_at IS NULL
		  AND (mc.created_at < $1
		       OR EXISTS (SELECT 1 FROM users u WHERE u.id = mc.guest_id
		                  AND (NOT u.is_guest OR u.guest_last_seen_at > mc.created_at)))
		ORDER BY mc.created_at, mc.id
		LIMIT 200`, now.Add(-pairAfter))
	if err != nil {
		return nil, fmt.Errorf("claims to settle: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (models.MemberClaim, error) { return scanMemberClaim(row) })
}

// ClaimPreview counts what a merge of guestID would move in groupID.
func (r *MemberClaimRepository) ClaimPreview(ctx context.Context, groupID, guestID uuid.UUID) (models.MemberClaimPreview, error) {
	var p models.MemberClaimPreview
	err := r.db.QueryRow(ctx, `
		SELECT
		  (SELECT count(*) FROM list_items li JOIN lists l ON l.id = li.list_id
		    WHERE l.group_id = $1 AND li.added_by = $2 AND li.deleted_at IS NULL),
		  (SELECT count(*) FROM expenses e WHERE e.group_id = $1 AND (e.payer_id = $2 OR e.created_by = $2
		    OR EXISTS (SELECT 1 FROM splits s WHERE s.expense_id = e.id AND s.user_id = $2))),
		  (SELECT count(*) FROM chore_assignments a JOIN chores c ON c.id = a.chore_id
		    WHERE c.group_id = $1 AND a.user_id = $2 AND a.status = 'pending'),
		  (SELECT count(*) FROM recipes WHERE group_id = $1 AND user_id = $2),
		  (SELECT count(*) FROM pinwall_posts WHERE group_id = $1 AND user_id = $2)`,
		groupID, guestID).Scan(&p.Items, &p.Expenses, &p.ChoreTurns, &p.Recipes, &p.Notes)
	return p, err
}

// merging makes guestID's part of groupID claimerID's (plans/071, D-83):
// every row of that household naming the guest names the claimer instead;
// where both are in one expense their shares add up; payments between the two
// are dropped; the claimer keeps the earlier of the two move-in dates; and the
// guest's membership ends as merged. Rows of other households, and the
// guest's own account, are left alone. The transaction holds the household.
//
// Every other member's balance is unchanged, and the claimer's becomes the
// sum of the two: a payment between them cancels out of that sum.
func merging(groupID, guestID, claimerID uuid.UUID, splits []repeatingSplit) ([]trip.Statement, error) {
	if guestID == claimerID {
		return nil, errors.New("merge a member into themselves")
	}
	writes := make([]trip.Statement, 0, len(mergeSteps)+len(splits))
	for _, step := range mergeSteps {
		writes = append(writes, trip.Statement{SQL: "-- " + step.name + step.sql, Args: []any{groupID, guestID, claimerID}})
	}
	for _, rule := range splits {
		raw, err := json.Marshal(MergeSplitInputs(rule.inputs, guestID, claimerID))
		if err != nil {
			return nil, err
		}
		writes = append(writes, trip.Statement{
			SQL: `UPDATE recurring_expenses SET split_inputs = $2 WHERE id = $1`, Args: []any{rule.id, raw},
		})
	}
	return writes, nil
}

// mergeSteps run in order with $1 the household, $2 the guest, $3 the
// claimer; each names all three (Postgres refuses a parameter it cannot
// type).
var mergeSteps = []struct{ name, sql string }{
	// Held before anything moves, so what the guest's phone is saving this
	// moment (a claim on an item, a dinner) lands before and moves too.
	{"both people", `
		SELECT 1 FROM group_memberships
		WHERE group_id = $1 AND user_id IN ($2, $3) ORDER BY id FOR UPDATE`},
	{"list items", `
		UPDATE list_items li SET
		  added_by   = CASE WHEN li.added_by   = $2 THEN $3 ELSE li.added_by END,
		  checked_by = CASE WHEN li.checked_by = $2 THEN $3 ELSE li.checked_by END,
		  claimed_by = CASE WHEN li.claimed_by = $2 THEN $3 ELSE li.claimed_by END
		FROM lists l
		WHERE l.id = li.list_id AND l.group_id = $1
		  AND $2 IN (li.added_by, li.checked_by, li.claimed_by)`},
	// Where both follow a list, the claimer's own row stays.
	{"list follows", `
		WITH moved AS (
		  DELETE FROM list_notification_follows f USING lists l
		  WHERE l.id = f.list_id AND l.group_id = $1 AND f.user_id = $2
		  RETURNING f.list_id, f.opened_at, f.notify)
		INSERT INTO list_notification_follows (list_id, user_id, opened_at, notify)
		SELECT list_id, $3, opened_at, notify FROM moved
		ON CONFLICT (list_id, user_id) DO NOTHING`},
	// Before the shares move, so only expenses the guest was in are marked
	// changed.
	{"expenses", `
		UPDATE expenses SET
		  payer_id   = CASE WHEN payer_id   = $2 THEN $3 ELSE payer_id END,
		  -- created_by is kept only when someone other than the payer added it.
		  created_by = NULLIF(CASE WHEN created_by = $2 THEN $3 ELSE created_by END,
		                      CASE WHEN payer_id   = $2 THEN $3 ELSE payer_id END),
		  updated_at = now()
		WHERE group_id = $1 AND (payer_id = $2 OR created_by = $2
		  OR EXISTS (SELECT 1 FROM splits s WHERE s.expense_id = expenses.id AND s.user_id = $2))`},
	// Shares: where both are in one expense, the claimer's share takes the
	// guest's on top; elsewhere the guest's share becomes theirs.
	{"shares in the same expense", `
		UPDATE splits c SET amount = c.amount + g.amount
		FROM splits g JOIN expenses e ON e.id = g.expense_id
		WHERE e.group_id = $1 AND g.user_id = $2
		  AND c.expense_id = g.expense_id AND c.user_id = $3`},
	{"the guest's doubled shares", `
		DELETE FROM splits g USING expenses e
		WHERE e.id = g.expense_id AND e.group_id = $1 AND g.user_id = $2
		  AND EXISTS (SELECT 1 FROM splits c WHERE c.expense_id = g.expense_id AND c.user_id = $3)`},
	{"shares", `
		UPDATE splits g SET user_id = $3
		FROM expenses e
		WHERE e.id = g.expense_id AND e.group_id = $1 AND g.user_id = $2`},
	// A share is settled when its owner paid. Reading both people keeps an
	// expense the one paid and the other shared right too.
	{"whose own share is paid", `
		UPDATE splits s SET is_settled = (e.payer_id = $3)
		FROM expenses e
		WHERE e.id = s.expense_id AND e.group_id = $1 AND s.user_id = $3
		  AND $2::uuid IS NOT NULL AND s.is_settled <> (e.payer_id = $3)`},
	{"expense history", `
		UPDATE expense_edits SET edited_by = $3 WHERE group_id = $1 AND edited_by = $2`},
	{"deleted expenses", `
		UPDATE expense_deletions SET
		  deleted_by = CASE WHEN deleted_by = $2 THEN $3 ELSE deleted_by END,
		  payer_id   = CASE WHEN payer_id   = $2 THEN $3 ELSE payer_id END
		WHERE group_id = $1 AND $2 IN (deleted_by, payer_id)`},
	{"payments between the two", `
		DELETE FROM settlements
		WHERE group_id = $1
		  AND ((from_user_id = $2 AND to_user_id = $3) OR (from_user_id = $3 AND to_user_id = $2))`},
	{"payments", `
		UPDATE settlements SET
		  from_user_id = CASE WHEN from_user_id = $2 THEN $3 ELSE from_user_id END,
		  to_user_id   = CASE WHEN to_user_id   = $2 THEN $3 ELSE to_user_id END,
		  created_by   = CASE WHEN created_by   = $2 THEN $3 ELSE created_by END
		WHERE group_id = $1 AND $2 IN (from_user_id, to_user_id, created_by)`},
	{"repeating expenses' payer", `
		UPDATE recurring_expenses SET payer_id = $3 WHERE group_id = $1 AND payer_id = $2`},
	{"chore rotations", `
		UPDATE chores SET assignment_config =
		  CASE WHEN $3 = ANY(assignment_config) THEN array_remove(assignment_config, $2)
		       ELSE array_replace(assignment_config, $2, $3) END
		WHERE group_id = $1 AND $2 = ANY(assignment_config)`},
	{"chore turns", `
		UPDATE chore_assignments a SET user_id = $3
		FROM chores c
		WHERE c.id = a.chore_id AND c.group_id = $1 AND a.user_id = $2`},
	{"areas shared", `
		UPDATE chore_assignments a SET shared_with = array_remove(
		  CASE WHEN $3 = ANY(a.shared_with) THEN array_remove(a.shared_with, $2) ELSE array_replace(a.shared_with, $2, $3) END, a.user_id)
		FROM chores c
		WHERE c.id = a.chore_id AND c.group_id = $1 AND c.plan_id IS NOT NULL
		  AND ($2 = ANY(a.shared_with) OR a.user_id = $3 AND $3 = ANY(a.shared_with))`},
	// With both in the plan's order the guest is out of it as anyone who left.
	{"cleaning plans", `
		UPDATE cleaning_plans SET people = array_replace(people, $2, $3)
		WHERE group_id = $1 AND $2 = ANY(people) AND NOT $3 = ANY(people)`},
	{"cleaning swaps", `
		UPDATE cleaning_swaps s SET a = CASE WHEN a = $2 THEN $3 ELSE a END, b = CASE WHEN b = $2 THEN $3 ELSE b END
		FROM cleaning_plans p WHERE p.id = s.plan_id AND p.group_id = $1 AND $2 IN (s.a, s.b)`},
	{"turns passed on", `
		UPDATE chore_assignments a SET handed_from = $3
		FROM chores c
		WHERE c.id = a.chore_id AND c.group_id = $1 AND a.handed_from = $2`},
	{"chores done", `
		UPDATE chore_completions SET completed_by = $3 WHERE group_id = $1 AND completed_by = $2`},
	{"chore ticks", `
		UPDATE chore_subtasks s SET ticked_by = $3
		FROM chores c
		WHERE c.id = s.chore_id AND c.group_id = $1 AND s.ticked_by = $2`},
	{"thanks", `
		WITH moved AS (DELETE FROM chore_thanks WHERE group_id = $1 AND user_id = $2 RETURNING assignment_id, created_at)
		INSERT INTO chore_thanks (assignment_id, user_id, group_id, created_at)
		SELECT assignment_id, $3, $1, created_at FROM moved
		ON CONFLICT DO NOTHING`},
	// Between the two it was thanks for somebody else, and is none now.
	{"thanks to oneself", `
		DELETE FROM chore_thanks t USING chore_completions cc
		WHERE t.group_id = $1 AND $2::uuid IS NOT NULL AND t.user_id = $3
		  AND cc.assignment_id = t.assignment_id AND cc.completed_by = $3`},
	{"chore turn changes", `
		UPDATE chore_turn_changes SET
		  assignee_before = CASE WHEN assignee_before = $2 THEN $3 ELSE assignee_before END,
		  assignee_after  = CASE WHEN assignee_after  = $2 THEN $3 ELSE assignee_after END,
		  changed_by      = CASE WHEN changed_by      = $2 THEN $3 ELSE changed_by END
		WHERE group_id = $1 AND $2 IN (assignee_before, assignee_after, changed_by)`},
	{"time away", `
		UPDATE member_away SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"dinners to cook", `
		UPDATE meal_plans SET cook_user_id = $3 WHERE group_id = $1 AND cook_user_id = $2`},
	{"meals planned", `
		UPDATE meal_plans SET created_by = $3 WHERE group_id = $1 AND created_by = $2`},
	{"cooks", `
		UPDATE recipe_cooks SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"recipes", `
		UPDATE recipes SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"cookbooks", `
		UPDATE collections SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"pinwall notes", `
		UPDATE pinwall_posts SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"attachments", `
		UPDATE attachments SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"sections", `
		WITH moved AS (
		  DELETE FROM household_section_members m USING household_sections s
		  WHERE s.id = m.section_id AND s.group_id = $1 AND m.user_id = $2
		  RETURNING m.section_id)
		INSERT INTO household_section_members (section_id, user_id)
		SELECT section_id, $3 FROM moved
		ON CONFLICT DO NOTHING`},
	{"activity", `
		UPDATE activity_logs SET user_id = $3 WHERE group_id = $1 AND user_id = $2`},
	{"household changes", `
		UPDATE household_changes SET
		  actor_id       = CASE WHEN actor_id       = $2 THEN $3 ELSE actor_id END,
		  target_user_id = CASE WHEN target_user_id = $2 THEN $3 ELSE target_user_id END
		WHERE group_id = $1 AND $2 IN (actor_id, target_user_id)`},
	{"invites", `
		UPDATE group_invites SET created_by = $3 WHERE group_id = $1 AND created_by = $2`},
	{"the household's maker", `
		UPDATE groups SET created_by = $3 WHERE id = $1 AND created_by = $2`},
	{"what the guest asked or did about members", `
		UPDATE group_memberships SET
		  leave_requested_by = CASE WHEN leave_requested_by = $2 THEN $3 ELSE leave_requested_by END,
		  removed_by         = CASE WHEN removed_by         = $2 THEN $3 ELSE removed_by END
		WHERE group_id = $1 AND $2 IN (leave_requested_by, removed_by)`},
	{"move-in date", `
		UPDATE group_memberships c SET first_joined_at =
		  LEAST(COALESCE(c.first_joined_at, c.joined_at), COALESCE(g.first_joined_at, g.joined_at))
		FROM group_memberships g
		WHERE c.group_id = $1 AND c.user_id = $3 AND c.left_at IS NULL
		  AND g.group_id = $1 AND g.user_id = $2`},
	// The guest's own calendars were shared by them, not by the claimer: they
	// go with the membership, as when someone leaves.
	{"calendars the guest shared", `
		DELETE FROM external_calendar_shares s USING external_calendars c
		WHERE c.id = s.calendar_id AND c.user_id = $2 AND s.group_id = $1 AND $3::uuid IS NOT NULL`},
	// What the guest said of another lost guest, the claimer says now; that
	// they were the claimer is settled by this merge.
	{"claims the guest made", `
		UPDATE member_claims SET claimer_id = $3,
		  ended_at = CASE WHEN guest_id = $3 THEN now() END,
		  outcome  = CASE WHEN guest_id = $3 THEN 'withdrawn' END
		WHERE group_id = $1 AND claimer_id = $2 AND ended_at IS NULL`},
	{"the guest's membership", `
		UPDATE group_memberships SET left_at = now(), merged_into = $3
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL`},
}

// repeatingSplit is a repeating expense's chosen split (split_inputs).
type repeatingSplit struct {
	id     uuid.UUID
	inputs []models.RecurringSplitInput
}

// splitsNaming takes the chosen splits of groupID's repeating expenses that
// name userID.
func splitsNaming(ctx context.Context, tx pgx.Tx, groupID, userID uuid.UUID) ([]repeatingSplit, error) {
	rows, err := tx.Query(ctx, `
		SELECT id, split_inputs FROM recurring_expenses
		WHERE group_id = $1 AND split_inputs @> jsonb_build_array(jsonb_build_object('user_id', $2::text))
		ORDER BY id
		FOR UPDATE`, groupID, userID)
	if err != nil {
		return nil, fmt.Errorf("repeating splits: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (s repeatingSplit, err error) {
		var raw []byte
		if err := row.Scan(&s.id, &raw); err != nil {
			return s, err
		}
		if err := json.Unmarshal(raw, &s.inputs); err != nil {
			return s, fmt.Errorf("repeating expense %s split: %w", s.id, err)
		}
		return s, nil
	})
}

// MergeSplitInputs gives guestID's place in a chosen split to claimerID: the
// claimer's own entry takes the guest's amount, shares and percentage on top,
// or, where the claimer had none, the guest's entry becomes theirs. The order
// is kept.
func MergeSplitInputs(inputs []models.RecurringSplitInput, guestID, claimerID uuid.UUID) []models.RecurringSplitInput {
	var guest *models.RecurringSplitInput
	hasClaimer := false
	for i := range inputs {
		switch inputs[i].UserID {
		case guestID:
			g := inputs[i]
			guest = &g
		case claimerID:
			hasClaimer = true
		}
	}
	if guest == nil {
		return inputs
	}
	out := make([]models.RecurringSplitInput, 0, len(inputs))
	for _, in := range inputs {
		switch {
		case in.UserID == guestID && hasClaimer:
			continue
		case in.UserID == guestID:
			in.UserID = claimerID
		case in.UserID == claimerID:
			in.Amount += guest.Amount
			in.Shares += guest.Shares
			in.Percentage += guest.Percentage
		}
		out = append(out, in)
	}
	return out
}

// ShownNames returns each user's shown first name (the placeholder for a
// guest who has none), and the household's name.
func (r *MemberClaimRepository) ShownNames(ctx context.Context, groupID uuid.UUID, ids []uuid.UUID) (map[uuid.UUID]string, string, error) {
	names := map[uuid.UUID]string{}
	var group string
	err := atOnce(ctx, r.db, func(ctx context.Context) error {
		rows, err := r.db.Query(ctx, `SELECT id, btrim(first_name) FROM users WHERE id = ANY($1)`, ids)
		if err != nil {
			return err
		}
		var id uuid.UUID
		var name string
		_, err = pgx.ForEachRow(rows, []any{&id, &name}, func() error {
			names[id] = name
			return nil
		})
		return err
	}, func(ctx context.Context) error {
		return r.db.QueryRow(ctx, `SELECT btrim(name) FROM groups WHERE id = $1`, groupID).Scan(&group)
	})
	return names, group, err
}
