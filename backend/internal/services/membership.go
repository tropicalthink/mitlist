package services

import (
	"context"
	"errors"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
)

func isGroupMember(m *models.GroupMembership) bool {
	return m.Role == "admin" || m.Role == "member"
}

// requireGroupMember returns a *api.PermissionDeniedError (which unwraps to
// api.ErrPermissionDenied) unless userID has role "admin" or "member" in
// groupID. Other repository errors are propagated unchanged.
func requireGroupMember(ctx context.Context, groups GroupMembershipChecker, groupID, userID uuid.UUID) error {
	if api.CallerLivesIn(ctx, userID, groupID) {
		return nil // read with the session, or answered only once it is
	}
	memo, _ := ctx.Value(membershipMemoKey{}).(*membershipMemo)
	if memo.has(groupID, userID) {
		return nil
	}
	m, err := groups.GetMembership(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.PermissionDeniedError{}
		}
		return err
	}
	if !isGroupMember(m) {
		return &api.PermissionDeniedError{}
	}
	memo.add(groupID, userID)
	return nil
}

// languageOf is the language user reads the app in, nil when none is known.
// A handler that runs beside its session's check (api.ReaderFromContext)
// does not have it on user yet; this waits for it.
func languageOf(ctx context.Context, user *models.User) *string {
	if known, ok := api.UserFromContext(ctx); ok && known.ID == user.ID {
		return known.Language
	}
	return user.Language
}

// memberProfiler reads a household's members, former ones too
// (repositories.GroupRepository).
type memberProfiler interface {
	ListMemberProfilesByGroup(ctx context.Context, groupID uuid.UUID) ([]models.GroupMemberProfile, error)
}

// followMerges answers who id is in the household now: themselves, or the
// member a guest turned out to be ("That was me", D-83).
func followMerges(profiles []models.GroupMemberProfile, id uuid.UUID) uuid.UUID {
	// A merged guest's member may have been merged in turn; never more steps
	// than there are members.
	for range profiles {
		i := slices.IndexFunc(profiles, func(p models.GroupMemberProfile) bool { return p.UserID == id })
		if i < 0 || profiles[i].MergedInto == nil {
			break
		}
		id = *profiles[i].MergedInto
	}
	return id
}

// memberNamed is requireGroupMember for someone a request names, answering
// who they are now: a phone that has not heard of a merge, or was offline
// through it, still names the guest, whose part of the household is the
// member's.
func memberNamed(ctx context.Context, groups GroupMembershipChecker, groupID, id uuid.UUID) (uuid.UUID, error) {
	err := requireGroupMember(ctx, groups, groupID, id)
	var denied *api.PermissionDeniedError
	if err == nil || !errors.As(err, &denied) {
		return id, err
	}
	reader, ok := groups.(memberProfiler)
	if !ok {
		return id, err
	}
	profiles, readErr := reader.ListMemberProfilesByGroup(ctx, groupID)
	if readErr != nil {
		return id, readErr
	}
	now := followMerges(profiles, id)
	if now == id {
		return id, err
	}
	return now, requireGroupMember(ctx, groups, groupID, now)
}

// A household has no admin (D-82, which replaced D-21): who moved in first
// decides. These are its rules, read from the members' standing
// (GroupRepo.ListMemberStanding).
const (
	// unseenGuestAfter is how long a guest account must have gone unused
	// before anyone may remove it: a guest is usually one person's lost
	// session, and cannot be asked about by email.
	unseenGuestAfter = 7 * 24 * time.Hour
	// movedOutNoticeDays is how far ahead a "Moved out" sets the last day.
	movedOutNoticeDays = 7
	// movedOutQuiet is how long after "I still live here" nobody may ask
	// about that person again, so nobody is pushed out by asking every day.
	movedOutQuiet = 30 * 24 * time.Hour
	// removalUndoWindow is how long a removal can be undone.
	removalUndoWindow = 24 * time.Hour
)

// standing is a household's active members at one moment, in move-in order.
type standing struct {
	members []models.MemberStanding
	now     time.Time
}

func newStanding(members []models.MemberStanding, now time.Time) standing {
	ordered := slices.Clone(members)
	slices.SortStableFunc(ordered, func(a, b models.MemberStanding) int {
		if c := a.MovedInAt.Compare(b.MovedInAt); c != 0 {
			return c
		}
		return strings.Compare(a.UserID.String(), b.UserID.String())
	})
	return standing{members: ordered, now: now}
}

// loadStanding reads the household's standing now.
func loadStanding(ctx context.Context, repo interface {
	ListMemberStanding(ctx context.Context, groupID uuid.UUID) ([]models.MemberStanding, error)
}, groupID uuid.UUID) (standing, error) {
	members, err := repo.ListMemberStanding(ctx, groupID)
	if err != nil {
		return standing{}, err
	}
	return newStanding(members, time.Now()), nil
}

// rank is userID's place in move-in order (0 moved in first), -1 when they
// do not live there.
func (s standing) rank(userID uuid.UUID) int {
	return slices.IndexFunc(s.members, func(m models.MemberStanding) bool { return m.UserID == userID })
}

func (s standing) member(userID uuid.UUID) (models.MemberStanding, bool) {
	if i := s.rank(userID); i >= 0 {
		return s.members[i], true
	}
	return models.MemberStanding{}, false
}

