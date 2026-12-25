package services

import (
	"context"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

// memberGate decides whether a household may grow past the free member limit.
// Implemented by BillingService; left nil on servers with billing switched off,
// where every household grows without limit.
type memberGate interface {
	EnsureCanAddMember(ctx context.Context, groupID uuid.UUID) error
}

// memberOrderSyncer brings a household's chore rotations in line with its
// members. Implemented by ChoreService; left nil, rotations keep the members
// they had when each chore was created.
type memberOrderSyncer interface {
	SyncMemberOrderForGroup(ctx context.Context, groupID uuid.UUID) error
}

// stayTurnPasser hands on a temporary member's chore turns due after their
// last day (ChoreService). Optional, like memberOrderSyncer.
type stayTurnPasser interface {
	PassOnTurnsAfterStay(ctx context.Context, groupID, userID uuid.UUID, leavesOn time.Time) error
}

// maxStayDays is how far ahead a temporary member's last day may be set.
const maxStayDays = 366

// fileDeleter deletes stored attachment files (AttachmentService).
type fileDeleter interface {
	DeleteFiles(keys []string)
}

// GroupService provides business logic for group and membership management.
type GroupService struct {
	groupRepo    repositories.GroupRepo
	userRepo     repositories.UserRepo
	billing      memberGate
	hub          *sse.Hub
	memberOrders memberOrderSyncer
	files        fileDeleter // optional; nil leaves a deleted household's files stored
	// guesses holds back guessing of spoken invite codes; nil holds nothing.
	guesses *InviteGuessGuard
	// dispatcher tells someone a housemate said they moved out; nil tells
	// nobody.
	dispatcher NotificationDispatcher
}

// SetDispatcher injects the notifications a "Moved out" sends.
func (s *GroupService) SetDispatcher(d NotificationDispatcher) { s.dispatcher = d }

// SetHub injects the household event hub for group and membership changes.
func (s *GroupService) SetHub(h *sse.Hub) { s.hub = h }

// SetFiles injects the attachment service that deletes a deleted household's
// stored files.
func (s *GroupService) SetFiles(f fileDeleter) { s.files = f }

// SetMemberOrderSyncer installs the chore rotation rebuild run after someone
// joins or leaves a household.
func (s *GroupService) SetMemberOrderSyncer(syncer memberOrderSyncer) { s.memberOrders = syncer }

// syncMemberOrders rebuilds the household's chore rotations after a
// membership change. The change has already been saved, so a failure is
// logged, not returned: the person is in (or out of) the household either way,
// and the next membership change repairs the rotation. The rebuild outlives
// a cancelled request for the same reason.
func (s *GroupService) syncMemberOrders(ctx context.Context, groupID uuid.UUID) {
	if s.memberOrders == nil {
		return
	}
	if err := s.memberOrders.SyncMemberOrderForGroup(context.WithoutCancel(ctx), groupID); err != nil {
		log.Warn().Err(err).Str("group_id", groupID.String()).Msg("chore rotation rebuild after membership change failed")
	}
}

// NewGroupService creates a new GroupService.
func NewGroupService(groupRepo repositories.GroupRepo, userRepo repositories.UserRepo) *GroupService {
	return &GroupService{
		groupRepo: groupRepo,
		userRepo:  userRepo,
	}
}

// SetMemberGate installs the premium gate applied before a household grows.
// Without it, household size is unlimited — which is what a self-hosted
// instance with no billing configured should do.
func (s *GroupService) SetMemberGate(gate memberGate) {
	s.billing = gate
}

// ensureCanAddMember applies the premium gate, if one is installed.
func (s *GroupService) ensureCanAddMember(ctx context.Context, groupID uuid.UUID) error {
	if s.billing == nil {
		return nil
	}
	return s.billing.EnsureCanAddMember(ctx, groupID)
}

// CreateGroupInput holds fields for creating a group.
type CreateGroupInput struct {
	Name        string
	Description *string
	Currency    string `json:"currency"`
	// TimeZone is the creator's device zone (IANA). Without it the household
	// takes the zone the creator's app last reported, else UTC.
	TimeZone string `json:"time_zone"`
}

// CreateGroup creates a new group with its creator as its first member.
func (s *GroupService) CreateGroup(ctx context.Context, userID uuid.UUID, input CreateGroupInput) (*models.Group, error) {
	if err := validation.RequiredString(input.Name, "name"); err != nil {
		return nil, &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if err := validation.MaxLength(input.Name, validation.MaxGroupNameLength, "name"); err != nil {
		return nil, &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if input.Description != nil && *input.Description != "" {
		if err := validation.MaxLength(*input.Description, validation.MaxDescriptionLength, "description"); err != nil {
			return nil, &api.ValidationError{Field: "description", Message: err.Error()}
		}
	}

	// The zone is the creator's device's, sent unasked: one this server
	// cannot read is left to the fallbacks rather than blocking the household.
	if !householdtime.Valid(input.TimeZone) {
		input.TimeZone = ""
	}

	currency := input.Currency
	if currency == "" {
		currency = "USD"
	}
	group := &models.Group{
		Name:        input.Name,
		Description: input.Description,
		Currency:    currency,
		CreatedBy:   userID,
		TimeZone:    input.TimeZone,
	}

	if done, err := createOnce(ctx, "household", &group.ID, func(id uuid.UUID) error {
		made, err := s.groupRepo.GetGroupByID(ctx, id)
		if err == nil {
			*group = *made
		}
		return err
	}); done || err != nil {
		return group, err
	}
	// Both or neither: a household saved without its first member is one
	// nobody can open.
	if err := s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.CreateGroup(ctx, group); err != nil {
			return err
		}
		return accountGone(repo.CreateMembership(ctx, &models.GroupMembership{
			GroupID: group.ID,
			UserID:  userID,
			Role:    "member",
		}))
	}); err != nil {
		return nil, err
	}
	publishDomainEvent(s.hub, "group:created", group.ID, map[string]string{"group_id": group.ID.String()})

	return group, nil
}

// GetGroup returns a group if the user is a member.
func (s *GroupService) GetGroup(ctx context.Context, userID, groupID uuid.UUID) (*models.Group, error) {
	group, err := s.groupRepo.GetGroupByIDForUser(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
			return nil, &api.PermissionDeniedError{Action: "access group"}
		}
		return nil, err
	}
	return group, nil
}

