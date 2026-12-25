package repositories

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// AuthRepository provides data access for auth-related entities.
type AuthRepository struct {
	db DBTX
}

// Push registrations are deliberately bounded. A user normally has one
// subscription per browser/device; retaining a small rolling window handles
// reinstalls and stale browser profiles without allowing unbounded rows.
const (
	MaxPushSubscriptionsPerUser = 10
	MaxDeviceTokensPerUser      = 10
)

// NewAuthRepository creates a new AuthRepository.
func NewAuthRepository(db DBTX) *AuthRepository {
	return &AuthRepository{db: db}
}

// CreateOAuthAccount inserts a new OAuth account link.
func (r *AuthRepository) CreateOAuthAccount(ctx context.Context, account *models.OAuthAccount) error {
	if account.ID == uuid.Nil {
		account.ID = uuid.New()
	}
	query := `
		INSERT INTO oauth_accounts (id, user_id, provider, provider_user_id)
		VALUES ($1, $2, $3, $4)
	`
	_, err := r.db.Exec(ctx, query,
		account.ID,
		account.UserID,
		account.Provider,
		account.ProviderUserID,
	)
	if err != nil {
		return err
	}
	return nil
}

// GetOAuthByProviderID retrieves an OAuth account by provider and provider user ID.
func (r *AuthRepository) GetOAuthByProviderID(ctx context.Context, provider, providerUserID string) (*models.OAuthAccount, error) {
	query := `
		SELECT id, user_id, provider, provider_user_id
		FROM oauth_accounts
		WHERE provider = $1 AND provider_user_id = $2
	`
	var account models.OAuthAccount
	err := r.db.QueryRow(ctx, query, provider, providerUserID).Scan(
		&account.ID,
		&account.UserID,
		&account.Provider,
		&account.ProviderUserID,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, notFound("oauth account")
		}
		return nil, err
	}
	return &account, nil
}

// CreatePasswordResetToken inserts a new password reset token.
func (r *AuthRepository) CreatePasswordResetToken(ctx context.Context, token *models.PasswordResetToken) error {
	if token.ID == uuid.Nil {
		token.ID = uuid.New()
	}
	query := `
		INSERT INTO password_reset_tokens (id, user_id, token_hash, expires_at, used_at)
		VALUES ($1, $2, $3, $4, $5)
	`
	_, err := r.db.Exec(ctx, query,
		token.ID,
		token.UserID,
		token.Token,
		token.ExpiresAt,
		token.UsedAt,
	)
	if err != nil {
		return err
	}
	return nil
}

// GetPasswordResetToken retrieves a token by its raw token string.
func (r *AuthRepository) GetPasswordResetToken(ctx context.Context, token string) (*models.PasswordResetToken, error) {
	query := `
		SELECT id, user_id, token_hash, expires_at, used_at
		FROM password_reset_tokens
		WHERE token_hash = $1
	`
	var t models.PasswordResetToken
	err := r.db.QueryRow(ctx, query, token).Scan(
		&t.ID,
		&t.UserID,
		&t.Token,
		&t.ExpiresAt,
		&t.UsedAt,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, notFound("token")
		}
		return nil, err
	}
	return &t, nil
}

// ConsumePasswordReset atomically consumes a live reset credential, changes the
// password, and revokes every existing refresh session for the account.
func (r *AuthRepository) ConsumePasswordReset(ctx context.Context, tokenHash, passwordHash string) (uuid.UUID, error) {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	defer tx.Rollback(ctx)
	var userID uuid.UUID
	err = tx.QueryRow(ctx, `
		UPDATE password_reset_tokens
		SET used_at = NOW()
		WHERE token_hash = $1 AND used_at IS NULL AND expires_at > NOW()
		RETURNING user_id
	`, tokenHash).Scan(&userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, fmt.Errorf("token not found or already used")
	}
	if err != nil {
		return uuid.Nil, err
	}
	// The code arrived by email, so the address is proven from here on.
	if _, err = tx.Exec(ctx, `UPDATE users SET password_hash = $1, email_unproven = FALSE, auth_valid_after = NOW(), updated_at = NOW() WHERE id = $2 AND deleted_at IS NULL`, passwordHash, userID); err != nil {
		return uuid.Nil, err
	}
	if _, err = tx.Exec(ctx, `UPDATE auth_sessions SET revoked_at = NOW() WHERE user_id = $1 AND revoked_at IS NULL`, userID); err != nil {
		return uuid.Nil, err
	}
	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, err
	}
	return userID, nil
}

