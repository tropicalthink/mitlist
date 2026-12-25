package services

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
)

// "That was me" (plans/071, D-83): someone who came back says a lost guest was
// them. One other member's yes completes it at once; in a household of only
// the two it completes after claimPairAfter with no sign of the guest. Any
// sign of the guest ends it, nobody answering ends it after claimLapseAfter,
// and a "No" keeps that guest from being claimed for claimRefusedQuiet.
const (
	// claimGuestUnseen is how long a guest's last use must be behind them.
	// guest_last_seen_at is written at most once an hour, so two hours
	// behind means at least an hour of real silence (D-83: an hour).
	claimGuestUnseen  = 2 * time.Hour
	claimPairAfter    = 24 * time.Hour
	claimLapseAfter   = 14 * 24 * time.Hour
	claimRefusedQuiet = 30 * 24 * time.Hour
)

// Reasons a claim is refused (the error answer's "reason").
const (
	ReasonNotAGuest       = "not_a_guest"
	ReasonSeenRecently    = "seen_recently"
	ReasonAlreadyClaimed  = "already_claimed"
	ReasonClaimedRecently = "claimed_recently"
	ReasonNotClaimed      = "not_claimed"
	ReasonGuestReturned   = "guest_returned"
)

type memberClaimBalances interface {
	GetGroupBalanceAggregates(ctx context.Context, groupID uuid.UUID) ([]models.BalanceAggregate, error)
}

type memberClaimGroups interface {
	GetGroupByID(ctx context.Context, id uuid.UUID) (*models.Group, error)
}

// MemberClaimService runs "That was me".
type MemberClaimService struct {
	repo         *repositories.MemberClaimRepository
	balances     memberClaimBalances
	groups       memberClaimGroups
	memberOrders memberOrderSyncer
	dispatcher   NotificationDispatcher
	hub          *sse.Hub
	now          func() time.Time
}

// NewMemberClaimService creates the service.
func NewMemberClaimService(repo *repositories.MemberClaimRepository, balances memberClaimBalances, groups memberClaimGroups) *MemberClaimService {
	return &MemberClaimService{repo: repo, balances: balances, groups: groups, now: time.Now}
}

// SetHub sets the household event hub.
func (s *MemberClaimService) SetHub(h *sse.Hub) { s.hub = h }

// SetDispatcher lets a claim ask the housemates and tell the guest.
func (s *MemberClaimService) SetDispatcher(d NotificationDispatcher) { s.dispatcher = d }

// SetMemberOrderSyncer lets chore rotations follow a merge.
func (s *MemberClaimService) SetMemberOrderSyncer(m memberOrderSyncer) { s.memberOrders = m }