// ListGroups returns all groups the user belongs to.
func (s *GroupService) ListGroups(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Group, error) {
	return s.groupRepo.ListGroupsByUser(ctx, userID, limit, offset)
}

// ListMemberProfiles returns display-ready members for a group.
// ListMemberProfiles returns the household roster. Former members are only
// included on request: clients that know about LeftAt ask for them so the
// names on old expenses and chores keep resolving, while older clients keep
// seeing a roster made of people who are actually in the household.
//
// Each member carries what the reader may do about them (D-82): can_remove,
// can_ask_moved_out and, for a former member, can_restore.
func (s *GroupService) ListMemberProfiles(ctx context.Context, userID, groupID uuid.UUID, includeFormer bool) ([]models.GroupMemberProfile, error) {
	if _, err := s.requireMembership(ctx, userID, groupID); err != nil {
		return nil, err
	}
	profiles, err := s.groupRepo.ListMemberProfilesByGroup(ctx, groupID)
	if err != nil {
		return nil, err
	}
	st := standingFromProfiles(profiles, time.Now())
	out := profiles[:0]
	for _, p := range profiles {
		if p.LeftAt != nil && !includeFormer {
			continue
		}
		if !p.IsGuest {
			p.LastSeenAt = nil
		}
		if p.LeftAt == nil {
			p.CanRemove = st.canRemove(userID, p.UserID)
			p.CanAskMovedOut = st.canAskMovedOut(userID, p.UserID)
			if m, ok := st.member(p.UserID); ok {
				p.AskQuietUntil = st.quietUntil(m)
			}
		} else {
			p.CanRestore = st.canRestore(userID, models.PastMembership{
				UserID: p.UserID, MovedInAt: p.FirstJoinedAt, LeftAt: *p.LeftAt, RemovedBy: p.RemovedBy,
			}) == nil
		}
		out = append(out, p)
	}
	return out, nil
}

// standingFromProfiles reads the household's standing from its member list,
// which carries all of it, so the list costs no second query.
func standingFromProfiles(profiles []models.GroupMemberProfile, now time.Time) standing {
	members := make([]models.MemberStanding, 0, len(profiles))
	for _, p := range profiles {
		if p.LeftAt != nil {
			continue
		}
		m := models.MemberStanding{
			UserID: p.UserID, MovedInAt: p.FirstJoinedAt, IsGuest: p.IsGuest, LastSeenAt: p.LastSeenAt,
			LeaveRequestedBy: p.LeaveRequestedBy, LeaveContestedAt: p.LeaveContestedAt,
		}
		if p.LeavesOn != nil {
			if day, err := time.Parse(time.DateOnly, *p.LeavesOn); err == nil {
				m.LeavesOn = &day
			}
		}
		members = append(members, m)
	}
	return newStanding(members, now)
}

// UpdateGroupInput holds optional fields for updating a group.
type UpdateGroupInput struct {
	Name        *string
	Description *string
	Currency    *string   `json:"currency"`
	ChoreZones  *[]string `json:"chore_zones"`
	TimeZone    *string   `json:"time_zone"`
}