func (r *AuthRepository) UpdatePasswordAndRevokeSessions(ctx context.Context, userID uuid.UUID, passwordHash string) error {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	cmd, err := tx.Exec(ctx, `UPDATE users SET password_hash = $1, auth_valid_after = NOW(), updated_at = NOW() WHERE id = $2 AND deleted_at IS NULL`, passwordHash, userID)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("user")
	}
	if _, err = tx.Exec(ctx, `UPDATE auth_sessions SET revoked_at = NOW() WHERE user_id = $1 AND revoked_at IS NULL`, userID); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// CreateUnprovenUser creates an account that can sign in at once although
// its address was never proven: the path for a server with no email provider,
// where a verification code could not be delivered. email_unproven keeps the
// address from being trusted for OAuth account linking.
func (r *AuthRepository) CreateUnprovenUser(ctx context.Context, user *models.User) error {
	if user.ID == uuid.Nil {
		user.ID = uuid.New()
	}
	now := time.Now().UTC()
	user.CreatedAt, user.UpdatedAt = now, now
	return r.db.QueryRow(ctx, `
		INSERT INTO users (id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, email_unproven, created_at, updated_at)
		VALUES ($1,$2,$3,$4,$5,$6,$7,TRUE,FALSE,$8,TRUE,$9,$10)
		RETURNING id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, created_at, updated_at
	`, user.ID, user.Email, user.PasswordHash, user.FirstName, user.LastName, user.AvatarURL,
		user.IsActive, user.TipsEmailsEnabled, user.CreatedAt, user.UpdatedAt).Scan(
		&user.ID, &user.Email, &user.PasswordHash, &user.FirstName, &user.LastName,
		&user.AvatarURL, &user.IsActive, &user.IsVerified, &user.IsGuest, &user.TipsEmailsEnabled, &user.CreatedAt, &user.UpdatedAt,
	)
}

// UpgradeGuestUnproven turns a guest into a full account in place, keeping its
// data, on a server with no email provider: like CreateUnprovenUser, the
// address is recorded as claimed, not proven. It fails with pgx.ErrNoRows
// when the row is no longer an active guest.
func (r *AuthRepository) UpgradeGuestUnproven(ctx context.Context, guestID uuid.UUID, email, passwordHash, firstName, lastName string) (*models.User, error) {
	var user models.User
	err := r.db.QueryRow(ctx, `
		UPDATE users
		SET email = $2, password_hash = $3, first_name = $4, last_name = $5,
		    is_guest = FALSE, is_verified = TRUE, email_unproven = TRUE, updated_at = NOW()
		WHERE id = $1 AND is_guest AND is_active AND deleted_at IS NULL
		RETURNING id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, created_at, updated_at
	`, guestID, email, passwordHash, firstName, lastName).Scan(
		&user.ID, &user.Email, &user.PasswordHash, &user.FirstName, &user.LastName,
		&user.AvatarURL, &user.IsActive, &user.IsVerified, &user.IsGuest, &user.TipsEmailsEnabled, &user.CreatedAt, &user.UpdatedAt,
	)
	if err != nil {
		return nil, err
	}
	return &user, nil
}

// IsEmailUnproven reports whether the account's address was only claimed,
// never proven by an emailed code or an identity provider.
func (r *AuthRepository) IsEmailUnproven(ctx context.Context, userID uuid.UUID) (bool, error) {
	var unproven bool
	err := r.db.QueryRow(ctx, `SELECT email_unproven FROM users WHERE id = $1`, userID).Scan(&unproven)
	return unproven, err
}

