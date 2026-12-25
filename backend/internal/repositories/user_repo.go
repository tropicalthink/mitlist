package repositories

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// UserRepository provides data access for users.
type UserRepository struct {
	db DBTX
}

// NewUserRepository creates a new UserRepository.
func NewUserRepository(db DBTX) *UserRepository {
	return &UserRepository{db: db}
}

// HasActiveAccount reports whether any active account that is not a guest
// exists, which SIGNUP_MODE uses to let a fresh server's first account in.
func (r *UserRepository) HasActiveAccount(ctx context.Context) (bool, error) {
	var exists bool
	err := r.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM users WHERE NOT is_guest AND is_active)`).Scan(&exists)
	return exists, err
}

// Create inserts a new user and populates generated fields.
func (r *UserRepository) Create(ctx context.Context, user *models.User) error {
	return insertingUser(user).Run(ctx, r.db)
}

// CreateGuest creates a guest with their language and time zone ("" for
// unknown), and opens their session, all or nothing.
func (r *UserRepository) CreateGuest(ctx context.Context, user *models.User, timeZone string, session ...trip.Statement) error {
	return trip.Save(ctx, r.db, append([]trip.Statement{insertingUser(user), {
		SQL:  `UPDATE users SET language = $2, time_zone = NULLIF($3, '') WHERE id = $1`,
		Args: []any{user.ID, user.Language, timeZone},
	}}, session...)...)
}

func insertingUser(user *models.User) trip.Statement {
	if user.ID == uuid.Nil {
		user.ID = uuid.New()
	}
	now := time.Now().UTC()
	user.CreatedAt = now
	user.UpdatedAt = now
	return trip.Statement{SQL: `
		INSERT INTO users (id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
		RETURNING id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, created_at, updated_at
	`,
		Args: []any{user.ID, user.Email, user.PasswordHash, user.FirstName, user.LastName, user.AvatarURL, user.IsActive,
			user.IsVerified, user.IsGuest, user.TipsEmailsEnabled, user.CreatedAt, user.UpdatedAt},
		Scan: func(row pgx.Row) error {
			return row.Scan(&user.ID, &user.Email, &user.PasswordHash, &user.FirstName, &user.LastName, &user.AvatarURL, &user.IsActive,
				&user.IsVerified, &user.IsGuest, &user.TipsEmailsEnabled, &user.CreatedAt, &user.UpdatedAt)
		}}
}

// GetByID retrieves a user by ID, excluding soft-deleted records.
func (r *UserRepository) GetByID(ctx context.Context, id uuid.UUID) (*models.User, error) {
	query := `
		SELECT id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, language, created_at, updated_at
		FROM users
		WHERE id = $1 AND deleted_at IS NULL
	`
	var user models.User
	err := r.db.QueryRow(ctx, query, id).Scan(
		&user.ID,
		&user.Email,
		&user.PasswordHash,
		&user.FirstName,
		&user.LastName,
		&user.AvatarURL,
		&user.IsActive,
		&user.IsVerified,
		&user.IsGuest,
		&user.TipsEmailsEnabled,
		&user.Language,
		&user.CreatedAt,
		&user.UpdatedAt,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, notFound("user")
		}
		return nil, err
	}
	return &user, nil
}

// accessStands is whether the access token $2, issued at $3, of a users row
// still counts.
const accessStands = `deleted_at IS NULL
			AND is_active
			AND auth_valid_after <= $3
			AND NOT EXISTS (
				SELECT 1 FROM auth_access_revocations r
				WHERE r.jti = $2 AND r.expires_at > NOW()
			)`

// ProvesAccess is a statement that refuses unless GetByAccessToken would let
// the user in, to change things too (services: active and verified).
func (r *UserRepository) ProvesAccess(id uuid.UUID, jti string, issuedAt time.Time) trip.Statement {
	return trip.Check(trip.ErrWaits, `EXISTS (SELECT 1 FROM users WHERE id = $1 AND is_verified AND `+accessStands+`)`, id, jti, issuedAt)
}

// GetByAccessToken loads a user and atomically evaluates the persistent access
// token predicates that would otherwise require a separate database round trip.
func (r *UserRepository) GetByAccessToken(
	ctx context.Context,
	id uuid.UUID,
	jti string,
	issuedAt time.Time,
) (*models.User, bool, error) {
	query := `
		SELECT id, email, password_hash, first_name, last_name, avatar_url,
			is_active, is_verified, is_guest, tips_emails_enabled, language, created_at, updated_at,
			last_active_at,
			` + accessStands + ` AS access_active,
			ARRAY(
				SELECT gm.group_id FROM group_memberships gm
				WHERE gm.user_id = users.id AND ` + livesThere + `
			) AS households,
			guest_last_seen_at
		FROM users
		WHERE id = $1
	`
	var user models.User
	var accessActive bool
	err := r.db.QueryRow(ctx, query, id, jti, issuedAt).Scan(
		&user.ID,
		&user.Email,
		&user.PasswordHash,
		&user.FirstName,
		&user.LastName,
		&user.AvatarURL,
		&user.IsActive,
		&user.IsVerified,
		&user.IsGuest,
		&user.TipsEmailsEnabled,
		&user.Language,
		&user.CreatedAt,
		&user.UpdatedAt,
		&user.LastActiveAt,
		&accessActive,
		&user.Households,
		&user.GuestLastSeenAt,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, false, notFound("user")
		}
		return nil, false, err
	}
	return &user, accessActive, nil
}

// GetByEmail retrieves a user by email, excluding soft-deleted records.
func (r *UserRepository) GetByEmail(ctx context.Context, email string) (*models.User, error) {
	query := `
		SELECT id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, language, created_at, updated_at
		FROM users
		WHERE email = $1 AND deleted_at IS NULL
	`
	var user models.User
	err := r.db.QueryRow(ctx, query, email).Scan(
		&user.ID,
		&user.Email,
		&user.PasswordHash,
		&user.FirstName,
		&user.LastName,
		&user.AvatarURL,
		&user.IsActive,
		&user.IsVerified,
		&user.IsGuest,
		&user.TipsEmailsEnabled,
		&user.Language,
		&user.CreatedAt,
		&user.UpdatedAt,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, notFound("user")
		}
		return nil, err
	}
	return &user, nil
}

// GetByOAuth retrieves a user linked to the given OAuth provider and provider user ID.
func (r *UserRepository) GetByOAuth(ctx context.Context, provider, providerUserID string) (*models.User, error) {
	query := `
		SELECT u.id, u.email, u.password_hash, u.first_name, u.last_name, u.avatar_url, u.is_active, u.is_verified, u.is_guest, u.tips_emails_enabled, u.created_at, u.updated_at
		FROM users u
		JOIN oauth_accounts oa ON oa.user_id = u.id
		WHERE oa.provider = $1 AND oa.provider_user_id = $2 AND u.deleted_at IS NULL
	`
	var user models.User
	err := r.db.QueryRow(ctx, query, provider, providerUserID).Scan(
		&user.ID,
		&user.Email,
		&user.PasswordHash,
		&user.FirstName,
		&user.LastName,
		&user.AvatarURL,
		&user.IsActive,
		&user.IsVerified,
		&user.IsGuest,
		&user.TipsEmailsEnabled,
		&user.CreatedAt,
		&user.UpdatedAt,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, notFound("user")
		}
		return nil, err
	}
	return &user, nil
}

// Update updates a user, using SELECT FOR UPDATE to prevent races.
func (r *UserRepository) Update(ctx context.Context, user *models.User) error {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)

	lockQuery := `SELECT id FROM users WHERE id = $1 AND deleted_at IS NULL FOR UPDATE`
	var id uuid.UUID
	if err := tx.QueryRow(ctx, lockQuery, user.ID).Scan(&id); err != nil {
		if err == pgx.ErrNoRows {
			return notFound("user")
		}
		return err
	}

	user.UpdatedAt = time.Now().UTC()
	updateQuery := `
		UPDATE users
		SET email = $1, password_hash = $2, first_name = $3, last_name = $4, avatar_url = $5,
		    is_active = $6, is_verified = $7, is_guest = $8, tips_emails_enabled = $9, updated_at = $10
		WHERE id = $11 AND deleted_at IS NULL
	`
	cmd, err := tx.Exec(ctx, updateQuery,
		user.Email,
		user.PasswordHash,
		user.FirstName,
		user.LastName,
		user.AvatarURL,
		user.IsActive,
		user.IsVerified,
		user.IsGuest,
		user.TipsEmailsEnabled,
		user.UpdatedAt,
		user.ID,
	)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("user")
	}

	return tx.Commit(ctx)
}

// SetTipsEmailsEnabled flips the onboarding-series opt-out. Unsubscribing an
// account that no longer exists is a no-op, not an error: the person clicked
// a link to make mail stop, and it has.
func (r *UserRepository) SetTipsEmailsEnabled(ctx context.Context, id uuid.UUID, enabled bool) error {
	_, err := r.db.Exec(ctx, `
		UPDATE users SET tips_emails_enabled = $2, updated_at = now()
		WHERE id = $1 AND deleted_at IS NULL
	`, id, enabled)
	return err
}

// SoftDelete removes account credentials and personal profile data while
// retaining the user row as an anonymized tombstone for shared-household
// foreign keys. It also advances auth_valid_after so already-issued access
// tokens stop working immediately, and revokes refresh sessions and recovery
// credentials in the same transaction. The account leaves every household it
// was in; the households it left are returned for the caller to tell.
func (r *UserRepository) SoftDelete(ctx context.Context, id uuid.UUID) (left []EndedMembership, err error) {
	// It touches rows in every corner of a household, so a housemate saving
	// something right then can end up waiting for it while it waits for them.
	// The database breaks one off; the person who pressed Delete need not know.
	for range 3 {
		left, err = r.softDelete(ctx, id)
		if pgErr := (*pgconn.PgError)(nil); !errors.As(err, &pgErr) || pgErr.Code != pgerrcode.DeadlockDetected {
			break
		}
	}
	return left, err
}

func (r *UserRepository) softDelete(ctx context.Context, id uuid.UUID) ([]EndedMembership, error) {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)
	n, left, err := AnonymizeAccounts(ctx, tx, []uuid.UUID{id}, time.Now().UTC())
	if err != nil {
		return nil, err
	}
	if n == 0 {
		return nil, notFound("user")
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	return left, nil
}

// personalDataQueries delete what belongs to an account ($1, the ids) and to
// no one else. What it added to a household (lists, money, chores, notes,
// household recipes and cookbooks, photos) stays for the members who remain,
// pointing at the anonymous tombstone, and billing records stay for their
// statutory period.
var personalDataQueries = []string{
	`DELETE FROM auth_sessions WHERE user_id = ANY($1)`,
	`DELETE FROM password_reset_tokens WHERE user_id = ANY($1)`,
	`DELETE FROM letters WHERE user_id = ANY($1)`,
	`DELETE FROM email_verification_tokens WHERE user_id = ANY($1)`,
	`DELETE FROM oauth_accounts WHERE user_id = ANY($1)`,
	`DELETE FROM oauth_handoffs WHERE user_id = ANY($1)`,
	`DELETE FROM push_subscriptions WHERE user_id = ANY($1)`,
	`DELETE FROM device_tokens WHERE user_id = ANY($1)`,
	// Integration and widget credentials, with their push tokens and the
	// address they were last used from.
	`DELETE FROM integration_credentials WHERE user_id = ANY($1)`,
	// Replays of the account's own responses.
	`DELETE FROM request_idempotency WHERE user_id = ANY($1)`,
	`DELETE FROM notifications WHERE user_id = ANY($1)`,
	`DELETE FROM notification_preferences WHERE user_id = ANY($1)`,
	// Which lists the account opened or chose to hear about.
	`DELETE FROM list_notification_follows WHERE user_id = ANY($1)`,
	// Digests not yet sent to housemates carry the account's name.
	`DELETE FROM list_notification_batches WHERE actor_id = ANY($1)`,
	`DELETE FROM activity_notification_batches WHERE actor_id = ANY($1)`,
	`DELETE FROM onboarding_email_sends WHERE user_id = ANY($1)`,
	`DELETE FROM reengagement_email_sends WHERE user_id = ANY($1)`,
	`DELETE FROM product_events WHERE user_id = ANY($1)`,
	`DELETE FROM chat_sessions WHERE user_id = ANY($1)`,
	// When they were away from home (chore away mode).
	`DELETE FROM member_away WHERE user_id = ANY($1)`,
	// What the service's team said about them (internal/people). That somebody
	// looked stays written down; why, which may name them, does not, except
	// for the deletion itself.
	`DELETE FROM people_labels WHERE user_id = ANY($1)`,
	`UPDATE people_log SET why = '' WHERE person_id = ANY($1) AND action <> 'delete'`,
	// Which floor or kitchen they lived in (sections, plans/064).
	`DELETE FROM household_section_members WHERE user_id = ANY($1)`,
	// Synced personal calendars (and their encrypted ICS links): the
	// calendars, shares, events and overrides cascade from here.
	`DELETE FROM calendar_connections WHERE user_id = ANY($1)`,
	`DELETE FROM recipe_shares WHERE shared_with_user_id = ANY($1)`,
	// A private recipe no one else can open: not planned in a household and
	// not shared with another person.
	`DELETE FROM recipes r WHERE r.user_id = ANY($1) AND r.visibility = 'private'
		AND NOT EXISTS (SELECT 1 FROM meal_plans mp WHERE mp.recipe_id = r.id)
		AND NOT EXISTS (SELECT 1 FROM recipe_shares s WHERE s.recipe_id = r.id)`,
	`DELETE FROM collections WHERE user_id = ANY($1) AND group_id IS NULL`,
}

// AnonymizeAccounts turns live accounts into anonymous tombstones inside the
// caller's transaction: no email, name, password, avatar or settings that
// describe the person, every session cut off at now, their personal data
// deleted (personalDataQueries) and their memberships ended. Account deletion
// and the guest cleanup job both retire accounts through it. It returns how
// many accounts it anonymized and the households they left.
func AnonymizeAccounts(ctx context.Context, db DBTX, ids []uuid.UUID, now time.Time) (int64, []EndedMembership, error) {
	// The households before the accounts. Whoever holds a household and then
	// names one of its people (a list charged as an expense, on a connection
	// of its own) waited for this, and this for them: ten seconds in which
	// nobody could change anything there, and then both failed.
	if _, err := db.Exec(ctx, `
		SELECT 1 FROM groups
		WHERE id IN (SELECT group_id FROM group_memberships WHERE left_at IS NULL AND user_id = ANY($1))
		ORDER BY id FOR UPDATE`, ids); err != nil {
		return 0, nil, fmt.Errorf("lock households: %w", err)
	}
	cmd, err := db.Exec(ctx, `
		UPDATE users
		SET email = 'deleted+' || id::text || '@deleted.invalid',
		    password_hash = '', first_name = '', last_name = '', avatar_url = NULL,
		    language = NULL, time_zone = NULL, last_active_at = NULL,
		    guest_last_seen_at = NULL, tips_emails_enabled = FALSE,
		    is_active = FALSE, is_verified = FALSE, is_guest = FALSE,
		    auth_valid_after = $1, deleted_at = $1, updated_at = $1
		WHERE id = ANY($2) AND deleted_at IS NULL
	`, now, ids)
	if err != nil {
		return 0, nil, err
	}
	if cmd.RowsAffected() == 0 {
		return 0, nil, nil
	}
	for _, query := range personalDataQueries {
		if _, err := db.Exec(ctx, query, ids); err != nil {
			return 0, nil, fmt.Errorf("delete personal data: %w", err)
		}
	}
	left, err := EndAccountMemberships(ctx, db, ids)
	if err != nil {
		return 0, nil, err
	}
	return cmd.RowsAffected(), left, nil
}

// TouchGuestActivity records authenticated use at most once per hour without
// rewriting the guest's profile on every API request. The WHERE clause
// prevents an expired, converted, or locked guest from being revived by a
// stale request.
func (r *UserRepository) TouchGuestActivity(ctx context.Context, id uuid.UUID) error {
	_, err := r.db.Exec(ctx, `
		UPDATE users
		SET guest_last_seen_at = NOW()
		WHERE id = $1 AND is_guest AND is_active AND deleted_at IS NULL
		  AND (guest_last_seen_at IS NULL OR guest_last_seen_at < NOW() - INTERVAL '1 hour')
	`, id)
	return err
}

// HouseholdIDs lists the households the user lives in now.
func (r *UserRepository) HouseholdIDs(ctx context.Context, id uuid.UUID) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `SELECT group_id FROM group_memberships WHERE user_id = $1 AND left_at IS NULL`, id)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

// SetTimeZone stores the IANA zone the user's device reported.
// ProfileEdit is what goes with an edit of a person's profile.
type ProfileEdit struct {
	// Language says that user.Language is a new one, nil included.
	Language bool
	// TimeZone is their device's, nil when it was not said.
	TimeZone *string
}

// UpdateProfile saves how a person is shown and what they chose, all or
// nothing, and nothing else of them.
func (r *UserRepository) UpdateProfile(ctx context.Context, user *models.User, with ProfileEdit) error {
	user.UpdatedAt = time.Now().UTC()
	return trip.Some(notFound("user"), `
		UPDATE users
		SET first_name = $2, last_name = $3, avatar_url = $4, tips_emails_enabled = $5, updated_at = $6,
		    language = CASE WHEN $7 THEN $8 ELSE language END, time_zone = COALESCE($9, time_zone)
		WHERE id = $1 AND deleted_at IS NULL`,
		user.ID, user.FirstName, user.LastName, user.AvatarURL, user.TipsEmailsEnabled, user.UpdatedAt,
		with.Language, user.Language, with.TimeZone).Run(ctx, r.db)
}

func (r *UserRepository) SetTimeZone(ctx context.Context, id uuid.UUID, zone string) error {
	_, err := r.db.Exec(ctx, `UPDATE users SET time_zone = $2 WHERE id = $1 AND deleted_at IS NULL`, id, zone)
	return err
}

// SetLanguage stores the app's UI language for a user; nil clears it. Kept
// out of Update, which rewrites every column from whatever the caller loaded
// and would otherwise erase the language on paths that never read it.
func (r *UserRepository) SetLanguage(ctx context.Context, id uuid.UUID, language *string) error {
	cmd, err := r.db.Exec(ctx, `
		UPDATE users SET language = $2, updated_at = NOW()
		WHERE id = $1 AND deleted_at IS NULL
	`, id, language)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("user")
	}
	return nil
}

// TouchActivity records that a full account used the app, at most once per
// hour, for the re-engagement check-in. Guests keep their own
// guest_last_seen_at and are skipped here.
func (r *UserRepository) TouchActivity(ctx context.Context, id uuid.UUID) error {
	_, err := r.db.Exec(ctx, `
		UPDATE users
		SET last_active_at = NOW()
		WHERE id = $1 AND NOT is_guest AND deleted_at IS NULL
		  AND (last_active_at IS NULL OR last_active_at < NOW() - INTERVAL '1 hour')
	`, id)
	return err
}

// ErrGuestStaysOff means coming back does not wake this guest: they were
// switched off by hand, or are past the grace period.
var ErrGuestStaysOff = errors.New("guest is not eligible for reactivation")

// ReactivateGuest unlocks a guest only during the recovery grace period. The
// caller must already possess a valid refresh session; this method is not
// exposed as a standalone unauthenticated recovery operation.
func (r *UserRepository) ReactivateGuest(ctx context.Context, id uuid.UUID) error {
	cmd, err := r.db.Exec(ctx, `
		UPDATE users
		SET is_active = TRUE, guest_locked_at = NULL,
		    guest_last_seen_at = NOW(), updated_at = NOW()
		WHERE id = $1 AND is_guest AND NOT is_active AND deleted_at IS NULL
		  AND guest_locked_at IS NOT NULL
		  AND guest_locked_at > NOW() - INTERVAL '180 days'
	`, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return ErrGuestStaysOff
	}
	return nil
}

// List returns a paginated list of users, excluding soft-deleted records.
func (r *UserRepository) List(ctx context.Context, limit, offset int) ([]models.User, error) {
	if limit <= 0 {
		limit = 50
	}
	if limit > 500 {
		limit = 500
	}
	if offset < 0 {
		offset = 0
	}

	query := `
		SELECT id, email, password_hash, first_name, last_name, avatar_url, is_active, is_verified, is_guest, tips_emails_enabled, created_at, updated_at
		FROM users
		WHERE deleted_at IS NULL
		ORDER BY created_at DESC, id DESC
		LIMIT $1 OFFSET $2
	`
	rows, err := r.db.Query(ctx, query, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var users []models.User
	for rows.Next() {
		var user models.User
		if err := rows.Scan(
			&user.ID,
			&user.Email,
			&user.PasswordHash,
			&user.FirstName,
			&user.LastName,
			&user.AvatarURL,
			&user.IsActive,
			&user.IsVerified,
			&user.IsGuest,
			&user.TipsEmailsEnabled,
			&user.CreatedAt,
			&user.UpdatedAt,
		); err != nil {
			return nil, err
		}
		users = append(users, user)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return users, nil
}