// UpdateGroup updates a group's details. Any member may (D-82): a change to
// the name, description, currency or time zone is a feed line, so everyone
// sees who changed it. Chore zones are upkeep and make no line.
func (s *GroupService) UpdateGroup(ctx context.Context, userID, groupID uuid.UUID, input UpdateGroupInput) (*models.Group, error) {
	if _, err := s.requireMembership(ctx, userID, groupID); err != nil {
		return nil, err
	}

	group, err := s.groupRepo.GetGroupByID(ctx, groupID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
			return nil, &api.NotFoundError{Resource: "group"}
		}
		return nil, err
	}

	// What the feed line says changed.
	var changed []string
	if input.Name != nil {
		if err := validation.RequiredString(*input.Name, "name"); err != nil {
			return nil, &api.ValidationError{Field: "name", Message: err.Error()}
		}
		if err := validation.MaxLength(*input.Name, validation.MaxGroupNameLength, "name"); err != nil {
			return nil, &api.ValidationError{Field: "name", Message: err.Error()}
		}
		if *input.Name != group.Name {
			changed = append(changed, "name")
		}
		group.Name = *input.Name
	}
	if input.Description != nil {
		if *input.Description != "" {
			if err := validation.MaxLength(*input.Description, validation.MaxDescriptionLength, "description"); err != nil {
				return nil, &api.ValidationError{Field: "description", Message: err.Error()}
			}
		}
		if group.Description == nil && *input.Description != "" || group.Description != nil && *group.Description != *input.Description {
			changed = append(changed, "description")
		}
		group.Description = input.Description
	}
	changingCurrency := input.Currency != nil && *input.Currency != group.Currency
	if changingCurrency {
		group.Currency = *input.Currency
		changed = append(changed, "currency")
	}
	if input.ChoreZones != nil {
		group.ChoreZones = *input.ChoreZones
	}
	if input.TimeZone != nil && !householdtime.Valid(*input.TimeZone) {
		return nil, &api.ValidationError{Field: "time_zone", Message: "unknown time zone"}
	}

	if changingCurrency {
		err = s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
			// Stored amounts carry no currency of their own: every expense,
			// settlement and recurring expense counts in the household's. A
			// new currency would relabel what everyone owes, so it is chosen
			// before any money is recorded. The lock makes a first expense
			// being added right now either seen here or refused itself.
			if err := repo.LockGroup(ctx, groupID); err != nil {
				return err
			}
			recorded, err := repo.HasMoneyRecords(ctx, groupID)
			if err != nil {
				return err
			}
			if recorded {
				return &api.ValidationError{Field: "currency", Message: "the household currency can only change before any expense, settlement or recurring expense is recorded"}
			}
			return repo.UpdateGroup(ctx, group)
		})
	} else {
		err = s.groupRepo.UpdateGroup(ctx, group)
	}
	if err != nil {
		return nil, err
	}
	if input.TimeZone != nil {
		if *input.TimeZone != group.TimeZone {
			changed = append(changed, "time_zone")
		}
		if err := s.groupRepo.SetTimeZone(ctx, groupID, *input.TimeZone); err != nil {
			return nil, err
		}
		group.TimeZone = *input.TimeZone
	}
	if len(changed) > 0 {
		s.recordChange(ctx, models.HouseholdChange{
			GroupID: groupID, Kind: models.HouseholdChangeHouseholdEdited, ActorID: userID,
			Title: group.Name, Detail: strings.Join(changed, ","),
		})
	}
	publishDomainEvent(s.hub, "group:updated", group.ID, map[string]string{"group_id": group.ID.String()})
	return group, nil
}

// recordChange keeps a change to the household for the feed. The change has
// been made either way, so a failure is logged, not returned.
func (s *GroupService) recordChange(ctx context.Context, c models.HouseholdChange) {
	if err := s.groupRepo.RecordHouseholdChange(context.WithoutCancel(ctx), c); err != nil {
		log.Warn().Err(err).Str("group_id", c.GroupID.String()).Str("kind", c.Kind).Msg("household change not kept for the feed")
	}
}

// DeleteGroup removes a group. Only its last member may (D-82): while
// anyone else lives there, the household is theirs too, and leaving is how
// someone goes.
func (s *GroupService) DeleteGroup(ctx context.Context, userID, groupID uuid.UUID) error {
	if _, err := s.requireMembership(ctx, userID, groupID); err != nil {
		return err
	}
	// Read before the delete: afterwards nobody can tell who was in it, and
	// their widgets still show it (WidgetRefreshNotifier).
	members, err := s.groupRepo.ListMembershipsByGroup(ctx, groupID)
	if err != nil {
		return err
	}
	othersLiveHere := &api.PermissionDeniedError{Reason: ReasonOthersLiveHere,
		Message: "others still live in this household; leave it instead"}
	if len(members) > 1 {
		return othersLiveHere
	}
	keys, err := s.groupRepo.DeleteGroup(ctx, groupID)
	if errors.Is(err, repositories.ErrOthersLiveHere) {
		return othersLiveHere
	}
	if err != nil {
		return err
	}
	memberIDs := make([]string, len(members))
	for i, m := range members {
		memberIDs[i] = m.UserID.String()
	}
	publishDomainEvent(s.hub, "group:deleted", groupID, map[string]string{
		"group_id": groupID.String(), "member_ids": strings.Join(memberIDs, ","),
	})
	if s.files != nil && len(keys) > 0 {
		// A household can hold thousands of files, more than one request
		// should wait for; the household is gone either way.
		safego.Go("delete a household's files", func() { s.files.DeleteFiles(keys) })
	}
	return nil
}

