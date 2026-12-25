package repositories

import (
	"context"
	"regexp"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

func TestUserRepository_Create(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	user := &models.User{
		Email:        "test@example.com",
		PasswordHash: "hash",
		FirstName:    "Test",
		LastName:     "User",
		IsActive:     true,
		IsVerified:   true,
	}

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "created_at", "updated_at",
	}).AddRow(
		fixedUUID(), user.Email, user.PasswordHash, user.FirstName, user.LastName, nil,
		true, true, false, true, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("INSERT INTO users").
		WithArgs(
			pgxmock.AnyArg(), user.Email, user.PasswordHash, user.FirstName, user.LastName,
			pgxmock.AnyArg(), user.IsActive, user.IsVerified, user.IsGuest, user.TipsEmailsEnabled,
			pgxmock.AnyArg(), pgxmock.AnyArg(),
		).
		WillReturnRows(rows)

	err := repo.Create(context.Background(), user)
	require.NoError(t, err)
	assertUUID(t, user.ID)
	assert.NotZero(t, user.CreatedAt)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_Create_GeneratesUUID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	user := &models.User{
		Email:     "test@example.com",
		FirstName: "Test",
		LastName:  "User",
	}

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "created_at", "updated_at",
	}).AddRow(
		fixedUUID(), user.Email, "", user.FirstName, user.LastName, nil,
		false, false, false, false, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("INSERT INTO users").
		WithArgs(
			pgxmock.AnyArg(), user.Email, "", user.FirstName, user.LastName,
			pgxmock.AnyArg(), false, false, false, false,
			pgxmock.AnyArg(), pgxmock.AnyArg(),
		).
		WillReturnRows(rows)

	err := repo.Create(context.Background(), user)
	require.NoError(t, err)
	assert.NotEqual(t, uuid.Nil, user.ID)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByID(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()
	lang := "de"

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "language", "created_at", "updated_at",
	}).AddRow(
		id, "test@example.com", "hash", "Test", "User", nil,
		true, true, false, true, &lang, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("SELECT .* FROM users WHERE id = .* AND deleted_at IS NULL").
		WithArgs(id).
		WillReturnRows(rows)

	user, err := repo.GetByID(context.Background(), id)
	require.NoError(t, err)
	assert.Equal(t, id, user.ID)
	require.NotNil(t, user.Language)
	assert.Equal(t, "de", *user.Language)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByID_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectQuery("SELECT .* FROM users WHERE id = .* AND deleted_at IS NULL").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)

	user, err := repo.GetByID(context.Background(), id)
	require.Error(t, err)
	assert.Nil(t, user)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByAccessToken(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()
	issuedAt := fixedTime()
	home := uuid.New()

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "language", "created_at", "updated_at",
		"last_active_at", "access_active", "households", "guest_last_seen_at",
	}).AddRow(
		id, "test@example.com", "hash", "Test", "User", nil,
		true, true, false, true, nil, fixedTime(), fixedTime(), nil, true,
		[]uuid.UUID{home}, nil,
	)

	mock.ExpectQuery("SELECT id, email, .* auth_access_revocations.*group_memberships").
		WithArgs(id, "access-jti", issuedAt).
		WillReturnRows(rows)

	user, accessActive, err := repo.GetByAccessToken(context.Background(), id, "access-jti", issuedAt)
	require.NoError(t, err)
	assert.True(t, accessActive)
	assert.Equal(t, id, user.ID)
	assert.Equal(t, []uuid.UUID{home}, user.Households)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_TouchGuestActivity(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectExec(`UPDATE users SET guest_last_seen_at = NOW\(\)`).
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	require.NoError(t, repo.TouchGuestActivity(context.Background(), id))
	require.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_SetLanguage(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()
	lang := "fr"

	mock.ExpectExec(`UPDATE users SET language = \$2`).
		WithArgs(id, &lang).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))
	mock.ExpectExec(`UPDATE users SET language = \$2`).
		WithArgs(id, (*string)(nil)).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))

	require.NoError(t, repo.SetLanguage(context.Background(), id, &lang))
	require.Error(t, repo.SetLanguage(context.Background(), id, nil), "a missing user is reported")
	require.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_TouchActivity(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectExec(`UPDATE users SET last_active_at = NOW\(\) WHERE id = \$1 AND NOT is_guest`).
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	require.NoError(t, repo.TouchActivity(context.Background(), id))
	require.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_ReactivateGuest(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectExec(`UPDATE users SET is_active = TRUE, guest_locked_at = NULL`).
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))

	require.NoError(t, repo.ReactivateGuest(context.Background(), id))
	require.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_ReactivateGuest_OutsideGrace(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectExec(`UPDATE users SET is_active = TRUE, guest_locked_at = NULL`).
		WithArgs(id).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))

	err := repo.ReactivateGuest(context.Background(), id)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not eligible")
	require.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByEmail(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "language", "created_at", "updated_at",
	}).AddRow(
		fixedUUID(), "test@example.com", "hash", "Test", "User", nil,
		true, true, false, true, nil, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("SELECT .* FROM users WHERE email = .* AND deleted_at IS NULL").
		WithArgs("test@example.com").
		WillReturnRows(rows)

	user, err := repo.GetByEmail(context.Background(), "test@example.com")
	require.NoError(t, err)
	assert.Equal(t, "test@example.com", user.Email)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByEmail_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	mock.ExpectQuery("SELECT .* FROM users WHERE email = .* AND deleted_at IS NULL").
		WithArgs("missing@example.com").
		WillReturnError(pgx.ErrNoRows)

	user, err := repo.GetByEmail(context.Background(), "missing@example.com")
	require.Error(t, err)
	assert.Nil(t, user)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByOAuth(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "created_at", "updated_at",
	}).AddRow(
		fixedUUID(), "test@example.com", "hash", "Test", "User", nil,
		true, true, false, true, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("SELECT .* FROM users u JOIN oauth_accounts oa").
		WithArgs("google", "google123").
		WillReturnRows(rows)

	user, err := repo.GetByOAuth(context.Background(), "google", "google123")
	require.NoError(t, err)
	assert.NotNil(t, user)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_GetByOAuth_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	mock.ExpectQuery("SELECT .* FROM users u JOIN oauth_accounts oa").
		WithArgs("google", "missing").
		WillReturnError(pgx.ErrNoRows)

	user, err := repo.GetByOAuth(context.Background(), "google", "missing")
	require.Error(t, err)
	assert.Nil(t, user)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_Update(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectQuery("SELECT id FROM users WHERE id = .* FOR UPDATE").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(id))
	mock.ExpectExec("UPDATE users SET").
		WithArgs(
			"new@example.com", "newhash", "New", "Name", pgxmock.AnyArg(),
			true, true, false, false, pgxmock.AnyArg(), id,
		).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))
	mock.ExpectCommit()

	user := &models.User{
		ID:           id,
		Email:        "new@example.com",
		PasswordHash: "newhash",
		FirstName:    "New",
		LastName:     "Name",
		IsActive:     true,
		IsVerified:   true,
	}

	err := repo.Update(context.Background(), user)
	require.NoError(t, err)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_Update_LockNotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectQuery("SELECT id FROM users WHERE id = .* FOR UPDATE").
		WithArgs(id).
		WillReturnError(pgx.ErrNoRows)
	mock.ExpectRollback()

	user := &models.User{ID: id, Email: "new@example.com"}
	err := repo.Update(context.Background(), user)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_Update_RowsAffectedZero(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectQuery("SELECT id FROM users WHERE id = .* FOR UPDATE").
		WithArgs(id).
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(id))
	mock.ExpectExec("UPDATE users SET").
		WithArgs(
			"new@example.com", "newhash", "New", "Name", pgxmock.AnyArg(),
			true, true, false, false, pgxmock.AnyArg(), id,
		).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	mock.ExpectRollback()

	user := &models.User{
		ID:           id,
		Email:        "new@example.com",
		PasswordHash: "newhash",
		FirstName:    "New",
		LastName:     "Name",
		IsActive:     true,
		IsVerified:   true,
	}

	err := repo.Update(context.Background(), user)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_SoftDelete(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectExec("SELECT 1 FROM groups").WithArgs([]uuid.UUID{id}).WillReturnResult(pgxmock.NewResult("SELECT", 0))
	mock.ExpectExec("UPDATE users SET email = .* WHERE id = .* AND deleted_at IS NULL").
		WithArgs(pgxmock.AnyArg(), []uuid.UUID{id}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))
	for _, query := range personalDataQueries {
		mock.ExpectExec(regexp.QuoteMeta(query)).WithArgs([]uuid.UUID{id}).WillReturnResult(pgxmock.NewResult("DELETE", 0))
	}
	// The account leaves its households (none here).
	mock.ExpectExec("SELECT 1 FROM groups").WithArgs([]uuid.UUID{id}).WillReturnResult(pgxmock.NewResult("SELECT", 0))
	mock.ExpectQuery("UPDATE group_memberships SET left_at = now\\(\\) WHERE left_at IS NULL AND user_id = ANY").
		WithArgs([]uuid.UUID{id}).
		WillReturnRows(pgxmock.NewRows([]string{"group_id", "user_id"}))
	mock.ExpectCommit()

	left, err := repo.SoftDelete(context.Background(), id)
	require.NoError(t, err)
	assert.Empty(t, left)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_SoftDelete_NotFound(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectExec("SELECT 1 FROM groups").WithArgs([]uuid.UUID{id}).WillReturnResult(pgxmock.NewResult("SELECT", 0))
	mock.ExpectExec("UPDATE users SET email = .* WHERE id = .* AND deleted_at IS NULL").
		WithArgs(pgxmock.AnyArg(), []uuid.UUID{id}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	mock.ExpectRollback()

	_, err := repo.SoftDelete(context.Background(), id)
	require.Error(t, err)
	assert.Contains(t, err.Error(), "not found")
	assert.NoError(t, mock.ExpectationsWereMet())
}

// A housemate saving something at the same moment: the database ends one of
// the two, and "Delete account" answered that the server was busy.
func TestUserRepository_SoftDelete_StandsInSomeonesWay(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)
	id := fixedUUID()

	mock.ExpectBegin()
	mock.ExpectExec("SELECT 1 FROM groups").WithArgs([]uuid.UUID{id}).
		WillReturnError(&pgconn.PgError{Code: pgerrcode.DeadlockDetected})
	mock.ExpectRollback()
	mock.ExpectBegin()
	mock.ExpectExec("SELECT 1 FROM groups").WithArgs([]uuid.UUID{id}).WillReturnResult(pgxmock.NewResult("SELECT", 0))
	mock.ExpectExec("UPDATE users SET email = .*").WithArgs(pgxmock.AnyArg(), []uuid.UUID{id}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	mock.ExpectRollback()

	_, err := repo.SoftDelete(context.Background(), id)
	assert.ErrorContains(t, err, "not found", "tried again")
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_List(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "created_at", "updated_at",
	}).AddRow(
		fixedUUID(), "a@example.com", "hash", "A", "B", nil,
		true, true, false, true, fixedTime(), fixedTime(),
	).AddRow(
		fixedUUID(), "b@example.com", "hash", "C", "D", nil,
		true, true, false, true, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("SELECT .* FROM users WHERE deleted_at IS NULL").
		WithArgs(50, 0).
		WillReturnRows(rows)

	users, err := repo.List(context.Background(), 0, 0)
	require.NoError(t, err)
	assert.Len(t, users, 2)
	assert.NoError(t, mock.ExpectationsWereMet())
}

func TestUserRepository_List_MaxLimit(t *testing.T) {
	mock := newMockDB(t)
	repo := NewUserRepository(mock)

	rows := pgxmock.NewRows([]string{
		"id", "email", "password_hash", "first_name", "last_name", "avatar_url",
		"is_active", "is_verified", "is_guest", "tips_emails_enabled", "created_at", "updated_at",
	}).AddRow(
		fixedUUID(), "a@example.com", "hash", "A", "B", nil,
		true, true, false, true, fixedTime(), fixedTime(),
	)

	mock.ExpectQuery("SELECT .* FROM users WHERE deleted_at IS NULL").
		WithArgs(500, 0).
		WillReturnRows(rows)

	users, err := repo.List(context.Background(), 1000, 0)
	require.NoError(t, err)
	assert.Len(t, users, 1)
	assert.NoError(t, mock.ExpectationsWereMet())
}