// CreateEmailClaim stores a claim on an address with its one-time code, under
// claim.ID (a new one when unset). A guest claims one address at a time, so its earlier claims
// give way to the new one; claims by different people on one address stay
// apart.
func (r *AuthRepository) CreateEmailClaim(ctx context.Context, claim *models.EmailClaim, tokenHash string, expiresAt time.Time) error {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	if claim.ID == uuid.Nil {
		claim.ID = uuid.New()
	}
	if claim.GuestID != nil {
		if _, err = tx.Exec(ctx, `DELETE FROM email_verification_tokens WHERE user_id = $1 AND used_at IS NULL`, *claim.GuestID); err != nil {
			return err
		}
	}
	if _, err = tx.Exec(ctx, `
		INSERT INTO email_verification_tokens (id, user_id, email, password_hash, first_name, last_name, token_hash, expires_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
	`, claim.ID, claim.GuestID, claim.Email, claim.PasswordHash, claim.FirstName, claim.LastName, tokenHash, expiresAt); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

// RenewEmailClaim gives one pending claim on an address a new code and
// reports whether there was one to renew. With a claim id it renews that claim
// and no other. Without one (apps from before claim references) it renews the
// address's claim only when it is the only one: with two, it cannot tell whose
// verify screen asked. An address an account already owns has nothing pending.
func (r *AuthRepository) RenewEmailClaim(ctx context.Context, claimID uuid.UUID, email, tokenHash string, expiresAt time.Time) (bool, error) {
	cmd, err := r.db.Exec(ctx, `
		UPDATE email_verification_tokens t SET token_hash = $3, expires_at = $4
		WHERE t.email = $2 AND t.used_at IS NULL
		AND CASE WHEN $1::uuid IS NULL
			THEN (SELECT count(*) FROM email_verification_tokens p WHERE p.email = $2 AND p.used_at IS NULL) = 1
			ELSE t.id = $1
		END
		AND NOT EXISTS (SELECT 1 FROM users WHERE email = $2 AND is_verified AND deleted_at IS NULL)
	`, nilIfZero(claimID), email, tokenHash, expiresAt)
	if err != nil {
		return false, err
	}
	return cmd.RowsAffected() == 1, nil
}

func nilIfZero(id uuid.UUID) *uuid.UUID {
	if id == uuid.Nil {
		return nil
	}
	return &id
}

// PendingClaims returns the newest claims still waiting on an address, each
// with its ID and chosen password hash, so sign-in can tell someone whose
// address is not proven yet from a wrong password, and name their claim.
func (r *AuthRepository) PendingClaims(ctx context.Context, email string) ([]models.EmailClaim, error) {
	rows, err := r.db.Query(ctx, `
		SELECT id, password_hash FROM email_verification_tokens
		WHERE email = $1 AND used_at IS NULL
		ORDER BY created_at DESC, id DESC
		LIMIT 3
	`, email)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (models.EmailClaim, error) {
		var c models.EmailClaim
		err := row.Scan(&c.ID, &c.PasswordHash)
		return c, err
	})
}

// errEmailOwned means a claim's address already belongs to an account.
var errEmailOwned = errors.New("email address already belongs to an account")

