package repositories

import (
	"context"
	"slices"

	"github.com/google/uuid"
)

// A group scope narrows the households a request's caller counts as a member
// of. The auth middleware sets one for a request authenticated by an
// integration or widget credential: that credential's households. Every query
// here that decides the caller's membership honours it, so such a request
// reaches only those households whatever ids, headers or body it sends.
// A context without a scope (an app session, a job) sees every membership.
type groupScopeKey struct{}

// WithGroupScope limits ctx to groupIDs. An empty list allows none.
func WithGroupScope(ctx context.Context, groupIDs []uuid.UUID) context.Context {
	return context.WithValue(ctx, groupScopeKey{}, append([]uuid.UUID{}, groupIDs...))
}

func inGroupScope(ctx context.Context, groupID uuid.UUID) bool {
	ids, scoped := ctx.Value(groupScopeKey{}).([]uuid.UUID)
	return !scoped || slices.Contains(ids, groupID)
}

// OutsideGroupScope reports a request narrowed to some households acting on
// something that belongs to another one. Something of no household (a
// personal recipe or cookbook) is the caller's own and stays in reach.
func OutsideGroupScope(ctx context.Context, groupID *uuid.UUID) bool {
	return groupID != nil && !inGroupScope(ctx, *groupID)
}

// groupScopeArg is the argument for a membership query's
// "($n::uuid[] IS NULL OR gm.group_id = ANY($n))": NULL without a scope.
func groupScopeArg(ctx context.Context) any {
	if ids, scoped := ctx.Value(groupScopeKey{}).([]uuid.UUID); scoped {
		return ids
	}
	return nil
}