// longestStanding is whoever moved in first of those living there.
func (s standing) longestStanding() (uuid.UUID, bool) {
	if len(s.members) == 0 {
		return uuid.Nil, false
	}
	return s.members[0].UserID, true
}

// movedInBefore reports whether a moved in before b; both must live there.
func (s standing) movedInBefore(a, b uuid.UUID) bool {
	ra, rb := s.rank(a), s.rank(b)
	return ra >= 0 && rb >= 0 && ra < rb
}

// unseenGuest reports whether m is a guest nobody has seen for a week.
func (s standing) unseenGuest(m models.MemberStanding) bool {
	return m.IsGuest && m.LastSeenAt != nil && s.now.Sub(*m.LastSeenAt) > unseenGuestAfter
}

// canRemove reports whether actor may remove target at once: target moved in
// after actor, or is a guest nobody has seen for a week. Both must live there.
func (s standing) canRemove(actor, target uuid.UUID) bool {
	if actor == target || s.rank(actor) < 0 {
		return false
	}
	t, ok := s.member(target)
	if !ok {
		return false
	}
	return s.movedInBefore(actor, target) || s.unseenGuest(t)
}

// quietUntil is when someone may next be asked "Moved out" about, nil when
// they may be now.
func (s standing) quietUntil(m models.MemberStanding) *time.Time {
	if m.LeaveContestedAt == nil {
		return nil
	}
	until := m.LeaveContestedAt.Add(movedOutQuiet)
	if !s.now.Before(until) {
		return nil
	}
	return &until
}

// movedOutRefusal says why actor may not ask "Moved out" about target now,
// nil when they may. Anyone living there may ask about anyone else (someone
// who moved in after them they could also simply remove), unless target
// already has a last day or said "I still live here" in the last 30 days.
func (s standing) movedOutRefusal(actor, target uuid.UUID) error {
	if actor == target {
		return &api.ValidationError{Message: "to move out yourself, leave the household or set your last day"}
	}
	if s.rank(actor) < 0 {
		return &api.PermissionDeniedError{Message: "not a member of this group"}
	}
	t, ok := s.member(target)
	if !ok {
		return &api.NotFoundError{Resource: "membership"}
	}
	switch {
	case t.LeaveRequestedBy != nil:
		return &api.ConflictError{Reason: ReasonAlreadyAsked, Message: "someone has already said they moved out"}
	case t.LeavesOn != nil:
		return &api.ConflictError{Reason: ReasonAlreadyLeaving, Message: "they have already set their last day"}
	case s.quietUntil(t) != nil:
		return &api.ConflictError{Reason: ReasonAskedRecently, Message: "they said they still live here; ask again after " + s.quietUntil(t).Format(time.DateOnly)}
	}
	return nil
}

// canAskMovedOut is what the member list offers: "Moved out" for someone the
// reader cannot remove, and may ask about now.
func (s standing) canAskMovedOut(actor, target uuid.UUID) bool {
	return !s.canRemove(actor, target) && s.movedOutRefusal(actor, target) == nil
}

// The reasons an app branches on (the error answer's "reason").
const (
	// ReasonMovedInBeforeYou: the person moved in before you; ask "Moved
	// out" instead.
	ReasonMovedInBeforeYou = "moved_in_before_you"
	ReasonAlreadyAsked     = "already_asked"
	ReasonAlreadyLeaving   = "already_leaving"
	ReasonAskedRecently    = "asked_recently"
	ReasonNotAsked         = "not_asked"
	ReasonUndoExpired      = "undo_expired"
	ReasonNotRemoved       = "not_removed"
	ReasonOthersLiveHere   = "others_live_here"
)

type membershipMemoKey struct{}

// membershipMemo holds the memberships confirmed, and the lists read, during
// one request.
type membershipMemo struct {
	mu        sync.Mutex
	confirmed map[[2]uuid.UUID]struct{}
	lists     map[uuid.UUID]models.List
}

// WithMembershipMemo returns a context in which a household membership, once
// confirmed, is not looked up again, nor a list once read: for one request
// that runs many item writes against the same household (POST /lists/ops),
// none of which changes a list. A refusal is never remembered.
func WithMembershipMemo(ctx context.Context) context.Context {
	return context.WithValue(ctx, membershipMemoKey{}, &membershipMemo{
		confirmed: map[[2]uuid.UUID]struct{}{},
		lists:     map[uuid.UUID]models.List{},
	})
}

func (m *membershipMemo) has(groupID, userID uuid.UUID) bool {
	if m == nil {
		return false
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	_, ok := m.confirmed[[2]uuid.UUID{groupID, userID}]
	return ok
}

func (m *membershipMemo) add(groupID, userID uuid.UUID) {
	if m == nil {
		return
	}
	m.mu.Lock()
	m.confirmed[[2]uuid.UUID{groupID, userID}] = struct{}{}
	m.mu.Unlock()
}

func (m *membershipMemo) list(id uuid.UUID) (models.List, bool) {
	if m == nil {
		return models.List{}, false
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	list, ok := m.lists[id]
	return list, ok
}

func (m *membershipMemo) addList(list models.List) {
	if m == nil {
		return
	}
	m.mu.Lock()
	m.lists[list.ID] = list
	m.mu.Unlock()
}
