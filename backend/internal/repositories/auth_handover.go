package repositories

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// A hand-over's code is a row of oauth_handoffs, as a provider sign-in's is:
// a digest that signs one person in, once, for a short while.

// Handover reads whose code this is and the names of their households, while
// it can still be used.
func (r *AuthRepository) Handover(ctx context.Context, codeHash string) (*models.User, []string, error) {
	user, households := &models.User{IsActive: true}, []string{}
	err := r.db.QueryRow(ctx, `
		SELECT u.id, u.email, u.first_name, u.last_name, u.avatar_url, u.is_verified, u.is_guest,
			u.tips_emails_enabled, u.language, u.password_hash, u.created_at, u.updated_at,
			ARRAY(
				SELECT g.name FROM group_memberships gm JOIN groups g ON g.id = gm.group_id
				WHERE gm.user_id = u.id AND `+livesThere+`
				ORDER BY gm.joined_at, g.name
			)
		FROM oauth_handoffs h JOIN users u ON u.id = h.user_id
		WHERE h.code_hash = $1 AND h.used_at IS NULL AND h.expires_at > NOW()
		  AND u.is_active AND u.is_verified AND u.deleted_at IS NULL
	`, codeHash).Scan(&user.ID, &user.Email, &user.FirstName, &user.LastName, &user.AvatarURL, &user.IsVerified,
		&user.IsGuest, &user.TipsEmailsEnabled, &user.Language, &user.PasswordHash, &user.CreatedAt, &user.UpdatedAt, &households)
	if err != nil {
		return nil, nil, err
	}
	return user, households, nil
}

// TakeHandover spends the code and saves with in the same transaction. A code
// that was spent or ran out meanwhile answers pgx.ErrNoRows and saves nothing.
func (r *AuthRepository) TakeHandover(ctx context.Context, codeHash string, with trip.Statement) error {
	return trip.Save(ctx, r.db, trip.Some(pgx.ErrNoRows, `
		UPDATE oauth_handoffs SET used_at = NOW()
		WHERE code_hash = $1 AND used_at IS NULL AND expires_at > NOW()`, codeHash), with)
}

// HandoverTaken reports whether a code of userID's was used.
func (r *AuthRepository) HandoverTaken(ctx context.Context, codeHash string, userID uuid.UUID) (bool, error) {
	var taken bool
	err := r.db.QueryRow(ctx, `
		SELECT used_at IS NOT NULL FROM oauth_handoffs
		WHERE code_hash = $1 AND user_id = $2 AND (used_at IS NOT NULL OR expires_at > NOW())`,
		codeHash, userID).Scan(&taken)
	return taken, err
}