// claimRefusal says why reader may not claim guest now, nil when they may.
func (s *MemberClaimService) claimRefusal(ctx context.Context, repo *repositories.MemberClaimRepository, st standing, reader, groupID, guestID uuid.UUID) error {
	if reader == guestID {
		return &api.ValidationError{Field: "user_id", Message: "you cannot say you were yourself"}
	}
	if st.rank(reader) < 0 {
		return &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	g, ok := st.member(guestID)
	if !ok {
		return &api.NotFoundError{Resource: "membership"}
	}
	if !g.IsGuest {
		return &api.ConflictError{Reason: ReasonNotAGuest, Message: "only a guest account can be claimed; anyone else can sign in"}
	}
	if g.LastSeenAt == nil || st.now.Sub(*g.LastSeenAt) < claimGuestUnseen {
		return &api.ConflictError{Reason: ReasonSeenRecently, Message: "this guest was using mitlist in the last hour"}
	}
	if _, err := repo.OpenClaim(ctx, groupID, guestID); err == nil {
		return &api.ConflictError{Reason: ReasonAlreadyClaimed, Message: "someone has already said this was them"}
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return err
	}
	refused, err := repo.LastRefusedAt(ctx, groupID, guestID)
	if err != nil {
		return err
	}
	if refused != nil && st.now.Sub(*refused) < claimRefusedQuiet {
		return &api.ConflictError{Reason: ReasonClaimedRecently, Message: "a housemate said no to this recently"}
	}
	return nil
}

// pairOnly reports whether the claimer and the guest are the only people
// living there.
func pairOnly(st standing, c models.MemberClaim) bool {
	return len(st.members) == 2 && st.rank(c.ClaimerID) >= 0 && st.rank(c.GuestID) >= 0
}

// ListClaims answers GET /groups/{id}/claims for reader.
func (s *MemberClaimService) ListClaims(ctx context.Context, reader, groupID uuid.UUID) (models.MemberClaims, error) {
	out := models.MemberClaims{Claims: []models.MemberClaimView{}, Claimable: []uuid.UUID{}}
	members, err := s.repo.ListMemberStanding(ctx, groupID)
	if err != nil {
		return out, err
	}
	st := newStanding(members, s.now())
	if st.rank(reader) < 0 {
		return out, &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	claims, err := s.repo.ListOpenClaims(ctx, groupID)
	if err != nil {
		return out, err
	}
	for _, c := range claims {
		// The guest has used the app since: it was not them. The job ends
		// it; until then nobody is asked about it.
		if g, ok := st.member(c.GuestID); ok && guestReturned(g.LastSeenAt, c) {
			continue
		}
		v := models.MemberClaimView{
			GuestID: c.GuestID, ClaimerID: c.ClaimerID, CreatedAt: c.CreatedAt,
			LapsesAt:    c.CreatedAt.Add(claimLapseAfter),
			CanConfirm:  reader != c.ClaimerID && reader != c.GuestID && !pairOnly(st, c),
			CanRefuse:   reader != c.ClaimerID,
			CanWithdraw: reader == c.ClaimerID,
		}
		if pairOnly(st, c) {
			at := c.CreatedAt.Add(claimPairAfter)
			v.CompletesAt = &at
		}
		out.Claims = append(out.Claims, v)
	}
	for _, m := range st.members {
		if !m.IsGuest || m.UserID == reader {
			continue
		}
		if s.claimRefusal(ctx, s.repo, st, reader, groupID, m.UserID) == nil {
			out.Claimable = append(out.Claimable, m.UserID)
		}
	}
	return out, nil
}

// Preview answers GET /groups/{id}/members/{guest}/claim: what a merge of
// guestID would move to the claimer (the open claim's, else the reader).
func (s *MemberClaimService) Preview(ctx context.Context, reader, groupID, guestID uuid.UUID) (models.MemberClaimPreview, error) {
	members, err := s.repo.ListMemberStanding(ctx, groupID)
	if err != nil {
		return models.MemberClaimPreview{}, err
	}
	st := newStanding(members, s.now())
	if st.rank(reader) < 0 {
		return models.MemberClaimPreview{}, &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	guest, ok := st.member(guestID)
	if !ok {
		return models.MemberClaimPreview{}, &api.NotFoundError{Resource: "membership"}
	}
	claimer := reader
	var completesAt *time.Time
	if open, err := s.repo.OpenClaim(ctx, groupID, guestID); err == nil {
		claimer = open.ClaimerID
		if pairOnly(st, open) {
			at := open.CreatedAt.Add(claimPairAfter)
			completesAt = &at
		}
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return models.MemberClaimPreview{}, err
	} else if reader != guestID && pairOnly(st, models.MemberClaim{ClaimerID: reader, GuestID: guestID}) {
		// Nobody else lives there to confirm it: said before the claim, it
		// would complete on its own after a day.
		at := s.now().Add(claimPairAfter)
		completesAt = &at
	}
	p, err := s.repo.ClaimPreview(ctx, groupID, guestID)
	if err != nil {
		return p, err
	}
	p.GuestID, p.ClaimerID, p.CompletesAt = guestID, claimer, completesAt
	p.MovedInAt = guest.MovedInAt
	if c, ok := st.member(claimer); ok && c.MovedInAt.Before(p.MovedInAt) {
		p.MovedInAt = c.MovedInAt
	}
	aggregates, err := s.balances.GetGroupBalanceAggregates(ctx, groupID)
	if err != nil {
		return p, err
	}
	for _, a := range aggregates {
		if a.UserID == guestID {
			p.Balance = (a.ExpensePaid + a.SettledOut) - (a.SplitOwed + a.SettledIn)
		}
	}
	if g, err := s.groups.GetGroupByID(ctx, groupID); err == nil {
		p.Currency = g.Currency
	}
	return p, nil
}

// Claim is reader saying guestID was them. In a household of only the two
// it completes after a day with no sign of the guest; otherwise it waits for
// a housemate (Confirm).
func (s *MemberClaimService) Claim(ctx context.Context, reader, groupID, guestID uuid.UUID) (models.MemberClaimView, error) {
	var view models.MemberClaimView
	var housemates []uuid.UUID
	err := s.repo.WithTx(ctx, func(repo *repositories.MemberClaimRepository) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		members, err := repo.ListMemberStanding(ctx, groupID)
		if err != nil {
			return err
		}
		st := newStanding(members, s.now())
		if err := s.claimRefusal(ctx, repo, st, reader, groupID, guestID); err != nil {
			return err
		}
		c, err := repo.CreateClaim(ctx, groupID, guestID, reader)
		if err != nil {
			return err
		}
		view = models.MemberClaimView{GuestID: guestID, ClaimerID: reader, CreatedAt: c.CreatedAt,
			LapsesAt: c.CreatedAt.Add(claimLapseAfter), CanWithdraw: true}
		if pairOnly(st, c) {
			at := c.CreatedAt.Add(claimPairAfter)
			view.CompletesAt = &at
		}
		for _, m := range st.members {
			if m.UserID != reader && m.UserID != guestID {
				housemates = append(housemates, m.UserID)
			}
		}
		target := guestID
		return repo.InsertHouseholdChange(ctx, models.HouseholdChange{
			GroupID: groupID, Kind: models.HouseholdChangeMemberClaimed, ActorID: reader, TargetUserID: &target,
		})
	})
	if err != nil {
		return view, err
	}
	s.publishClaimChanged(groupID)
	if err := s.tellClaim(ctx, groupID, reader, guestID, housemates); err != nil {
		// Its letter (CreateClaim) says it again in a minute.
		log.Warn().Err(err).Str("group_id", groupID.String()).Msg("claim notices not sent yet")
	}
	return view, nil
}

// TellClaimAgain is tellClaim for a letter, a minute after the claim: said
// again after a crash, everyone still gets one notification.
func (s *MemberClaimService) TellClaimAgain(ctx context.Context, groupID, claimerID, guestID uuid.UUID) error {
	open, err := s.repo.OpenClaim(ctx, groupID, guestID)
	if errors.Is(err, pgx.ErrNoRows) || err == nil && open.ClaimerID != claimerID {
		return nil
	}
	if err != nil {
		return err
	}
	members, err := s.repo.ListMemberStanding(ctx, groupID)
	if err != nil {
		return err
	}
	var housemates []uuid.UUID
	for _, m := range members {
		if m.UserID != claimerID && m.UserID != guestID {
			housemates = append(housemates, m.UserID)
		}
	}
	return s.tellClaim(ctx, groupID, claimerID, guestID, housemates)
}

// tellClaim asks the other housemates whether the guest was the claimer, and
// tells the guest, whose next use of the app ends the claim.
func (s *MemberClaimService) tellClaim(ctx context.Context, groupID, claimerID, guestID uuid.UUID, housemates []uuid.UUID) error {
	if s.dispatcher == nil {
		return nil
	}
	ctx = context.WithoutCancel(ctx)
	names, group, err := s.repo.ShownNames(ctx, groupID, []uuid.UUID{claimerID, guestID})
	if err != nil {
		return err
	}
	var failed []error
	claimer, guest := names[claimerID], names[guestID]
	if claimer == "" {
		claimer = "Someone"
	}
	if guest == "" {
		guest = "a guest"
	}
	if group == "" {
		group = "your household"
	}
	key := "member-claim:" + groupID.String() + ":" + guestID.String() + ":" + claimerID.String()
	if len(housemates) > 0 {
		payload := models.NotificationPayload{
			Screen: models.ScreenHouseholdHub, GroupID: groupID.String(), ActorName: claimer, DedupeKey: key,
			Copy: models.NewNotificationCopy(models.NotificationTemplateMemberClaimAsked, map[string]string{
				"actor_name": claimer, "guest_name": guest, "group_name": group,
			}),
		}
		title := "Was " + guest + " " + claimer + "?"
		body := claimer + " says the guest account " + guest + " in " + group + " was theirs, on another phone. Say whether that's right in the household settings."
		if err := s.dispatcher.DispatchToUsers(ctx, housemates, groupID, models.NotificationTypeMemberClaim, title, body, payload); err != nil {
			failed = append(failed, err)
		}
	}
	payload := models.NotificationPayload{
		Screen: models.ScreenHouseholdHub, GroupID: groupID.String(), ActorName: claimer, DedupeKey: key + ":you",
		Copy: models.NewNotificationCopy(models.NotificationTemplateMemberClaimYou, map[string]string{
			"actor_name": claimer, "group_name": group,
		}),
	}
	title := "Is this still you?"
	body := claimer + " says this guest account in " + group + " was theirs. If it's yours, open mitlist and it stays yours."
	if err := s.dispatcher.DispatchToUsers(ctx, []uuid.UUID{guestID}, groupID, models.NotificationTypeMemberClaimYou, title, body, payload); err != nil {
		failed = append(failed, err)
	}
	return errors.Join(failed...)
}

// Confirm is a housemate saying yes: the guest becomes the claimer.
func (s *MemberClaimService) Confirm(ctx context.Context, reader, groupID, guestID uuid.UUID) error {
	var merged *models.MemberClaim
	returned := false
	err := s.repo.WithTx(ctx, func(repo *repositories.MemberClaimRepository) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		members, err := repo.ListMemberStanding(ctx, groupID)
		if err != nil {
			return err
		}
		st := newStanding(members, s.now())
		if st.rank(reader) < 0 {
			return &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		c, err := repo.OpenClaim(ctx, groupID, guestID)
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.ConflictError{Reason: ReasonNotClaimed, Message: "nobody has said this was them"}
		} else if err != nil {
			return err
		}
		if reader == c.ClaimerID || reader == c.GuestID {
			return &api.PermissionDeniedError{Message: "a housemate confirms it, not the two of them"}
		}
		// The guest used the app since: it was not them. The claim ends
		// (committed), and the caller hears why.
		if ended, err := s.endIfReturned(ctx, repo, c); err != nil || ended {
			returned = ended
			return err
		}
		if st.rank(c.ClaimerID) < 0 {
			return &api.ConflictError{Reason: ReasonNotClaimed, Message: "who said it was them no longer lives here"}
		}
		confirmer := reader
		if err := s.merge(ctx, repo, c, &confirmer); err != nil {
			return err
		}
		merged = &c
		return nil
	})
	if err != nil {
		return err
	}
	if returned {
		s.publishClaimChanged(groupID)
		return &api.ConflictError{Reason: ReasonGuestReturned, Message: "this guest has used mitlist since; it was not them"}
	}
	s.afterMerge(ctx, *merged)
	return nil
}

// Refuse ends an open claim: the claimer withdrawing it, or anyone else
// (the guest included) saying it was not them, which keeps that guest from
// being claimed again for 30 days.
func (s *MemberClaimService) Refuse(ctx context.Context, reader, groupID, guestID uuid.UUID) error {
	err := s.repo.WithTx(ctx, func(repo *repositories.MemberClaimRepository) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		members, err := repo.ListMemberStanding(ctx, groupID)
		if err != nil {
			return err
		}
		if newStanding(members, s.now()).rank(reader) < 0 {
			return &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		c, err := repo.OpenClaim(ctx, groupID, guestID)
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.ConflictError{Reason: ReasonNotClaimed, Message: "nobody has said this was them"}
		} else if err != nil {
			return err
		}
		outcome := models.ClaimRefused
		if reader == c.ClaimerID {
			outcome = models.ClaimWithdrawn
		}
		by := reader
		_, err = repo.EndClaim(ctx, c.ID, outcome, &by)
		return err
	})
	if err != nil {
		return err
	}
	s.publishClaimChanged(groupID)
	return nil
}