// ConsumeEmailVerification proves the claim a code belongs to and returns the
// account that now owns its address: a new account for a sign-up, the guest
// itself for an upgrade. With a claim id the code proves that claim or
// nothing; without one (a code from an email link) it proves whichever claim
// it was issued for. The first proof of an address wins. Ownership changes
// hands here, so an upgraded guest loses every session issued before the
// proof, and every other claim pending on the address dies with it.
func (r *AuthRepository) ConsumeEmailVerification(ctx context.Context, tokenHash string, onlyClaim uuid.UUID) (uuid.UUID, error) {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return uuid.Nil, err
	}
	defer tx.Rollback(ctx)
	var claimID uuid.UUID
	var claim models.EmailClaim
	if err = tx.QueryRow(ctx, `
		SELECT id, email, password_hash, first_name, last_name, user_id
		FROM email_verification_tokens
		WHERE token_hash = $1 AND used_at IS NULL AND expires_at > NOW()
		AND ($2::uuid IS NULL OR id = $2)
		FOR UPDATE
	`, tokenHash, nilIfZero(onlyClaim)).Scan(&claimID, &claim.Email, &claim.PasswordHash, &claim.FirstName, &claim.LastName, &claim.GuestID); err != nil {
		return uuid.Nil, err
	}
	if err = releaseUnprovenHolder(ctx, tx, &claim); err != nil {
		return uuid.Nil, err
	}

	var userID uuid.UUID
	if claim.GuestID == nil {
		userID = uuid.New()
		if _, err = tx.Exec(ctx, `
			INSERT INTO users (id, email, password_hash, first_name, last_name, is_active, is_verified, is_guest, tips_emails_enabled, created_at, updated_at)
			VALUES ($1, $2, $3, $4, $5, TRUE, TRUE, FALSE, TRUE, NOW(), NOW())
		`, userID, claim.Email, claim.PasswordHash, claim.FirstName, claim.LastName); err != nil {
			return uuid.Nil, err
		}
	} else {
		userID = *claim.GuestID
		cmd, err := tx.Exec(ctx, `
			UPDATE users
			SET email = $2, password_hash = $3, first_name = $4, last_name = $5,
			    is_guest = FALSE, is_verified = TRUE, email_unproven = FALSE,
			    auth_valid_after = NOW(), updated_at = NOW()
			WHERE id = $1 AND is_guest AND is_active AND deleted_at IS NULL
		`, userID, claim.Email, claim.PasswordHash, claim.FirstName, claim.LastName)
		if err != nil {
			return uuid.Nil, err
		}
		if cmd.RowsAffected() != 1 {
			return uuid.Nil, pgx.ErrNoRows
		}
		if _, err = tx.Exec(ctx, `UPDATE auth_sessions SET revoked_at = NOW() WHERE user_id = $1 AND revoked_at IS NULL`, userID); err != nil {
			return uuid.Nil, err
		}
	}

	if _, err = tx.Exec(ctx, `UPDATE email_verification_tokens SET used_at = NOW(), user_id = $2, password_hash = NULL WHERE id = $1`, claimID, userID); err != nil {
		return uuid.Nil, err
	}
	if _, err = tx.Exec(ctx, `DELETE FROM email_verification_tokens WHERE used_at IS NULL AND (email = $1 OR user_id = $2)`, claim.Email, userID); err != nil {
		return uuid.Nil, err
	}
	if err = tx.Commit(ctx); err != nil {
		return uuid.Nil, err
	}
	return userID, nil
}

// releaseUnprovenHolder clears the way for a claim's proof. An address
// belongs to whoever proves it, so a row holding it unproven (a sign-up or a
// guest conversion from before claims carried their own address) gives it
// up: a guest goes back to being a plain guest, a pending sign-up, which can
// never have been signed in to, is retired. An account that proved the
// address keeps it, and the claim fails.
func releaseUnprovenHolder(ctx context.Context, tx pgx.Tx, claim *models.EmailClaim) error {
	var holderID uuid.UUID
	var verified, guest bool
	err := tx.QueryRow(ctx, `
		SELECT id, is_verified, is_guest FROM users WHERE email = $1 AND deleted_at IS NULL FOR UPDATE
	`, claim.Email).Scan(&holderID, &verified, &guest)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return err
	}
	if claim.GuestID != nil && holderID == *claim.GuestID {
		return nil
	}
	if verified {
		return errEmailOwned
	}
	if guest {
		_, err = tx.Exec(ctx, `
			UPDATE users SET email = 'guest_' || gen_random_uuid()::text || '@mitlist.local',
			    password_hash = '', is_verified = TRUE, updated_at = NOW()
			WHERE id = $1
		`, holderID)
		return err
	}
	_, err = tx.Exec(ctx, `
		UPDATE users SET email = 'deleted+' || id::text || '@deleted.invalid', password_hash = '',
		    is_active = FALSE, auth_valid_after = NOW(), deleted_at = NOW(), updated_at = NOW()
		WHERE id = $1
	`, holderID)
	return err
}

// ReserveLoginAttempt atomically consumes one attempt from a database-backed
// fixed window, so throttling remains effective across API replicas.
func (r *AuthRepository) ReserveLoginAttempt(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error) {
	return r.ReserveLoginAttempts(ctx, LoginLimit{identifier, limit, window})
}

// LoginLimit is how many attempts identifier has in a window.
type LoginLimit struct {
	Identifier string
	Limit      int
	Window     time.Duration
}

