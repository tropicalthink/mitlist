package repositories

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/choreschedule"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// MemberQuestion is whose place in a household is about to change.
type MemberQuestion struct {
	GroupID, UserID uuid.UUID
	// Stay says that their last day is: what their chore turns pass on by is
	// read too.
	Stay bool
}

// HouseholdNow is a household while it is held against every other change of
// who lives in it.
type HouseholdNow struct {
	// Members is who lives there, in move-in order.
	Members []models.MemberStanding
	// Past is the ended membership of whom the question is about, if any.
	Past *models.PastMembership
	// Zone is the household's time zone, for a Stay.
	Zone string
}

// MemberChange is what happens to someone's membership.
type MemberChange struct {
	// Leaves ends it: their chore turns pass on, and what they held for the
	// household is let go. RemovedBy is who removed them, which also ends
	// every invite code that still works; nil when they left.
	Leaves    bool
	RemovedBy *uuid.UUID
	// Returns undoes a removal: they live there again, with the move-in day
	// and stay they had.
	Returns bool
	// Stay sets their last day, or takes it back.
	Stay *Stay
	// News is the household's feed line about it.
	News *models.HouseholdChange
	// Along is saved with it: the live event that ends someone's streams.
	Along []trip.Statement
}

// Stay is a member's last day in a household.
type Stay struct {
	// LeavesOn is nil when they stay for good.
	LeavesOn *time.Time
	// AskedBy is who said that they moved out (D-82), nil when they or
	// someone who may remove them set the day.
	AskedBy *uuid.UUID
	// StillLivesHere says that they said so: nobody may ask again for a
	// while.
	StillLivesHere bool
	// Pass gives their open turns due after LeavesOn to others.
	Pass PickTurns
}