// guestReturned reports whether a guest last seen at seen has used the app
// since c was made. Nil is an account that is no longer a guest: only guests
// are claimed, so its person saved it since.
func guestReturned(seen *time.Time, c models.MemberClaim) bool {
	return seen == nil || seen.After(c.CreatedAt)
}

// endIfReturned ends c when its guest has used the app since it was made.
func (s *MemberClaimService) endIfReturned(ctx context.Context, repo *repositories.MemberClaimRepository, c models.MemberClaim) (bool, error) {
	seen, err := repo.GuestLastSeenAt(ctx, c.GuestID)
	if err != nil {
		return false, err
	}
	if !guestReturned(seen, c) {
		return false, nil
	}
	_, err = repo.EndClaim(ctx, c.ID, models.ClaimReturned, nil)
	return err == nil, err
}

// merge moves the guest into the claimer and closes the claim, in repo's
// transaction (the household locked).
func (s *MemberClaimService) merge(ctx context.Context, repo *repositories.MemberClaimRepository, c models.MemberClaim, confirmer *uuid.UUID) error {
	if err := repo.MergeMember(ctx, c.GroupID, c.GuestID, c.ClaimerID); err != nil {
		return err
	}
	if _, err := repo.EndClaim(ctx, c.ID, models.ClaimMerged, confirmer); err != nil {
		return err
	}
	target := c.GuestID
	return repo.InsertHouseholdChange(ctx, models.HouseholdChange{
		GroupID: c.GroupID, Kind: models.HouseholdChangeMemberMerged, ActorID: c.ClaimerID, TargetUserID: &target,
	})
}

