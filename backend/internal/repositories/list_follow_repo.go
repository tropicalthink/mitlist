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

// RecordOpened notes that userID opened listID, and answers their setting for
// it.
func (r *ListFollowRepository) RecordOpened(ctx context.Context, listID, userID uuid.UUID) (ListFollow, error) {
	return r.set(ctx, "opened_at", "NOW()", listID, userID)
}

// SetNotify records userID's own choice for listID, and answers their setting.
func (r *ListFollowRepository) SetNotify(ctx context.Context, listID, userID uuid.UUID, notify bool) (ListFollow, error) {
	return r.set(ctx, "notify", "$3", listID, userID, notify)
}

// set sets one column of userID's row for listID where they live with it, and
// reads what the row then says.
func (r *ListFollowRepository) set(ctx context.Context, column, value string, args ...any) (ListFollow, error) {
	var f ListFollow
	var notify *bool
	var opened bool
	err := r.db.QueryRow(ctx, `
		WITH visible AS (
			SELECT l.id, l.group_id FROM lists l
			JOIN group_memberships gm ON gm.group_id = l.group_id AND gm.user_id = $2 AND gm.left_at IS NULL
			WHERE l.id = $1
		), saved AS (
			INSERT INTO list_notification_follows (list_id, user_id, `+column+`)
			SELECT id, $2, `+value+` FROM visible
			ON CONFLICT (list_id, user_id) DO UPDATE SET `+column+` = EXCLUDED.`+column+`
			RETURNING notify, opened_at IS NOT NULL AS opened
		)
		SELECT saved.notify, saved.opened,
			(SELECT COUNT(*) FROM group_memberships m WHERE m.group_id = visible.group_id AND m.left_at IS NULL)
		FROM saved, visible`, args...).Scan(&notify, &opened, &f.Members)
	if errors.Is(err, pgx.ErrNoRows) {
		return f, ErrListNotVisible
	}
	if err != nil {
		return f, fmt.Errorf("set list follow: %w", err)
	}
	f.Chosen = notify != nil
	f.Notify = opened
	if notify != nil {
		f.Notify = *notify
	}
	return f, nil
}
