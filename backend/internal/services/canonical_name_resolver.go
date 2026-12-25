package services

import (
	"context"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/trip"
)

// CanonicalNameResolver links a grocery-like name to the shared grocery graph.
// Generation flows treat resolution as best-effort and remain usable when it
// is unavailable or a name is not represented in the catalog.
type CanonicalNameResolver func(ctx context.Context, groupID uuid.UUID, name string) (*uuid.UUID, error)

// all links names, asked together: nil for one it does not know or cannot
// look up.
func (resolve CanonicalNameResolver) all(ctx context.Context, groupID uuid.UUID, names []string) []*uuid.UUID {
	links := make([]*uuid.UUID, len(names))
	if resolve == nil {
		return links
	}
	asks := make([]func(context.Context) error, len(names))
	for i, name := range names {
		asks[i] = func(ctx context.Context) error {
			if link, err := resolve(ctx, groupID, name); err == nil {
				links[i] = link
			}
			return nil
		}
	}
	_ = trip.Together(ctx, asks...)
	return links
}