// afterMerge tells the household's apps and lets chore rotations follow.
func (s *MemberClaimService) afterMerge(ctx context.Context, c models.MemberClaim) {
	if s.memberOrders != nil {
		if err := s.memberOrders.SyncMemberOrderForGroup(context.WithoutCancel(ctx), c.GroupID); err != nil {
			log.Warn().Err(err).Str("group_id", c.GroupID.String()).Msg("chore rotations after a merge not synced")
		}
	}
	publishMemberGone(s.hub, "member:removed", c.GroupID, map[string]string{
		"user_id": c.GuestID.String(), "merged_into": c.ClaimerID.String(),
	})
	publishDomainEvent(s.hub, "expense:updated", c.GroupID, map[string]string{"group_id": c.GroupID.String()})
	publishDomainEvent(s.hub, "recurring_expense:updated", c.GroupID, map[string]string{"group_id": c.GroupID.String()})
	s.publishClaimChanged(c.GroupID)
	// Every row that named the guest names the claimer now: notes, recipes,
	// cooks, lines. An app reads all it has open again, as after a gap.
	publishDomainEvent(s.hub, "sse:resync", c.GroupID, map[string]string{"group_id": c.GroupID.String()})
}

func (s *MemberClaimService) publishClaimChanged(groupID uuid.UUID) {
	publishDomainEvent(s.hub, "group:updated", groupID, map[string]string{"group_id": groupID.String()})
}