// InviteMember creates an invite code for the group. Any member of the
// household may invite; the code admits anyone who presents it for a week,
// and accepting does not use it up.
//
// The premium gate is applied here, on the inviter's side, and not only at
// join time: the person inviting is a household member who can pay, whereas
// the person presenting a code is a stranger who cannot resolve a paywall.
// A full household therefore gets a PaymentRequiredError before any code is
// minted, and the app turns that into the premium flow.
func (s *GroupService) InviteMember(ctx context.Context, userID, groupID uuid.UUID, role string) (*models.GroupInvite, error) {
	if _, err := s.requireMembership(ctx, userID, groupID); err != nil {
		return nil, err
	}
	if role == "" {
		role = "member"
	}
	if role != "member" {
		return nil, &api.ValidationError{Message: "invites can only grant the member role"}
	}
	if err := s.ensureCanAddMember(ctx, groupID); err != nil {
		return nil, err
	}

	// Generate short, human-friendly codes, and a spoken one (D-79). Retry
	// on uniqueness collisions: rare for the long code, likelier for the
	// spoken one, whose space is small.
	for attempt := 0; attempt < 10; attempt++ {
		code, err := generatePlayfulInviteCode()
		if err != nil {
			return nil, err
		}
		spoken, err := generateSpokenInviteCode()
		if err != nil {
			return nil, err
		}

		now := time.Now().UTC()
		expires := now.Add(7 * 24 * time.Hour)
		spokenExpires := now.Add(spokenInviteCodeTTL)
		inviter := userID
		invite := &models.GroupInvite{
			GroupID:         groupID,
			Code:            code,
			ExpiresAt:       expires,
			CreatedBy:       &inviter,
			SpokenCode:      &spoken,
			SpokenExpiresAt: &spokenExpires,
		}

		if err := s.groupRepo.CreateInvite(ctx, invite); err != nil {
			var pgErr *pgconn.PgError
			if errors.As(err, &pgErr) && pgErr.Code == pgerrcode.UniqueViolation {
				continue
			}
			return nil, err
		}
		return invite, nil
	}

	return nil, &api.ValidationError{Message: "could not generate invite code, please try again"}
}

// PreviewInvite resolves an invite code to the household it opens without
// joining, so the recipient can decide whether to accept. Unknown codes are
// a 404; expired and already-a-member codes still resolve so the page can
// explain why accepting will not work.
func (s *GroupService) PreviewInvite(ctx context.Context, userID uuid.UUID, code string) (*models.InvitePreview, error) {
	invite, err := s.findInvite(ctx, code)
	if err != nil {
		if errors.Is(err, errNoSuchInvite) {
			return nil, &api.NotFoundError{Resource: "invite"}
		}
		return nil, err
	}

	group, err := s.groupRepo.GetGroupByID(ctx, invite.GroupID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
			return nil, &api.NotFoundError{Resource: "invite"}
		}
		return nil, err
	}

	members, err := s.groupRepo.ListMembershipsByGroup(ctx, invite.GroupID)
	if err != nil {
		return nil, err
	}

	status := models.InviteStatusValid
	if time.Now().UTC().After(invite.ExpiresAt) {
		status = models.InviteStatusExpired
	}
	for _, m := range members {
		if m.UserID == userID {
			status = models.InviteStatusAlreadyMember
			break
		}
	}

	return &models.InvitePreview{
		Code:        invite.Code,
		GroupID:     group.ID,
		GroupName:   group.Name,
		MemberCount: len(members),
		ExpiresAt:   invite.ExpiresAt,
		Status:      status,
	}, nil
}

// PreviewInvitePublic is the signed-out preview of an invite code: the
// household's name, its size, whether the code still works, and the first
// name of the member who sent it (plans/048 stage 7; the founder approved
// showing both names to anyone holding the code). Unknown codes and codes
// whose household is gone are a plain 404.
func (s *GroupService) PreviewInvitePublic(ctx context.Context, code string) (*models.PublicInvitePreview, error) {
	invite, err := s.findInvite(ctx, code)
	if err != nil {
		if errors.Is(err, errNoSuchInvite) {
			return nil, &api.NotFoundError{Resource: "invite"}
		}
		return nil, err
	}

	group, err := s.groupRepo.GetGroupByID(ctx, invite.GroupID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
			return nil, &api.NotFoundError{Resource: "invite"}
		}
		return nil, err
	}

	members, err := s.groupRepo.ListMembershipsByGroup(ctx, invite.GroupID)
	if err != nil {
		return nil, err
	}

	status := models.InviteStatusValid
	if time.Now().UTC().After(invite.ExpiresAt) {
		status = models.InviteStatusExpired
	}

	return &models.PublicInvitePreview{
		HouseholdName: group.Name,
		InviterName:   s.inviterFirstName(ctx, invite, members),
		MemberCount:   len(members),
		Status:        status,
	}, nil
}

// inviterFirstName names who sent the code, but only while they are still in
// the household: a former member's or a deleted account's name has no
// business on someone else's invitation. Best-effort; nil hides the name.
func (s *GroupService) inviterFirstName(ctx context.Context, invite *models.GroupInvite, members []models.GroupMembership) *string {
	if invite.CreatedBy == nil || s.userRepo == nil {
		return nil
	}
	stillHere := false
	for _, m := range members {
		if m.UserID == *invite.CreatedBy {
			stillHere = true
			break
		}
	}
	if !stillHere {
		return nil
	}
	user, err := s.userRepo.GetByID(ctx, *invite.CreatedBy)
	if err != nil || user == nil || !user.IsActive {
		return nil
	}
	name := strings.TrimSpace(user.FirstName)
	if name == "" {
		return nil
	}
	return &name
}

// joinedJustNow is how long after moving in another tap on Join is the same
// join, not a mistake.
const joinedJustNow = 10 * time.Minute

