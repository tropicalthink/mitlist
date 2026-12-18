package jobs

import (
	"context"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// stayReminderDays is how many days before a temporary member's last day
// they, and the housemates they would settle with, are reminded to settle up.
const stayReminderDays = 3

// MemberStays looks after temporary members (D-62): a few days before a
// member's last day it reminds them and the housemates the Money tab would
// have them settle with (nobody when their balance is even), in the
// household's morning; once the day is over in the household it ends the
// membership the way leaving does (repositories.EndFinishedStays), so their
// balance stays and can be settled, their turns pass on and what they held
// is let go. Runs hourly.
type MemberStays struct {
	db         repositories.DBTX
	dispatcher NotificationDispatcher // nil sends no reminders
	hub        *sse.Hub
	log        *logger.Logger
}

// NewMemberStays creates the job.
func NewMemberStays(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *MemberStays {
	return &MemberStays{db: db, dispatcher: dispatcher, log: log}
}

// SetHub gives the job the hub that tells households someone left.
func (j *MemberStays) SetHub(h *sse.Hub) { j.hub = h }

// Run runs the job now.
func (j *MemberStays) Run() { j.RunAt(time.Now()) }

// RunAt runs the job as if the time were now.
func (j *MemberStays) RunAt(now time.Time) {
	if j.db == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	j.remind(ctx, now)
	j.end(ctx, now)
}

func (j *MemberStays) remind(ctx context.Context, now time.Time) {
	if j.dispatcher == nil {
		return
	}
	due, err := repositories.ClaimStayReminders(ctx, j.db, now, stayReminderDays,
		householdtime.MorningHour, householdtime.MorningHour+choreReminderWindow-1)
	if err != nil {
		j.log.WithError(err).Error().Msg("claim stay reminders failed")
		return
	}
	finance := repositories.NewFinanceRepo(j.db)
	for _, stay := range due {
		balances, err := finance.GetGroupBalanceAggregates(ctx, stay.GroupID)
		if err != nil {
			j.log.WithError(err).Error().Str("group_id", stay.GroupID.String()).Msg("stay reminder balances failed")
			j.release(ctx, stay)
			continue
		}
		partners := services.SettleUpPartners(balances, stay.UserID)
		if len(partners) == 0 {
			continue
		}
		dedupe := "stay-ending:" + stay.UserID.String() + ":" + stay.GroupID.String() + ":" + stay.LeavesOn.Format(time.DateOnly)
		you := models.NotificationPayload{
			Screen:    models.ScreenSettlements,
			GroupID:   stay.GroupID.String(),
			DedupeKey: dedupe,
			Copy: models.NewNotificationCopy(models.NotificationTemplateStayEndingYou,
				map[string]string{"group_name": stay.GroupName}),
		}
		if !j.send(ctx, []uuid.UUID{stay.UserID}, stay.GroupID, "Settle up before you go",
			"Your stay in "+stay.GroupName+" ends soon. Check your balance and settle up.", you) {
			j.release(ctx, stay)
			continue
		}
		partners, err = livingHere(ctx, j.db, stay.GroupID, partners)
		if err != nil {
			j.log.WithError(err).Error().Str("group_id", stay.GroupID.String()).Msg("stay reminder housemates failed")
			j.release(ctx, stay)
			continue
		}
		if len(partners) == 0 {
			continue
		}
		housemates := you
		housemates.DedupeKey = dedupe + ":housemates"
		housemates.Copy = models.NewNotificationCopy(models.NotificationTemplateStayEndingHousemate,
			map[string]string{"actor_name": stay.LeaverName, "group_name": stay.GroupName})
		if !j.send(ctx, partners, stay.GroupID, "Settle up with "+stay.LeaverName,
			stay.LeaverName+" leaves "+stay.GroupName+" soon. Settle up before they go.", housemates) {
			j.release(ctx, stay)
		}
	}
}

// release hands back a claimed reminder that could not be sent, so a later
// run in the household's morning tries it again. What did go out is not sent
// twice: each reminder carries a dedupe key.
func (j *MemberStays) release(ctx context.Context, stay repositories.StayReminder) {
	if _, err := j.db.Exec(ctx, `UPDATE group_memberships SET leave_reminded_on = NULL
		WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL AND leave_reminded_on = $3`,
		stay.GroupID, stay.UserID, stay.LeavesOn); err != nil {
		j.log.WithError(err).Error().Str("group_id", stay.GroupID.String()).Msg("stay reminder release failed")
	}
}

// livingHere keeps the people of ids who still live in the household: a
// balance can pair the leaver with someone who has already moved out, who
// is no housemate to remind.
func livingHere(ctx context.Context, db repositories.DBTX, groupID uuid.UUID, ids []uuid.UUID) ([]uuid.UUID, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	rows, err := db.Query(ctx, `SELECT user_id FROM group_memberships
		WHERE group_id = $1 AND user_id = ANY($2) AND left_at IS NULL`, groupID, ids)
	if err != nil {
		return nil, err
	}
	living, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return nil, err
	}
	kept := ids[:0:0]
	for _, id := range ids {
		if slices.Contains(living, id) {
			kept = append(kept, id)
		}
	}
	return kept, nil
}

func (j *MemberStays) send(ctx context.Context, to []uuid.UUID, groupID uuid.UUID, title, body string, payload models.NotificationPayload) bool {
	if err := j.dispatcher.DispatchToUsers(ctx, to, groupID, models.NotificationTypeStayEnding, title, body, payload); err != nil {
		j.log.WithError(err).Warn().Str("group_id", groupID.String()).Msg("stay reminder not sent")
		return false
	}
	return true
}

func (j *MemberStays) end(ctx context.Context, now time.Time) {
	tx, err := j.db.Begin(ctx)
	if err != nil {
		j.log.WithError(err).Error().Msg("begin ending stays failed")
		return
	}
	defer tx.Rollback(ctx)
	left, err := repositories.EndFinishedStays(ctx, tx, now)
	if err != nil {
		j.log.WithError(err).Error().Msg("ending stays failed")
		return
	}
	if len(left) == 0 {
		return
	}
	if err := tx.Commit(ctx); err != nil {
		j.log.WithError(err).Error().Msg("commit ended stays failed")
		return
	}
	services.PublishMembersLeft(j.hub, left)
	j.log.Info().Int("members", len(left)).Msg("temporary members' stays ended")
}