// SettleDue is the job's turn (every 10 minutes): claims whose guest came back
// end; claims nobody answered in 14 days lapse; and in a household of only
// the two, a claim a day old with no sign of the guest completes.
func (s *MemberClaimService) SettleDue(ctx context.Context) (merged int, err error) {
	now := s.now()
	due, err := s.repo.ClaimsToSettle(ctx, now, claimPairAfter)
	if err != nil {
		return 0, err
	}
	for _, d := range due {
		var done *models.MemberClaim
		ended := false
		err := s.repo.WithTx(ctx, func(repo *repositories.MemberClaimRepository) error {
			if err := repo.LockGroup(ctx, d.GroupID); err != nil {
				return err
			}
			c, err := repo.OpenClaim(ctx, d.GroupID, d.GuestID)
			if errors.Is(err, pgx.ErrNoRows) || (err == nil && c.ID != d.ID) {
				return nil
			} else if err != nil {
				return err
			}
			if ended, err = s.endIfReturned(ctx, repo, c); err != nil || ended {
				return err
			}
			if now.Sub(c.CreatedAt) >= claimLapseAfter {
				ended, err = repo.EndClaim(ctx, c.ID, models.ClaimLapsed, nil)
				return err
			}
			members, err := repo.ListMemberStanding(ctx, c.GroupID)
			if err != nil {
				return err
			}
			if now.Sub(c.CreatedAt) < claimPairAfter || !pairOnly(newStanding(members, now), c) {
				return nil
			}
			if err := s.merge(ctx, repo, c, nil); err != nil {
				return err
			}
			done = &c
			return nil
		})
		if err != nil {
			log.Warn().Err(err).Str("group_id", d.GroupID.String()).Msg("settling a member claim failed")
			continue
		}
		switch {
		case done != nil:
			merged++
			s.afterMerge(ctx, *done)
		case ended:
			// One still waiting for an answer is no news.
			s.publishClaimChanged(d.GroupID)
		}
	}
	return merged, nil
}
