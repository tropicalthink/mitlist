package repositories

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ListFollowRepository keeps who follows a list's notifications in a big
// household (plans/067, D-59; migration 000111). A member follows a list they
// opened or added to, unless they set "Notify me" themselves.
type ListFollowRepository struct {
	db DBTX
}

// NewListFollowRepository creates a ListFollowRepository.
func NewListFollowRepository(db DBTX) *ListFollowRepository {
	return &ListFollowRepository{db: db}
}

// ListFollow is one member's setting for one list.
type ListFollow struct {
	// Notify is whether the member hears about the list: their own choice,
	// else whether they have opened it.
	Notify bool
	// Chosen is true when Notify is the member's own choice.
	Chosen bool
	// Members is the household's current member count.
	Members int
}

// ErrListNotVisible is returned for a list the user is not a current member
// of the household of (or that does not exist).
var ErrListNotVisible = errors.New("list not visible")

// RecordOpened notes that userID opened listID; a no-op error-free when they
// cannot see it.
func (r *ListFollowRepository) RecordOpened(ctx context.Context, listID, userID uuid.UUID) error {
	tag, err := r.db.Exec(ctx, `
		INSERT INTO list_notification_follows (list_id, user_id, opened_at)
		SELECT l.id, $2, NOW()
		FROM lists l
		JOIN group_memberships gm ON gm.group_id = l.group_id AND gm.user_id = $2 AND gm.left_at IS NULL
		WHERE l.id = $1
		ON CONFLICT (list_id, user_id) DO UPDATE SET opened_at = EXCLUDED.opened_at
	`, listID, userID)
	if err != nil {
		return fmt.Errorf("record list opened: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrListNotVisible
	}
	return nil
}

// Get reads userID's setting for listID.
func (r *ListFollowRepository) Get(ctx context.Context, listID, userID uuid.UUID) (ListFollow, error) {
	var f ListFollow
	var notify *bool
	var opened bool
	err := r.db.QueryRow(ctx, `
		SELECT f.notify, f.opened_at IS NOT NULL,
			(SELECT COUNT(*) FROM group_memberships m WHERE m.group_id = l.group_id AND m.left_at IS NULL)
		FROM lists l
		JOIN group_memberships gm ON gm.group_id = l.group_id AND gm.user_id = $2 AND gm.left_at IS NULL
		LEFT JOIN list_notification_follows f ON f.list_id = l.id AND f.user_id = $2
		WHERE l.id = $1
	`, listID, userID).Scan(&notify, &opened, &f.Members)
	if errors.Is(err, pgx.ErrNoRows) {
		return f, ErrListNotVisible
	}
	if err != nil {
		return f, fmt.Errorf("get list follow: %w", err)
	}
	f.Chosen = notify != nil
	f.Notify = opened
	if notify != nil {
		f.Notify = *notify
	}
	return f, nil
}

// SetNotify records userID's own choice for listID.
func (r *ListFollowRepository) SetNotify(ctx context.Context, listID, userID uuid.UUID, notify bool) error {
	tag, err := r.db.Exec(ctx, `
		INSERT INTO list_notification_follows (list_id, user_id, notify)
		SELECT l.id, $2, $3
		FROM lists l
		JOIN group_memberships gm ON gm.group_id = l.group_id AND gm.user_id = $2 AND gm.left_at IS NULL
		WHERE l.id = $1
		ON CONFLICT (list_id, user_id) DO UPDATE SET notify = EXCLUDED.notify
	`, listID, userID, notify)
	if err != nil {
		return fmt.Errorf("set list notify: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrListNotVisible
	}
	return nil
}