// ReserveLoginAttempts consumes one attempt of each limit, in order, and none
// after one that is spent, which it reports. The counts are not waited for to
// reach the disk: a server that dies forgets the last few.
func (r *AuthRepository) ReserveLoginAttempts(ctx context.Context, limits ...LoginLimit) (bool, error) {
	allowed := make([]bool, len(limits))
	count := make([]trip.Statement, 0, len(limits)+1)
	count = append(count, trip.Statement{SQL: `SET LOCAL synchronous_commit = off`})
	var before []string
	var most []int32
	for i, l := range limits {
		count = append(count, trip.Statement{SQL: `
			INSERT INTO auth_login_limits (identifier, attempt_count, window_started_at)
			SELECT $1, 1, NOW() WHERE NOT EXISTS (
				SELECT 1 FROM unnest($4::text[], $5::int[]) AS b(identifier, most)
				JOIN auth_login_limits l ON l.identifier = b.identifier WHERE l.attempt_count > b.most)
			ON CONFLICT (identifier) DO UPDATE SET
				attempt_count = CASE
					WHEN auth_login_limits.window_started_at <= NOW() - make_interval(secs => $2) THEN 1
					ELSE auth_login_limits.attempt_count + 1
				END,
				window_started_at = CASE
					WHEN auth_login_limits.window_started_at <= NOW() - make_interval(secs => $2) THEN NOW()
					ELSE auth_login_limits.window_started_at
				END
			RETURNING attempt_count <= $3`,
			Args: []any{l.Identifier, int(l.Window.Seconds()), l.Limit, slices.Clone(before), slices.Clone(most)},
			Rows: func(rows pgx.Rows) error {
				for rows.Next() { // none after one that is spent
					if err := rows.Scan(&allowed[i]); err != nil {
						return err
					}
				}
				return rows.Err()
			}})
		before, most = append(before, l.Identifier), append(most, int32(l.Limit))
	}
	err := trip.Save(ctx, r.db, count...)
	return err == nil && !slices.Contains(allowed, false), err
}