// JoinGroup allows a user to join a group using an invite code. The code is
// reusable until it expires, so joining only checks the deadline and adds
// the membership.
//
// Within joinedJustNow of moving in, joining again is the same join.
func (s *GroupService) JoinGroup(ctx context.Context, userID uuid.UUID, code string) (*models.Group, error) {
	invite, err := s.findInvite(ctx, code)
	if err != nil {
		if errors.Is(err, errNoSuchInvite) {
			return nil, &api.ValidationError{Message: "invalid invite code"}
		}
		return nil, err
	}

	if time.Now().UTC().After(invite.ExpiresAt) {
		return nil, &api.ValidationError{Message: "invite expired"}
	}

	if err := s.addMember(ctx, invite.GroupID, userID); err != nil {
		var conflict *api.ConflictError
		if errors.As(err, &conflict) {
			// Someone whose answer got lost taps Join again: they are in.
			if m, err := s.groupRepo.GetMembership(ctx, invite.GroupID, userID); err == nil && time.Since(m.JoinedAt) < joinedJustNow {
				return s.groupRepo.GetGroupByID(ctx, invite.GroupID)
			}
			return nil, &api.ConflictError{Message: "already a member of this group"}
		}
		return nil, err
	}
	s.syncMemberOrders(ctx, invite.GroupID)

	publishDomainEvent(s.hub, "member:joined", invite.GroupID, map[string]string{"user_id": userID.String()})
	return s.groupRepo.GetGroupByID(ctx, invite.GroupID)
}

// NewestOpenListID is the list someone who just joined the household is
// shown first (D-79: an invitee lands in the list that was shared): its
// newest list that is not archived, or nil. The caller must be a member.
func (s *GroupService) NewestOpenListID(ctx context.Context, userID, groupID uuid.UUID) (*uuid.UUID, error) {
	if _, err := s.requireMembership(ctx, userID, groupID); err != nil {
		return nil, err
	}
	return s.groupRepo.NewestOpenListID(ctx, groupID)
}

// SetInviteGuessGuard holds back guessing of spoken invite codes.
func (s *GroupService) SetInviteGuessGuard(g *InviteGuessGuard) { s.guesses = g }

// errNoSuchInvite is findInvite's answer for a code that opens nothing.
var errNoSuchInvite = errors.New("no such invite")

// findInvite looks an invite up by a code as a person typed it, long or
// spoken, in any case. A spoken code passes the guess guard first, and one
// that matches nothing counts against its sender.
func (s *GroupService) findInvite(ctx context.Context, code string) (*models.GroupInvite, error) {
	return lookupInvite(ctx, s.groupRepo, s.guesses, code)
}

// lookupInvite is findInvite for any reader of invites (the sign-up policy
// too).
func lookupInvite(ctx context.Context, invites interface {
	GetInviteByCode(ctx context.Context, code string) (*models.GroupInvite, error)
}, guard *InviteGuessGuard, code string) (*models.GroupInvite, error) {
	code = NormalizeInviteCode(code)
	spoken := IsSpokenInviteCode(code)
	if spoken {
		if err := guard.Check(ctx); err != nil {
			return nil, err
		}
	}
	invite, err := invites.GetInviteByCode(ctx, code)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
			if spoken {
				if missErr := guard.Miss(ctx); missErr != nil {
					return nil, missErr
				}
			}
			return nil, errNoSuchInvite
		}
		return nil, err
	}
	return invite, nil
}

// LeaveGroup ends the user's membership. Anyone may leave at any time; the
// only member cannot, and deletes the household instead.
func (s *GroupService) LeaveGroup(ctx context.Context, userID, groupID uuid.UUID) error {
	err := s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		membership, err := repo.GetMembership(ctx, groupID, userID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
				return &api.NotFoundError{Resource: "membership"}
			}
			return err
		}
		members, err := repo.ListMembershipsByGroup(ctx, groupID)
		if err != nil {
			return err
		}
		if len(members) <= 1 {
			return &api.ValidationError{Message: "cannot leave a household you are the only member of; delete it instead"}
		}
		return repo.EndMembership(ctx, membership.ID)
	})
	if err == nil {
		s.syncMemberOrders(ctx, groupID)
		publishMemberGone(s.hub, "member:left", groupID, map[string]string{"user_id": userID.String()})
	}
	return err
}

