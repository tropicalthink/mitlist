package services

import (
	"context"
	"errors"
	"sync"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
)

func isGroupMember(m *models.GroupMembership) bool {
	return m.Role == "admin" || m.Role == "member"
}

func isGroupAdmin(m *models.GroupMembership) bool {
	return m.Role == "admin"
}

// requireGroupMember returns a *api.PermissionDeniedError (which unwraps to
// api.ErrPermissionDenied) unless userID has role "admin" or "member" in
// groupID. Other repository errors are propagated unchanged.
func requireGroupMember(ctx context.Context, groups GroupMembershipChecker, groupID, userID uuid.UUID) error {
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

// requireGroupAdmin returns a *api.PermissionDeniedError (which unwraps to
// api.ErrPermissionDenied) unless userID has role "admin" in groupID.
// Other repository errors are propagated unchanged.
func requireGroupAdmin(ctx context.Context, groups GroupMembershipChecker, groupID, userID uuid.UUID) error {
	m, err := groups.GetMembership(ctx, groupID, userID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return &api.PermissionDeniedError{}
		}
		return err
	}
	if !isGroupAdmin(m) {
		return &api.PermissionDeniedError{}
	}
	return nil
}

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