// ChangeMember decides about someone's place in a household and saves it, with
// everything that goes with it or not at all. decide is asked while the
// household is held; its refusal is ChangeMember's error. It returns the
// chores whose turn was passed on because of a Stay.
//
// It takes two round trips, however large the household: what decide has to
// know, then the changes with their commit.
func (r *GroupRepository) ChangeMember(ctx context.Context, q MemberQuestion, decide func(HouseholdNow) (MemberChange, error)) (passed []uuid.UUID, err error) {
	var now HouseholdNow
	if !inGroupScope(ctx, q.GroupID) {
		_, err := decide(now) // a household this caller does not see
		return nil, err
	}
	var turns turnsOf
	var rotations []heldRotation
	tx, err := hold(ctx, r.pool, []trip.Statement{holdingHousehold(q.GroupID)}, func(tx pgx.Tx) []func(context.Context) error {
		repo := NewGroupRepository(tx)
		reads := []func(context.Context) error{
			func(ctx context.Context) (err error) {
				now.Members, err = repo.ListMemberStanding(ctx, q.GroupID)
				return err
			},
			func(ctx context.Context) (err error) {
				now.Past, err = repo.GetPastMembership(ctx, q.GroupID, q.UserID)
				if errors.Is(err, pgx.ErrNoRows) {
					err = nil
				}
				return err
			},
		}
		if q.Stay {
			return append(reads, turns.reads(tx, q.GroupID, q.UserID)...)
		}
		return append(reads, func(ctx context.Context) (err error) {
			rotations, err = holdRotations(ctx, tx, "$1", q.GroupID)
			return err
		})
	})
	if err != nil {
		return nil, fmt.Errorf("change member: %w", err)
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	if turns.household != nil {
		now.Zone = turns.household.Zone
	}
	change, err := decide(now)
	if err != nil {
		return nil, err
	}

	var writes []trip.Statement
	switch {
	case change.Leaves:
		writes = leaving(q.GroupID, q.UserID, change.RemovedBy)
	case change.Returns:
		writes = append(holdingAccount(q.UserID), trip.Statement{SQL: `
			UPDATE group_memberships
			SET left_at = NULL, removed_by = NULL, leaves_on = NULL, leave_reminded_on = NULL,
			    leave_requested_by = NULL, leave_requested_at = NULL
			WHERE group_id = $1 AND user_id = $2`, Args: []any{q.GroupID, q.UserID}})
		writes = append(writes, admitting(rotations, now.Members, q.UserID)...)
	case change.Stay != nil:
		writes = append(writes, staying(q.GroupID, q.UserID, *change.Stay)...)
		if day := change.Stay.LeavesOn; day != nil {
			var give []trip.Statement
			turns.household.LeavingOn(q.UserID, *day)
			if passed, give, err = turns.pass(q.GroupID, q.UserID, models.HandedLeaving, change.Stay.Pass); err != nil {
				return nil, err
			}
			writes = append(writes, give...)
		}
	}
	if change.News != nil {
		writes = append(writes, householdChanged(*change.News))
	}
	if err := trip.Finish(ctx, tx, append(writes, change.Along...)...); err != nil {
		return nil, fmt.Errorf("change member: %w", err)
	}
	return passed, nil
}

// leaving ends the active membership of userID, who lives there, in a
// transaction that holds the household.
func leaving(groupID, userID uuid.UUID, removedBy *uuid.UUID) []trip.Statement {
	gone := []EndedMembership{{GroupID: groupID, UserID: userID}}
	writes := []trip.Statement{{
		SQL:  endingMemberships(`group_id = $1 AND user_id = $2`) + ` SELECT 1`,
		Args: []any{groupID, userID},
	}}
	writes = append(writes, passingOnFormerMembersTurns(groupID)...)
	writes = append(writes, releasingHolds(gone)...)
	if removedBy != nil {
		writes = append(writes, trip.Statement{
			SQL:  `UPDATE group_memberships SET removed_by = $3 WHERE group_id = $1 AND user_id = $2`,
			Args: []any{groupID, userID, *removedBy},
		}, trip.Statement{
			// Any code they made, or still have in their messages, would let
			// them straight back in. The codes stay, so a preview of one
			// still names the household and says it has expired.
			SQL:  `UPDATE group_invites SET expires_at = now() WHERE group_id = $1 AND expires_at > now()`,
			Args: []any{groupID},
		})
	}
	return writes
}

func staying(groupID, userID uuid.UUID, s Stay) []trip.Statement {
	// A changed day is reminded again.
	writes := []trip.Statement{{SQL: `
		UPDATE group_memberships
		SET leaves_on = $3::date, leave_reminded_on = NULL,
		    leave_requested_by = $4, leave_requested_at = CASE WHEN $4::uuid IS NOT NULL THEN now() END,
		    leave_contested_at = CASE WHEN $5 THEN now() ELSE leave_contested_at END
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL`,
		Args: []any{groupID, userID, s.LeavesOn, s.AskedBy, s.StillLivesHere}}}
	if s.AskedBy != nil {
		writes = append(writes, noticeLetter(LetterMovedOut, groupID, userID, *s.AskedBy, "6 days"))
	}
	return writes
}

// heldRotation is a chore's rotation, held, with the members it is limited to
// (none: everyone).
type heldRotation struct {
	models.ChoreRotationState
	allowed []uuid.UUID
}

// holdRotations takes the rotations of the household that group, an SQL
// expression over arg ($1), names; each chore before its rotation, as
// deleting a chore does.
func holdRotations(ctx context.Context, tx pgx.Tx, group string, arg any) ([]heldRotation, error) {
	rows, err := tx.Query(ctx, `
		SELECT s.id, s.chore_id, s.member_order, s.current_index, c.assignment_config
		FROM chore_rotation_states s
		JOIN chores c ON c.id = s.chore_id
		WHERE c.group_id = `+group+`
		ORDER BY s.id
		FOR KEY SHARE OF c FOR UPDATE OF s`, arg)
	if err != nil {
		return nil, fmt.Errorf("hold rotations: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (h heldRotation, err error) {
		err = row.Scan(&h.ID, &h.ChoreID, &h.MemberOrder, &h.CurrentIndex, &h.allowed)
		return h, err
	})
}

// admitting lets someone who moves in into the household's rotations, whose
// members were before, so a chore made before they came still reaches them.
func admitting(rotations []heldRotation, before []models.MemberStanding, userID uuid.UUID) []trip.Statement {
	members := make([]uuid.UUID, 0, len(before)+1)
	for _, m := range before {
		members = append(members, m.UserID)
	}
	return following(rotations, append(members, userID))
}

// following brings rotations in line with who lives there now.
func following(rotations []heldRotation, members []uuid.UUID) (writes []trip.Statement) {
	slices.SortFunc(members, func(a, b uuid.UUID) int { return slices.Compare(a[:], b[:]) })
	for _, r := range rotations {
		order, index := choreschedule.Reconcile(r.MemberOrder, r.CurrentIndex, choreschedule.Eligible(members, r.allowed))
		if index == r.CurrentIndex && slices.Equal(order, r.MemberOrder) {
			continue
		}
		writes = append(writes, trip.Statement{
			SQL:  `UPDATE chore_rotation_states SET member_order = $2, current_index = $3 WHERE id = $1`,
			Args: []any{r.ID, order, index},
		})
	}
	return writes
}

// holdingAccount keeps an account from being deleted until the commit, or
// refuses with ErrAccountDeleted when it was. Deleting ends the memberships
// there are: one made just after would stay for good, a housemate without a
// name nobody can reach.
func holdingAccount(userID uuid.UUID) []trip.Statement {
	return []trip.Statement{
		{SQL: `SELECT 1 FROM users WHERE id = $1 FOR KEY SHARE`, Args: []any{userID}},
		trip.Check(ErrAccountDeleted, `EXISTS (SELECT 1 FROM users WHERE id = $1 AND deleted_at IS NULL)`, userID),
	}
}

// InvitedInto is the household that an invite code opens, held.
type InvitedInto struct {
	Invite  models.GroupInvite
	Members []models.MemberStanding
}

// Joined is the household someone has just joined.
type Joined struct {
	Group *models.Group
	// OpenListID is its newest list that is not archived, nil when it has
	// none: where the person who joined is taken (D-79).
	OpenListID *uuid.UUID
	// Before is when they moved in, for someone who lived there already (may
	// answered ErrMembershipExists) and joined nothing now.
	Before *time.Time
}

// Join makes userID a member of the household that code (long or spoken, in
// its written case) opens, if may lets them; pgx.ErrNoRows when it opens
// none. The household is held from may's count to the commit, so two people
// joining at once cannot both take its last free seat.
func (r *GroupRepository) Join(ctx context.Context, code string, userID uuid.UUID, may func(InvitedInto) error) (*Joined, error) {
	const household = `(SELECT group_id FROM group_invites WHERE code = $1 OR spoken_code = $1 LIMIT 1)`
	var into InvitedInto
	var invite *models.GroupInvite
	var rotations []heldRotation
	lock := trip.Statement{SQL: `SELECT 1 FROM groups WHERE id = ` + household + ` FOR UPDATE`, Args: []any{code}}
	tx, err := hold(ctx, r.pool, []trip.Statement{lock}, func(tx pgx.Tx) []func(context.Context) error {
		return []func(context.Context) error{
			func(ctx context.Context) (err error) {
				invite, err = NewGroupRepository(tx).GetInviteByCode(ctx, code)
				if errors.Is(err, pgx.ErrNoRows) {
					err = nil
				}
				return err
			},
			func(ctx context.Context) (err error) {
				into.Members, err = memberStanding(ctx, tx, household, code)
				return err
			},
			func(ctx context.Context) (err error) {
				rotations, err = holdRotations(ctx, tx, household, code)
				return err
			},
		}
	})
	if err != nil {
		return nil, fmt.Errorf("join: %w", err)
	}
	defer tx.Rollback(context.WithoutCancel(ctx)) //nolint:errcheck // rollback after commit is a no-op
	if invite == nil {
		return nil, pgx.ErrNoRows
	}
	into.Invite = *invite
	joined := Joined{Group: &models.Group{}}
	var writes []trip.Statement
	switch err := may(into); {
	case err == nil:
		insert, args := insertingMembership(&models.GroupMembership{GroupID: invite.GroupID, UserID: userID, Role: "member"})
		writes = append(append(holdingAccount(userID), trip.Statement{SQL: insert, Args: args}), admitting(rotations, into.Members, userID)...)
	case errors.Is(err, ErrMembershipExists):
		writes = []trip.Statement{{
			SQL:  `SELECT joined_at FROM group_memberships WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL`,
			Args: []any{invite.GroupID, userID},
			Scan: func(row pgx.Row) error { return row.Scan(&joined.Before) },
		}}
	default:
		return nil, err
	}
	writes = append(writes, trip.Statement{
		SQL: groupByID, Args: []any{invite.GroupID},
		Scan: func(row pgx.Row) error { return scanGroup(row, joined.Group) },
	}, trip.Statement{
		SQL: newestOpenList, Args: []any{invite.GroupID},
		Scan: func(row pgx.Row) error { return row.Scan(&joined.OpenListID) },
	})
	if err := trip.Finish(ctx, tx, writes...); err != nil {
		return nil, fmt.Errorf("join: %w", err)
	}
	return &joined, nil
}