// SetMemberStay sets the last day a temporary member stays in a household
// (D-62: a guest for three weeks, a summer subletter), or clears it when
// leavesOn is nil. Anyone sets their own; someone else's only a member who
// may remove them (D-82: they moved in later, or are a guest nobody has seen
// for a week). For anyone who moved in before you, it is a "Moved out"
// (AskMovedOut), refused here with reason moved_in_before_you. The member's
// chore turns due after that day pass on at once; once the day is over the
// membership ends the way leaving does (jobs.MemberStays), and a few days
// before it they are reminded to settle up.
//
// Clearing your own last day when it was a "Moved out" someone asked is
// "I still live here" (AnswerMovedOut).
func (s *GroupService) SetMemberStay(ctx context.Context, userID, groupID, targetUserID uuid.UUID, leavesOn *string) (*string, error) {
	var day *time.Time
	if leavesOn != nil {
		d, err := time.Parse(time.DateOnly, strings.TrimSpace(*leavesOn))
		if err != nil {
			return nil, &api.ValidationError{Field: "leaves_on", Message: "leaves_on must be a date (YYYY-MM-DD)"}
		}
		zone, err := s.groupRepo.HouseholdTimeZone(ctx, groupID)
		if err != nil {
			return nil, err
		}
		now := time.Now().In(householdtime.Location(zone))
		today := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, time.UTC)
		switch {
		case d.Before(today):
			return nil, &api.ValidationError{Field: "leaves_on", Message: "that day is already over"}
		case d.After(today.AddDate(0, 0, maxStayDays)):
			return nil, &api.ValidationError{Field: "leaves_on", Message: "leaves_on is at most a year away"}
		}
		day = &d
	}
	if day == nil {
		// Taking back a "Moved out" goes the way of its own route.
		st, err := loadStanding(ctx, s.groupRepo, groupID)
		if err != nil {
			return nil, err
		}
		if target, ok := st.member(targetUserID); ok && target.LeaveRequestedBy != nil &&
			(targetUserID == userID || *target.LeaveRequestedBy == userID) {
			return nil, s.AnswerMovedOut(ctx, userID, groupID, targetUserID)
		}
	}
	err := s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		if targetUserID != userID {
			if err := requireRemover(ctx, repo, groupID, userID, targetUserID); err != nil {
				return err
			}
		}
		if _, err := repo.GetMembership(ctx, groupID, targetUserID); err != nil {
			if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
				return &api.NotFoundError{Resource: "membership"}
			}
			return err
		}
		if day != nil {
			members, err := repo.ListMembershipsByGroup(ctx, groupID)
			if err != nil {
				return err
			}
			if len(members) <= 1 {
				return &api.ValidationError{Field: "leaves_on", Message: "the only member of a household cannot leave it"}
			}
		}
		return repo.SetMemberStay(ctx, groupID, targetUserID, day)
	})
	if err != nil {
		return nil, err
	}
	if passer, ok := s.memberOrders.(stayTurnPasser); ok && day != nil {
		if err := passer.PassOnTurnsAfterStay(context.WithoutCancel(ctx), groupID, targetUserID, *day); err != nil {
			log.Warn().Err(err).Str("group_id", groupID.String()).Msg("passing on turns after a stay failed")
		}
	}
	publishStay(s.hub, groupID, targetUserID)
	if day == nil {
		return nil, nil
	}
	out := day.Format(time.DateOnly)
	return &out, nil
}

// requireRemover refuses unless userID may remove targetUserID (D-82): the
// target moved in after them, or is a guest nobody has seen for a week. Read
// in the caller's transaction, after the household is locked.
func requireRemover(ctx context.Context, repo repositories.GroupRepo, groupID, userID, targetUserID uuid.UUID) error {
	st, err := loadStanding(ctx, repo, groupID)
	if err != nil {
		return err
	}
	if st.rank(userID) < 0 {
		return &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	if st.rank(targetUserID) < 0 {
		return &api.NotFoundError{Resource: "membership"}
	}
	if !st.canRemove(userID, targetUserID) {
		return &api.PermissionDeniedError{Reason: ReasonMovedInBeforeYou,
			Message: "they moved in before you; say they moved out instead"}
	}
	return nil
}

// RemoveMember removes someone from the household at once (D-82): someone
// who moved in after the remover, or a guest nobody has seen for a week. For
// anyone else it is a "Moved out" (AskMovedOut); this answers 403 with reason
// moved_in_before_you. The membership is retired, not deleted, so the
// person's expenses, chores and posts keep their name and balances still add
// up, and they keep reading their own money there. The removal is a feed line
// and can be undone for 24 hours (RestoreMember).
//
// Removal also expires every invite code the household has out, since any of
// them (one the person minted themselves, or one still in their messages)
// would let them straight back in. Members mint a fresh code to invite anyone
// after that. Removing yourself is leaving (LeaveGroup), which expires nothing.
func (s *GroupService) RemoveMember(ctx context.Context, userID, groupID, targetUserID uuid.UUID) error {
	if targetUserID == userID {
		return s.LeaveGroup(ctx, userID, groupID)
	}
	err := s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		if _, err := requireMembership(ctx, repo, userID, groupID); err != nil {
			return err
		}
		membership, err := repo.GetMembership(ctx, groupID, targetUserID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
				return &api.NotFoundError{Resource: "membership"}
			}
			return err
		}
		if err := requireRemover(ctx, repo, groupID, userID, targetUserID); err != nil {
			return err
		}
		if err := repo.RemoveMembership(ctx, membership.ID, userID); err != nil {
			return err
		}
		return repo.ExpireInvites(ctx, groupID)
	})
	if err != nil {
		return err
	}
	s.syncMemberOrders(ctx, groupID)
	target := targetUserID
	s.recordChange(ctx, models.HouseholdChange{
		GroupID: groupID, Kind: models.HouseholdChangeMemberRemoved, ActorID: userID, TargetUserID: &target,
	})
	publishMemberGone(s.hub, "member:removed", groupID, map[string]string{"user_id": targetUserID.String(), "removed_by": userID.String()})
	return nil
}

