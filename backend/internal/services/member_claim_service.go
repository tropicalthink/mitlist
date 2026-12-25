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
	"github.com/mitlist-app/mitlist/internal/trip"
	"slices"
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
	repo       *repositories.MemberClaimRepository
	balances   memberClaimBalances
	groups     memberClaimGroups
	dispatcher NotificationDispatcher
	hub        *sse.Hub
	now        func() time.Time
}

// NewMemberClaimService creates the service.
func NewMemberClaimService(repo *repositories.MemberClaimRepository, balances memberClaimBalances, groups memberClaimGroups) *MemberClaimService {
	return &MemberClaimService{repo: repo, balances: balances, groups: groups, now: time.Now}
}

// SetHub sets the household event hub.
func (s *MemberClaimService) SetHub(h *sse.Hub) { s.hub = h }

// SetDispatcher lets a claim ask the housemates and tell the guest.
func (s *MemberClaimService) SetDispatcher(d NotificationDispatcher) { s.dispatcher = d }

// claimRefusal says why reader may not claim guest now, nil when they may.
// open is whether someone claims the guest already, refusedAt when a claim on
// them was last refused.
func claimRefusal(st standing, reader, guestID uuid.UUID, open bool, refusedAt time.Time) error {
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
	if open {
		return &api.ConflictError{Reason: ReasonAlreadyClaimed, Message: "someone has already said this was them"}
	}
	if !refusedAt.IsZero() && st.now.Sub(refusedAt) < claimRefusedQuiet {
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
	var st standing
	var claims []models.MemberClaim
	var refusals map[uuid.UUID]time.Time
	err := trip.Together(ctx, func(ctx context.Context) error {
		members, err := s.repo.ListMemberStanding(ctx, groupID)
		if err != nil {
			return err
		}
		if st = newStanding(members, s.now()); st.rank(reader) < 0 {
			return &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		return nil
	}, func(ctx context.Context) (err error) {
		claims, err = s.repo.ListOpenClaims(ctx, groupID)
		return err
	}, func(ctx context.Context) (err error) {
		refusals, err = s.repo.LastRefusals(ctx, groupID)
		return err
	})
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
		claimed := slices.ContainsFunc(claims, func(c models.MemberClaim) bool { return c.GuestID == m.UserID })
		if claimRefusal(st, reader, m.UserID, claimed, refusals[m.UserID]) == nil {
			out.Claimable = append(out.Claimable, m.UserID)
		}
	}
	return out, nil
}

// Preview answers GET /groups/{id}/members/{guest}/claim: what a merge of
// guestID would move to the claimer (the open claim's, else the reader).
func (s *MemberClaimService) Preview(ctx context.Context, reader, groupID, guestID uuid.UUID) (models.MemberClaimPreview, error) {
	var st standing
	var open *models.MemberClaim
	var p models.MemberClaimPreview
	var aggregates []models.BalanceAggregate
	currency := ""
	err := trip.Together(ctx, func(ctx context.Context) error {
		members, err := s.repo.ListMemberStanding(ctx, groupID)
		if err != nil {
			return err
		}
		if st = newStanding(members, s.now()); st.rank(reader) < 0 {
			return &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		if st.rank(guestID) < 0 {
			return &api.NotFoundError{Resource: "membership"}
		}
		return nil
	}, func(ctx context.Context) error {
		c, err := s.repo.OpenClaim(ctx, groupID, guestID)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		open = &c
		return err
	}, func(ctx context.Context) (err error) {
		p, err = s.repo.ClaimPreview(ctx, groupID, guestID)
		return err
	}, func(ctx context.Context) (err error) {
		aggregates, err = s.balances.GetGroupBalanceAggregates(ctx, groupID)
		return err
	}, func(ctx context.Context) error {
		if g, err := s.groups.GetGroupByID(ctx, groupID); err == nil {
			currency = g.Currency
		}
		return nil
	})
	if err != nil {
		return models.MemberClaimPreview{}, err
	}
	p.GuestID, p.ClaimerID, p.Currency = guestID, reader, currency
	// Nobody else lives there to confirm it: said before the claim, it would
	// complete on its own after a day.
	claim := models.MemberClaim{ClaimerID: reader, GuestID: guestID, CreatedAt: s.now()}
	if open != nil {
		claim = *open
		p.ClaimerID = open.ClaimerID
	}
	if claim.ClaimerID != guestID && pairOnly(st, claim) {
		at := claim.CreatedAt.Add(claimPairAfter)
		p.CompletesAt = &at
	}
	guest, _ := st.member(guestID)
	p.MovedInAt = guest.MovedInAt
	if c, ok := st.member(p.ClaimerID); ok && c.MovedInAt.Before(p.MovedInAt) {
		p.MovedInAt = c.MovedInAt
	}
	for _, a := range aggregates {
		if a.UserID == guestID {
			p.Balance = (a.ExpensePaid + a.SettledOut) - (a.SplitOwed + a.SettledIn)
		}
	}
	return p, nil
}

// Claim is reader saying guestID was them. In a household of only the two
// it completes after a day with no sign of the guest; otherwise it waits for
// a housemate (Confirm).
func (s *MemberClaimService) Claim(ctx context.Context, reader, groupID, guestID uuid.UUID) (models.MemberClaimView, error) {
	var st standing
	c, err := s.repo.ChangeClaim(ctx, groupID, guestID, func(now repositories.ClaimNow) (none repositories.ClaimChange, err error) {
		st = newStanding(now.Members, s.now())
		if err := claimRefusal(st, reader, guestID, now.Open != nil, now.RefusedAt); err != nil {
			return none, err
		}
		return repositories.ClaimChange{ClaimedBy: &reader, News: &models.HouseholdChange{
			GroupID: groupID, Kind: models.HouseholdChangeMemberClaimed, ActorID: reader, TargetUserID: &guestID,
		}}, nil
	})
	if err != nil {
		return models.MemberClaimView{}, err
	}
	view := models.MemberClaimView{GuestID: guestID, ClaimerID: reader, CreatedAt: c.CreatedAt,
		LapsesAt: c.CreatedAt.Add(claimLapseAfter), CanWithdraw: true}
	if pairOnly(st, c) {
		at := c.CreatedAt.Add(claimPairAfter)
		view.CompletesAt = &at
	}
	var housemates []uuid.UUID
	for _, m := range st.members {
		if m.UserID != reader && m.UserID != guestID {
			housemates = append(housemates, m.UserID)
		}
	}
	s.publishClaimChanged(groupID)
	tellAfter(ctx, reader, func(ctx context.Context) {
		if err := s.tellClaim(ctx, groupID, reader, guestID, housemates); err != nil {
			// Its letter, saved with the claim, says it again in a minute.
			log.Warn().Err(err).Str("group_id", groupID.String()).Msg("claim notices not sent yet")
		}
	})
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
	var tell func()
	returned := false
	_, err := s.repo.ChangeClaim(ctx, groupID, guestID, func(now repositories.ClaimNow) (none repositories.ClaimChange, err error) {
		st := newStanding(now.Members, s.now())
		if st.rank(reader) < 0 {
			return none, &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		if now.Open == nil {
			return none, errNotClaimed
		}
		c := *now.Open
		if reader == c.ClaimerID || reader == c.GuestID {
			return none, &api.PermissionDeniedError{Message: "a housemate confirms it, not the two of them"}
		}
		// The guest used the app since: it was not them. The claim ends, and
		// the caller hears why.
		if returned = guestReturned(now.GuestSeenAt, c); returned {
			return repositories.ClaimChange{Outcome: models.ClaimReturned}, nil
		}
		if st.rank(c.ClaimerID) < 0 {
			return none, &api.ConflictError{Reason: ReasonNotClaimed, Message: "who said it was them no longer lives here"}
		}
		none, tell = s.merged(c, &reader)
		return none, nil
	})
	if err != nil {
		return err
	}
	if returned {
		s.publishClaimChanged(groupID)
		return &api.ConflictError{Reason: ReasonGuestReturned, Message: "this guest has used mitlist since; it was not them"}
	}
	tell()
	return nil
}

var errNotClaimed = &api.ConflictError{Reason: ReasonNotClaimed, Message: "nobody has said this was them"}

// Refuse ends an open claim: the claimer withdrawing it, or anyone else
// (the guest included) saying it was not them, which keeps that guest from
// being claimed again for 30 days.
func (s *MemberClaimService) Refuse(ctx context.Context, reader, groupID, guestID uuid.UUID) error {
	_, err := s.repo.ChangeClaim(ctx, groupID, guestID, func(now repositories.ClaimNow) (none repositories.ClaimChange, err error) {
		if newStanding(now.Members, s.now()).rank(reader) < 0 {
			return none, &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		if now.Open == nil {
			return none, errNotClaimed
		}
		if reader == now.Open.ClaimerID {
			return repositories.ClaimChange{Outcome: models.ClaimWithdrawn, EndedBy: &reader}, nil
		}
		return repositories.ClaimChange{Outcome: models.ClaimRefused, EndedBy: &reader}, nil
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

// merged is c completing: the guest becomes the claimer, and tell lets the
// household's apps know. confirmer said so, nil for time alone.
func (s *MemberClaimService) merged(c models.MemberClaim, confirmer *uuid.UUID) (_ repositories.ClaimChange, tell func()) {
	ended, gone := accessEnds(s.hub, "member:removed", c.GroupID, map[string]string{
		"user_id": c.GuestID.String(), "merged_into": c.ClaimerID.String(),
	})
	change := repositories.ClaimChange{Outcome: models.ClaimMerged, EndedBy: confirmer, Along: ended, News: &models.HouseholdChange{
		GroupID: c.GroupID, Kind: models.HouseholdChangeMemberMerged, ActorID: c.ClaimerID, TargetUserID: &c.GuestID,
	}}
	return change, func() {
		gone()
		publishWentWith(s.hub, c.GroupID, c.GuestID.String())
		publishDomainEvent(s.hub, "expense:updated", c.GroupID, map[string]string{"group_id": c.GroupID.String()})
		publishDomainEvent(s.hub, "recurring_expense:updated", c.GroupID, map[string]string{"group_id": c.GroupID.String()})
		s.publishClaimChanged(c.GroupID)
		// Every row that named the guest names the claimer now: notes, recipes,
		// cooks, lines. An app reads all it has open again, as after a gap.
		publishDomainEvent(s.hub, "sse:resync", c.GroupID, map[string]string{"group_id": c.GroupID.String()})
	}
}

func (s *MemberClaimService) publishClaimChanged(groupID uuid.UUID) {
	publishDomainEvent(s.hub, "group:updated", groupID, map[string]string{"group_id": groupID.String()})
}

// SettleDue is the job's turn (every 10 minutes): claims whose guest came back
// end; claims nobody answered in 14 days lapse; and in a household of only
// the two, a claim a day old with no sign of the guest completes.
func (s *MemberClaimService) SettleDue(ctx context.Context) (completed int, err error) {
	at := s.now()
	due, err := s.repo.ClaimsToSettle(ctx, at, claimPairAfter)
	if err != nil {
		return 0, err
	}
	for _, d := range due {
		tell := func() {} // one still waiting for an answer is no news
		done := false
		_, err := s.repo.ChangeClaim(ctx, d.GroupID, d.GuestID, func(now repositories.ClaimNow) (none repositories.ClaimChange, err error) {
			c := now.Open
			switch {
			case c == nil || c.ID != d.ID:
				return none, nil
			case guestReturned(now.GuestSeenAt, *c):
				tell = func() { s.publishClaimChanged(d.GroupID) }
				return repositories.ClaimChange{Outcome: models.ClaimReturned}, nil
			case at.Sub(c.CreatedAt) >= claimLapseAfter:
				tell = func() { s.publishClaimChanged(d.GroupID) }
				return repositories.ClaimChange{Outcome: models.ClaimLapsed}, nil
			case at.Sub(c.CreatedAt) < claimPairAfter || !pairOnly(newStanding(now.Members, at), *c):
				return none, nil
			}
			done = true
			none, tell = s.merged(*c, nil)
			return none, nil
		})
		if err != nil {
			log.Warn().Err(err).Str("group_id", d.GroupID.String()).Msg("settling a member claim failed")
			continue
		}
		if done {
			completed++
		}
		tell()
	}
	return completed, nil
}