// AttemptsSpent reports, without spending one, whether the identifier's
// current window (see ReserveLoginAttempt) already holds limit attempts.
func (r *AuthRepository) AttemptsSpent(ctx context.Context, identifier string, limit int, window time.Duration) (bool, error) {
	var spent bool
	err := r.db.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM auth_login_limits
			WHERE identifier = $1
			  AND window_started_at > NOW() - make_interval(secs => $2)
			  AND attempt_count >= $3
		)
	`, identifier, int(window.Seconds()), limit).Scan(&spent)
	return spent, err
}

func (r *AuthRepository) ClearLoginAttempts(ctx context.Context, identifiers ...string) error {
	_, err := r.db.Exec(ctx, `DELETE FROM auth_login_limits WHERE identifier = ANY($1)`, identifiers)
	return err
}

// ConsumeToken marks a password reset token as used.
func (r *AuthRepository) ConsumeToken(ctx context.Context, id uuid.UUID) error {
	query := `
		UPDATE password_reset_tokens
		SET used_at = $1
		WHERE id = $2 AND used_at IS NULL
	`
	now := time.Now().UTC()
	cmd, err := r.db.Exec(ctx, query, now, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return fmt.Errorf("token not found or already used")
	}
	return nil
}

// CreatePushSubscription inserts a new push subscription.
func (r *AuthRepository) CreatePushSubscription(ctx context.Context, sub *models.PushSubscription) error {
	if sub.ID == uuid.Nil {
		sub.ID = uuid.New()
	}
	now := time.Now().UTC()
	sub.CreatedAt = now
	return trip.Save(ctx, r.db, lockingPushRegistrationOwner(sub.UserID), trip.Statement{SQL: `
		INSERT INTO push_subscriptions (id, user_id, endpoint, p256dh, auth, created_at)
		VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (endpoint) DO UPDATE SET
			user_id = EXCLUDED.user_id,
			p256dh = EXCLUDED.p256dh,
			auth = EXCLUDED.auth,
			created_at = EXCLUDED.created_at
		RETURNING id, created_at`,
		Args: []any{sub.ID, sub.UserID, sub.Endpoint, sub.P256dh, sub.Auth, sub.CreatedAt},
		Scan: func(row pgx.Row) error { return row.Scan(&sub.ID, &sub.CreatedAt) },
	}, trip.Statement{SQL: `
		DELETE FROM push_subscriptions
		WHERE user_id = $1
		  AND id NOT IN (
			SELECT id FROM push_subscriptions
			WHERE user_id = $1
			ORDER BY created_at DESC, id DESC
			LIMIT $2
		)
	`, Args: []any{sub.UserID, MaxPushSubscriptionsPerUser}})
}

// ListPushSubscriptionsByUser returns all push subscriptions for a user.
func (r *AuthRepository) ListPushSubscriptionsByUser(ctx context.Context, userID uuid.UUID) ([]models.PushSubscription, error) {
	query := `
		SELECT ps.id, ps.user_id, ps.endpoint, ps.p256dh, ps.auth, ps.created_at, COALESCE(u.language, '')
		FROM push_subscriptions ps
		JOIN users u ON u.id = ps.user_id
		WHERE ps.user_id = $1
		ORDER BY ps.created_at DESC, ps.id DESC
	`
	rows, err := r.db.Query(ctx, query, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var subs []models.PushSubscription
	for rows.Next() {
		var sub models.PushSubscription
		if err := rows.Scan(
			&sub.ID,
			&sub.UserID,
			&sub.Endpoint,
			&sub.P256dh,
			&sub.Auth,
			&sub.CreatedAt,
			&sub.Language,
		); err != nil {
			return nil, err
		}
		subs = append(subs, sub)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return subs, nil
}

// ListPushSubscriptionsByUserIDs returns push subscriptions grouped by user_id.
func (r *AuthRepository) ListPushSubscriptionsByUserIDs(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID][]models.PushSubscription, error) {
	out := make(map[uuid.UUID][]models.PushSubscription)
	if len(userIDs) == 0 {
		return out, nil
	}
	rows, err := r.db.Query(ctx, `
		SELECT ps.id, ps.user_id, ps.endpoint, ps.p256dh, ps.auth, ps.created_at, COALESCE(u.language, '')
		FROM push_subscriptions ps
		JOIN users u ON u.id = ps.user_id
		WHERE ps.user_id = ANY($1)
		ORDER BY ps.user_id ASC, ps.created_at DESC, ps.id DESC
	`, userIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var sub models.PushSubscription
		if err := rows.Scan(&sub.ID, &sub.UserID, &sub.Endpoint, &sub.P256dh, &sub.Auth, &sub.CreatedAt, &sub.Language); err != nil {
			return nil, err
		}
		out[sub.UserID] = append(out[sub.UserID], sub)
	}
	return out, rows.Err()
}

// DeletePushSubscription removes a push subscription by ID.
func (r *AuthRepository) DeletePushSubscription(ctx context.Context, id uuid.UUID) error {
	query := `DELETE FROM push_subscriptions WHERE id = $1`
	cmd, err := r.db.Exec(ctx, query, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("push subscription")
	}
	return nil
}

// ---------------------------------------------------------------------------
// Device tokens (FCM — mobile push)
// ---------------------------------------------------------------------------

// SaveDeviceToken upserts an FCM device token for a user. relayKey is the
// install's push relay key, or nil; registering again without one clears it.
func (r *AuthRepository) SaveDeviceToken(ctx context.Context, userID uuid.UUID, platform, token string, relayKey []byte) (*models.DeviceToken, error) {
	var dt models.DeviceToken
	err := trip.Save(ctx, r.db, lockingPushRegistrationOwner(userID), trip.Statement{SQL: `
		INSERT INTO device_tokens (user_id, platform, token, relay_key)
		VALUES ($1, $2, $3, $4)
		ON CONFLICT (token) DO UPDATE SET
			user_id = EXCLUDED.user_id,
			platform = EXCLUDED.platform,
			relay_key = EXCLUDED.relay_key,
			created_at = NOW()
		RETURNING id, user_id, platform, token, created_at, relay_key`,
		Args: []any{userID, platform, token, relayKey},
		Scan: func(row pgx.Row) error {
			return row.Scan(&dt.ID, &dt.UserID, &dt.Platform, &dt.Token, &dt.CreatedAt, &dt.RelayKey)
		},
	}, trip.Statement{SQL: `
		DELETE FROM device_tokens
		WHERE user_id = $1
		  AND id NOT IN (
			SELECT id FROM device_tokens
			WHERE user_id = $1
			ORDER BY created_at DESC, id DESC
			LIMIT $2
		)
	`, Args: []any{userID, MaxDeviceTokensPerUser}})
	if err != nil {
		return nil, err
	}
	return &dt, nil
}

// Serialize registration/pruning for a user so parallel requests cannot each
// observe the same pre-prune set and leave more than the configured cap.
func lockingPushRegistrationOwner(userID uuid.UUID) trip.Statement {
	var id uuid.UUID
	return trip.Exactly(fmt.Errorf("lock push registration owner: %w", pgx.ErrNoRows), 1, oneRow(&id),
		`SELECT id FROM users WHERE id = $1 AND deleted_at IS NULL FOR UPDATE`, userID)
}

// ListDeviceTokensByUser returns all device tokens for a user.
func (r *AuthRepository) ListDeviceTokensByUser(ctx context.Context, userID uuid.UUID) ([]models.DeviceToken, error) {
	query := `
		SELECT dt.id, dt.user_id, dt.platform, dt.token, dt.created_at, dt.relay_key, COALESCE(u.language, '')
		FROM device_tokens dt
		JOIN users u ON u.id = dt.user_id
		WHERE dt.user_id = $1
		ORDER BY dt.created_at DESC
	`
	rows, err := r.db.Query(ctx, query, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var tokens []models.DeviceToken
	for rows.Next() {
		var dt models.DeviceToken
		if err := rows.Scan(&dt.ID, &dt.UserID, &dt.Platform, &dt.Token, &dt.CreatedAt, &dt.RelayKey, &dt.Language); err != nil {
			return nil, err
		}
		tokens = append(tokens, dt)
	}
	return tokens, rows.Err()
}

// ListDeviceTokensByUserIDs returns device tokens grouped by user_id.
func (r *AuthRepository) ListDeviceTokensByUserIDs(ctx context.Context, userIDs []uuid.UUID) (map[uuid.UUID][]models.DeviceToken, error) {
	out := make(map[uuid.UUID][]models.DeviceToken)
	if len(userIDs) == 0 {
		return out, nil
	}
	rows, err := r.db.Query(ctx, `
		SELECT dt.id, dt.user_id, dt.platform, dt.token, dt.created_at, dt.relay_key, COALESCE(u.language, '')
		FROM device_tokens dt
		JOIN users u ON u.id = dt.user_id
		WHERE dt.user_id = ANY($1)
		ORDER BY dt.user_id ASC, dt.created_at DESC
	`, userIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var dt models.DeviceToken
		if err := rows.Scan(&dt.ID, &dt.UserID, &dt.Platform, &dt.Token, &dt.CreatedAt, &dt.RelayKey, &dt.Language); err != nil {
			return nil, err
		}
		out[dt.UserID] = append(out[dt.UserID], dt)
	}
	return out, rows.Err()
}

// DeleteDeviceToken removes a device token by ID, scoped to the owning user.
func (r *AuthRepository) DeleteDeviceToken(ctx context.Context, userID, id uuid.UUID) error {
	query := `DELETE FROM device_tokens WHERE id = $1 AND user_id = $2`
	cmd, err := r.db.Exec(ctx, query, id, userID)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("device token")
	}
	return nil
}

func (r *AuthRepository) CreateOAuthHandoff(ctx context.Context, codeHash string, userID uuid.UUID, expiresAt time.Time) error {
	_, err := r.db.Exec(ctx, `INSERT INTO oauth_handoffs (code_hash, user_id, expires_at) VALUES ($1, $2, $3)`, codeHash, userID, expiresAt)
	return err
}

func (r *AuthRepository) ConsumeOAuthHandoff(ctx context.Context, codeHash string) (uuid.UUID, error) {
	var userID uuid.UUID
	err := r.db.QueryRow(ctx, `
		UPDATE oauth_handoffs SET used_at = NOW()
		WHERE code_hash = $1 AND used_at IS NULL AND expires_at > NOW()
		RETURNING user_id
	`, codeHash).Scan(&userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, fmt.Errorf("oauth handoff not found or already used")
	}
	return userID, err
}