// canRestore says why reader may not undo past's removal, nil when they may:
// within 24 hours of it, the one who removed them or anyone living there who
// moved in before them.
func (s standing) canRestore(reader uuid.UUID, past models.PastMembership) error {
	if past.RemovedBy == nil {
		return &api.ConflictError{Reason: ReasonNotRemoved, Message: "they left; they can rejoin with an invite"}
	}
	if s.now.Sub(past.LeftAt) > removalUndoWindow {
		return &api.ConflictError{Reason: ReasonUndoExpired, Message: "a removal can be undone for 24 hours"}
	}
	r, ok := s.member(reader)
	if !ok {
		return &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	if reader == *past.RemovedBy {
		return nil
	}
	if c := r.MovedInAt.Compare(past.MovedInAt); c < 0 || c == 0 && reader.String() < past.UserID.String() {
		return nil
	}
	return &api.PermissionDeniedError{Reason: ReasonMovedInBeforeYou,
		Message: "only who removed them, or someone who moved in before them, can undo it"}
}

// RestoreMember undoes a removal within 24 hours (D-82): the person lives
// there again, with the day they first moved in and their current stay as
// they were. What leaving let go (chore turns, item claims, dinners to cook,
// calendar shares, time away, the invite codes out) stays let go.
func (s *GroupService) RestoreMember(ctx context.Context, userID, groupID, targetUserID uuid.UUID) error {
	err := s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		if _, err := requireMembership(ctx, repo, userID, groupID); err != nil {
			return err
		}
		if _, err := repo.GetMembership(ctx, groupID, targetUserID); err == nil {
			return &api.ConflictError{Reason: ReasonNotRemoved, Message: "they live here"}
		}
		past, err := repo.GetPastMembership(ctx, groupID, targetUserID)
		if err != nil {
			if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
				return &api.NotFoundError{Resource: "membership"}
			}
			return err
		}
		st, err := loadStanding(ctx, repo, groupID)
		if err != nil {
			return err
		}
		if err := st.canRestore(userID, *past); err != nil {
			return err
		}
		if err := s.ensureCanAddMember(ctx, groupID); err != nil {
			return err
		}
		return repo.RestoreMembership(ctx, past.ID, targetUserID)
	})
	if errors.Is(err, repositories.ErrAccountDeleted) {
		return &api.ConflictError{Reason: ReasonNotRemoved, Message: "they deleted their account"}
	}
	if err != nil {
		return err
	}
	s.syncMemberOrders(ctx, groupID)
	target := targetUserID
	s.recordChange(ctx, models.HouseholdChange{
		GroupID: groupID, Kind: models.HouseholdChangeMemberRestored, ActorID: userID, TargetUserID: &target,
	})
	publishDomainEvent(s.hub, "member:joined", groupID, map[string]string{"user_id": targetUserID.String(), "restored": "true"})
	return nil
}

// AskMovedOut is "Moved out" (D-82): a member says a housemate no longer
// lives there. Their last day becomes the household's today plus seven days
// (D-62's stay: turns after it pass on, the settle-up reminder, and the
// member-stays job ends the membership once it is over), they are told by
// push and email in their language, and the household sees it in the feed.
// One tap, "I still live here", cancels it (AnswerMovedOut). Refused while
// they already have a last day, and for 30 days after they said they still
// live here. Returns the last day (YYYY-MM-DD).
func (s *GroupService) AskMovedOut(ctx context.Context, userID, groupID, targetUserID uuid.UUID) (string, error) {
	zone, err := s.groupRepo.HouseholdTimeZone(ctx, groupID)
	if err != nil {
		return "", err
	}
	now := time.Now().In(householdtime.Location(zone))
	leavesOn := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, time.UTC).AddDate(0, 0, movedOutNoticeDays)
	err = s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		if _, err := requireMembership(ctx, repo, userID, groupID); err != nil {
			return err
		}
		st, err := loadStanding(ctx, repo, groupID)
		if err != nil {
			return err
		}
		if err := st.movedOutRefusal(userID, targetUserID); err != nil {
			return err
		}
		return repo.AskMovedOut(ctx, groupID, targetUserID, userID, leavesOn)
	})
	if err != nil {
		return "", err
	}
	if passer, ok := s.memberOrders.(stayTurnPasser); ok {
		if err := passer.PassOnTurnsAfterStay(context.WithoutCancel(ctx), groupID, targetUserID, leavesOn); err != nil {
			log.Warn().Err(err).Str("group_id", groupID.String()).Msg("passing on turns after a moved-out failed")
		}
	}
	target := targetUserID
	s.recordChange(ctx, models.HouseholdChange{
		GroupID: groupID, Kind: models.HouseholdChangeMovedOutAsked, ActorID: userID, TargetUserID: &target, DueOn: &leavesOn,
	})
	if err := s.tellMovedOut(ctx, userID, groupID, targetUserID, leavesOn); err != nil {
		// Its letter (AskMovedOut) says it again in a minute.
		log.Warn().Err(err).Str("group_id", groupID.String()).Msg("moved-out notice not sent yet")
	}
	s.publishStayChanged(groupID, targetUserID)
	return leavesOn.Format(time.DateOnly), nil
}

// AnswerMovedOut takes a "Moved out" back. The person asked about saying it
// is "I still live here": they stay, the household sees it, and nobody may
// ask about them again for 30 days. The one who asked may also withdraw it,
// which starts no quiet. Anyone else is refused.
func (s *GroupService) AnswerMovedOut(ctx context.Context, userID, groupID, targetUserID uuid.UUID) error {
	var kind string
	err := s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		if _, err := requireMembership(ctx, repo, userID, groupID); err != nil {
			return err
		}
		st, err := loadStanding(ctx, repo, groupID)
		if err != nil {
			return err
		}
		target, ok := st.member(targetUserID)
		if !ok {
			return &api.NotFoundError{Resource: "membership"}
		}
		if target.LeaveRequestedBy == nil {
			return &api.ConflictError{Reason: ReasonNotAsked, Message: "nobody has said they moved out"}
		}
		switch userID {
		case targetUserID:
			kind = models.HouseholdChangeStillLivesHere
		case *target.LeaveRequestedBy:
			kind = models.HouseholdChangeMovedOutWithdrawn
		default:
			return &api.PermissionDeniedError{Message: "only they, or who asked, can take it back"}
		}
		return repo.EndMovedOutAsk(ctx, groupID, targetUserID, kind == models.HouseholdChangeStillLivesHere)
	})
	if err != nil {
		return err
	}
	target := targetUserID
	s.recordChange(ctx, models.HouseholdChange{
		GroupID: groupID, Kind: kind, ActorID: userID, TargetUserID: &target,
	})
	s.publishStayChanged(groupID, targetUserID)
	return nil
}

// publishStayChanged tells the household's apps a member's last day changed:
// member:stay_changed (D-62) and group:updated, which every app reloads on.
func (s *GroupService) publishStayChanged(groupID, userID uuid.UUID) {
	publishStay(s.hub, groupID, userID)
	publishDomainEvent(s.hub, "group:updated", groupID, map[string]string{"group_id": groupID.String()})
}

// TellMovedOut is tellMovedOut for a letter: said again after a crash, the
// person still gets one notification.
func (s *GroupService) TellMovedOut(ctx context.Context, askedBy, groupID, targetUserID uuid.UUID, leavesOn time.Time) error {
	return s.tellMovedOut(ctx, askedBy, groupID, targetUserID, leavesOn)
}

// tellMovedOut tells the person asked about, by push and, where they have a
// confirmed address, email, in their own language.
func (s *GroupService) tellMovedOut(ctx context.Context, userID, groupID, targetUserID uuid.UUID, leavesOn time.Time) error {
	if s.dispatcher == nil {
		return nil
	}
	actorName := "A housemate"
	if s.userRepo != nil {
		if actor, err := s.userRepo.GetByID(ctx, userID); err == nil && actor != nil && strings.TrimSpace(actor.FirstName) != "" {
			actorName = strings.TrimSpace(actor.FirstName)
		}
	}
	groupName := "your household"
	if group, err := s.groupRepo.GetGroupByID(ctx, groupID); err == nil && strings.TrimSpace(group.Name) != "" {
		groupName = group.Name
	}
	day := leavesOn.Format(time.DateOnly)
	payload := models.NotificationPayload{
		Screen:    models.ScreenHouseholdHub,
		GroupID:   groupID.String(),
		ActorName: actorName,
		DedupeKey: "moved-out:" + groupID.String() + ":" + targetUserID.String() + ":" + day,
		Copy: models.NewNotificationCopy(models.NotificationTemplateMovedOutAsked, map[string]string{
			"actor_name": actorName, "group_name": groupName, "leaves_on": day,
		}),
	}
	title := "Moved out of " + groupName + "?"
	body := actorName + " says you moved out of " + groupName + ". You leave on " + leavesOn.Format("2 Jan") + " unless you still live here."
	return s.dispatcher.DispatchToUsers(context.WithoutCancel(ctx), []uuid.UUID{targetUserID}, groupID,
		models.NotificationTypeMovedOut, title, body, payload)
}

// joining bounds how many people move in at once, over all households.
var joining = make(chan struct{}, 2)

// addMember makes userID a member of groupID if the premium gate lets the
// household grow. The household is locked from the gate's count to the
// insert, so two people joining at once cannot both take its last free seat.
// It returns a ConflictError when userID is already a member.
//
// A whole dormitory scanning the code on the wall waits here, not on database
// connections: each would hold one while the first needs a second for the gate.
func (s *GroupService) addMember(ctx context.Context, groupID, userID uuid.UUID) error {
	select {
	case joining <- struct{}{}:
		defer func() { <-joining }()
	case <-ctx.Done():
		return ctx.Err()
	}
	return s.groupRepo.WithTx(ctx, func(repo repositories.GroupRepo) error {
		if err := repo.LockGroup(ctx, groupID); err != nil {
			return err
		}
		if existing, _ := repo.GetMembership(ctx, groupID, userID); existing != nil {
			return &api.ConflictError{Message: "already a member"}
		}
		// The gate counts on its own connection; with the lock held, every
		// earlier join it has to see is committed.
		if err := s.ensureCanAddMember(ctx, groupID); err != nil {
			return err
		}
		return accountGone(repo.CreateMembership(ctx, &models.GroupMembership{GroupID: groupID, UserID: userID, Role: "member"}))
	})
}

// accountGone answers someone who deleted their account while this was on its
// way as any other request of theirs is answered from then on.
func accountGone(err error) error {
	if errors.Is(err, repositories.ErrAccountDeleted) {
		return api.ErrUnauthorized
	}
	return err
}

// requireMembership returns the membership or permission denied.
func (s *GroupService) requireMembership(ctx context.Context, userID, groupID uuid.UUID) (*models.GroupMembership, error) {
	return requireMembership(ctx, s.groupRepo, userID, groupID)
}

func requireMembership(ctx context.Context, repo repositories.GroupRepo, userID, groupID uuid.UUID) (*models.GroupMembership, error) {
	m, err := repo.GetMembership(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) || isNotFound(err) {
			return nil, &api.PermissionDeniedError{Message: "not a member of this group"}
		}
		return nil, err
	}
	if !isGroupMember(m) {
		return nil, &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	// A request that memoises memberships need not look this one up again.
	memo, _ := ctx.Value(membershipMemoKey{}).(*membershipMemo)
	memo.add(groupID, userID)
	return m, nil
}
