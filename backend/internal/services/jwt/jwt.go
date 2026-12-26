package jwt

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sync"
	"time"

	golangjwt "github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/trip"
)

const (
	TokenTypeAccess  = "access"
	TokenTypeRefresh = "refresh"

	// A session lasts a year from its last use. An account's used to end after
	// a week away, so a household that skipped a week had to sign in again,
	// and a guest who saved their account stayed signed in for less long than
	// before. A browser that was not asked to remember keeps the week
	// (handlers.AuthHandler.Refresh).
	refreshTokenLifetime = 365 * 24 * time.Hour
	guestRefreshLifetime = 365 * 24 * time.Hour
	sessionTimeout       = 5 * time.Second

	// refreshRetryGrace is how long the token a rotation just consumed still
	// counts as racing its successor: two browser tabs sharing one cookie, or
	// the app's own retry once its 30 s receive timeout fires. See
	// rotationUnanswered for reuse after it.
	refreshRetryGrace = 60 * time.Second

	// clockLeeway is how far the nodes' clocks may differ: without any, a
	// token one node has just issued is "not valid yet" on another whose
	// clock is a moment behind, and its phone is told to sign in again.
	clockLeeway = time.Minute
)

var (
	ErrInvalidToken = errors.New("invalid token")
	ErrRevokedToken = errors.New("revoked token")
)

type Claims struct {
	Roles     []string `json:"roles,omitempty"`
	TokenType string   `json:"typ"`
	// IssuedAtMicros is when the session store recorded the session behind an
	// access token, in Unix microseconds on the database clock. Revocation
	// cutoffs (users.auth_valid_after) are written on that clock to the
	// microsecond, while iat holds whole seconds, so only this can tell a
	// token issued just after a sign-out from one issued just before it.
	IssuedAtMicros int64 `json:"iat_us,omitempty"`
	// Remember marks a refresh token whose web cookie outlives the browser
	// (Remember me at sign-in). Rotation carries it to the successor.
	Remember bool `json:"rem,omitempty"`
	golangjwt.RegisteredClaims
}

// RevocationTime is the issue time to compare with a revocation cutoff.
// Tokens minted before IssuedAtMicros existed fall back to iat.
func (c *Claims) RevocationTime() (time.Time, error) {
	if c.IssuedAtMicros != 0 {
		return time.UnixMicro(c.IssuedAtMicros), nil
	}
	issuedAt, err := c.GetIssuedAt()
	if err != nil || issuedAt == nil {
		return time.Time{}, ErrInvalidToken
	}
	return issuedAt.Time, nil
}

type RefreshSession struct {
	JTI       string
	FamilyID  uuid.UUID
	UserID    uuid.UUID
	Roles     []string
	ExpiresAt time.Time
}

// RefreshSessionStore persists refresh sessions. Store and Rotate return when
// the store recorded the new session, on the clock revocation cutoffs use.
type RefreshSessionStore interface {
	Store(ctx context.Context, session RefreshSession) (time.Time, error)
	IsActive(ctx context.Context, jti string) (bool, error)
	Revoke(ctx context.Context, jti string) error
	Rotate(ctx context.Context, oldJTI string, replacement RefreshSession) (time.Time, error)
	RevokeUser(ctx context.Context, userID uuid.UUID) error
	RevokeAccess(ctx context.Context, jti string, expiresAt time.Time) error
	// End is Revoke and RevokeAccess together; an empty jti names nothing. The
	// codes the person asked for to sign in elsewhere end with it.
	End(ctx context.Context, refreshJTI, accessJTI string, accessExpiresAt time.Time) error
	IsAccessActive(ctx context.Context, jti string, userID uuid.UUID, issuedAt time.Time) (bool, error)
}

type postgresSessionStore struct{ db *trip.DB }

func (s *postgresSessionStore) Store(ctx context.Context, session RefreshSession) (time.Time, error) {
	var recordedAt time.Time
	store, err := s.storing(session, &recordedAt)
	if err == nil {
		err = store.Run(ctx, s.db)
	}
	if err != nil {
		return time.Time{}, fmt.Errorf("store refresh session: %w", err)
	}
	return recordedAt, nil
}

func (s *postgresSessionStore) storing(session RefreshSession, recordedAt *time.Time) (trip.Statement, error) {
	roles, err := json.Marshal(session.Roles)
	return trip.Statement{SQL: `
		INSERT INTO auth_sessions (jti, family_id, user_id, roles, expires_at)
		VALUES ($1, $2, $3, $4, $5)
		RETURNING clock_timestamp()`,
		Args: []any{session.JTI, session.FamilyID, session.UserID, roles, session.ExpiresAt},
		Scan: func(row pgx.Row) error { return row.Scan(recordedAt) }}, err
}

func (s *postgresSessionStore) IsActive(ctx context.Context, jti string) (bool, error) {
	var active bool
	err := s.db.QueryRow(ctx, `
		SELECT revoked_at IS NULL AND expires_at > NOW()
		FROM auth_sessions WHERE jti = $1
	`, jti).Scan(&active)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, fmt.Errorf("check refresh session: %w", err)
	}
	return active, nil
}

func (s *postgresSessionStore) Revoke(ctx context.Context, jti string) error {
	if err := revoking(jti).Run(ctx, s.db); err != nil {
		return fmt.Errorf("revoke refresh session: %w", err)
	}
	return nil
}

func revoking(jti string) trip.Statement {
	return trip.Statement{SQL: `UPDATE auth_sessions SET revoked_at = NOW() WHERE jti = $1 AND revoked_at IS NULL`, Args: []any{jti}}
}

func revokingAccess(jti string, expiresAt time.Time) trip.Statement {
	return trip.Statement{SQL: `
		INSERT INTO auth_access_revocations (jti, expires_at) VALUES ($1,$2)
		ON CONFLICT (jti) DO UPDATE SET expires_at = GREATEST(auth_access_revocations.expires_at, EXCLUDED.expires_at)`,
		Args: []any{jti, expiresAt}}
}

func (s *postgresSessionStore) End(ctx context.Context, refreshJTI, accessJTI string, accessExpiresAt time.Time) error {
	var end []trip.Statement
	if refreshJTI != "" {
		end = append(end, revoking(refreshJTI), trip.Statement{SQL: `
			DELETE FROM oauth_handoffs WHERE used_at IS NULL AND user_id = (SELECT user_id FROM auth_sessions WHERE jti = $1)`,
			Args: []any{refreshJTI}})
	}
	if accessJTI != "" {
		end = append(end, revokingAccess(accessJTI, accessExpiresAt))
	}
	return trip.Save(ctx, s.db, end...)
}

// errNotFresh sends a rotation the careful way.
var errNotFresh = errors.New("the refresh session was used before")

// Rotate consumes a session nobody has used in one round trip. Any other is
// looked at with its row locked (rotateUsed).
func (s *postgresSessionStore) Rotate(ctx context.Context, oldJTI string, replacement RefreshSession) (recordedAt time.Time, err error) {
	roles, err := json.Marshal(replacement.Roles)
	if err != nil {
		return time.Time{}, fmt.Errorf("marshal replacement roles: %w", err)
	}
	err = trip.Save(ctx, s.db,
		trip.Some(errNotFresh, `UPDATE auth_sessions SET revoked_at = NOW(), replaced_by = $2
			WHERE jti = $1 AND user_id = $3 AND revoked_at IS NULL AND expires_at > NOW()`, oldJTI, replacement.JTI, replacement.UserID),
		trip.Statement{SQL: `
			INSERT INTO auth_sessions (jti, family_id, user_id, roles, expires_at)
			SELECT $2, family_id, user_id, $3, $4 FROM auth_sessions WHERE jti = $1
			RETURNING clock_timestamp()`,
			Args: []any{oldJTI, replacement.JTI, roles, replacement.ExpiresAt},
			Scan: func(row pgx.Row) error { return row.Scan(&recordedAt) }})
	if errors.Is(err, errNotFresh) {
		return s.rotateUsed(ctx, oldJTI, replacement)
	}
	if err != nil {
		return time.Time{}, fmt.Errorf("rotate refresh session: %w", err)
	}
	return recordedAt, nil
}

func (s *postgresSessionStore) rotateUsed(ctx context.Context, oldJTI string, replacement RefreshSession) (time.Time, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return time.Time{}, fmt.Errorf("begin refresh rotation: %w", err)
	}
	defer tx.Rollback(ctx)
	var userID uuid.UUID
	var familyID uuid.UUID
	var active bool
	var successor *string
	err = tx.QueryRow(ctx, `
		SELECT user_id, family_id, revoked_at IS NULL AND expires_at > NOW(), replaced_by
		FROM auth_sessions WHERE jti = $1 FOR UPDATE
	`, oldJTI).Scan(&userID, &familyID, &active, &successor)
	if errors.Is(err, pgx.ErrNoRows) {
		return time.Time{}, ErrRevokedToken
	}
	if err != nil {
		return time.Time{}, fmt.Errorf("lock refresh session: %w", err)
	}
	retry, late := false, false
	if !active {
		if retry, late, err = rotationUnanswered(ctx, tx, successor); err != nil {
			return time.Time{}, err
		}
	}
	if !active && !retry {
		_, _ = tx.Exec(ctx, `UPDATE auth_sessions SET revoked_at = COALESCE(revoked_at, NOW()) WHERE family_id = $1`, familyID)
		if err := tx.Commit(ctx); err != nil {
			return time.Time{}, fmt.Errorf("commit replay revocation: %w", err)
		}
		return time.Time{}, ErrRevokedToken
	}
	if replacement.UserID != userID {
		return time.Time{}, ErrInvalidToken
	}
	replacement.FamilyID = familyID
	roles, err := json.Marshal(replacement.Roles)
	if err != nil {
		return time.Time{}, fmt.Errorf("marshal replacement roles: %w", err)
	}
	// A retry leaves the consumed session pointing at its first successor and
	// gets a sibling: the server keeps no token strings to hand the successor
	// out again, and a sibling leaves each racer holding a token of its own.
	if active || late {
		if err = trip.Later(ctx, tx, `UPDATE auth_sessions SET revoked_at = NOW(), replaced_by = $2 WHERE jti = $1`, oldJTI, replacement.JTI); err != nil {
			return time.Time{}, fmt.Errorf("consume refresh session: %w", err)
		}
	}
	// Late, the successor nobody has used is dropped with it. If someone does
	// hold it after all, two people had this token: presenting it then ends
	// the family, as any other replay does.
	if late {
		if _, err = tx.Exec(ctx, `UPDATE auth_sessions SET revoked_at = NOW() WHERE jti = $1`, *successor); err != nil {
			return time.Time{}, fmt.Errorf("drop unused refresh session: %w", err)
		}
	}
	var recordedAt time.Time
	if err = tx.QueryRow(ctx, `
		INSERT INTO auth_sessions (jti, family_id, user_id, roles, expires_at)
		VALUES ($1, $2, $3, $4, $5)
		RETURNING clock_timestamp()
	`, replacement.JTI, familyID, replacement.UserID, roles, replacement.ExpiresAt).Scan(&recordedAt); err != nil {
		return time.Time{}, fmt.Errorf("store rotated refresh session: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return time.Time{}, fmt.Errorf("commit refresh rotation: %w", err)
	}
	return recordedAt, nil
}

// rotationUnanswered reports whether presenting a consumed token is a retry
// rather than a replay: its successor is live and was never used, so the
// answer that carried it was most likely lost (a tunnel, the app killed, a
// node restarted) and the phone holds only the old token. Signing it out
// would cost a guest the household for good. Within refreshRetryGrace two of
// the person's own tabs may be racing, so both keep what they get; past it
// the retry is late and takes the successor's place.
//
// It runs as its own statement after the row lock: a concurrent rotation the
// lock waited on committed the successor after the locking statement took its
// snapshot.
func rotationUnanswered(ctx context.Context, tx pgx.Tx, successor *string) (retry, late bool, err error) {
	if successor == nil {
		return false, false, nil
	}
	var fresh bool
	err = tx.QueryRow(ctx, `
		SELECT revoked_at IS NULL AND expires_at > NOW(), created_at > NOW() - make_interval(secs => $2)
		FROM auth_sessions WHERE jti = $1 FOR UPDATE
	`, *successor, refreshRetryGrace.Seconds()).Scan(&retry, &fresh)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, false, nil
	}
	if err != nil {
		return false, false, fmt.Errorf("check refresh successor: %w", err)
	}
	return retry, retry && !fresh, nil
}

func (s *postgresSessionStore) RevokeUser(ctx context.Context, userID uuid.UUID) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, `UPDATE users SET auth_valid_after = NOW() WHERE id = $1`, userID); err != nil {
		return fmt.Errorf("advance user auth cutoff: %w", err)
	}
	if _, err = tx.Exec(ctx, `UPDATE auth_sessions SET revoked_at = NOW() WHERE user_id = $1 AND revoked_at IS NULL`, userID); err != nil {
		return fmt.Errorf("revoke user sessions: %w", err)
	}
	if _, err = tx.Exec(ctx, `DELETE FROM oauth_handoffs WHERE user_id = $1 AND used_at IS NULL`, userID); err != nil {
		return fmt.Errorf("drop sign-in codes: %w", err)
	}
	return tx.Commit(ctx)
}

// keepOnly ends every session of the person but the one jti belongs to, and
// what was opened from it by refreshing. Access tokens issued so far count no
// more; the session that stays gets its next with its refresh token.
func (s *postgresSessionStore) keepOnly(ctx context.Context, userID uuid.UUID, jti string) error {
	return trip.Save(ctx, s.db,
		trip.Some(ErrInvalidToken, `UPDATE users SET auth_valid_after = NOW()
			WHERE id = $1 AND EXISTS (SELECT 1 FROM auth_sessions WHERE jti = $2 AND user_id = $1 AND revoked_at IS NULL AND expires_at > NOW())`, userID, jti),
		trip.Statement{SQL: `UPDATE auth_sessions SET revoked_at = NOW()
			WHERE user_id = $1 AND revoked_at IS NULL AND family_id <> (SELECT family_id FROM auth_sessions WHERE jti = $2)`, Args: []any{userID, jti}},
		trip.Statement{SQL: `DELETE FROM oauth_handoffs WHERE user_id = $1 AND used_at IS NULL`, Args: []any{userID}})
}

func (s *postgresSessionStore) RevokeAccess(ctx context.Context, jti string, expiresAt time.Time) error {
	return revokingAccess(jti, expiresAt).Run(ctx, s.db)
}

func (s *postgresSessionStore) IsAccessActive(ctx context.Context, jti string, userID uuid.UUID, issuedAt time.Time) (bool, error) {
	var active bool
	err := s.db.QueryRow(ctx, `
		SELECT u.auth_valid_after <= $3
		AND NOT EXISTS (SELECT 1 FROM auth_access_revocations r WHERE r.jti = $1 AND r.expires_at > NOW())
		FROM users u WHERE u.id = $2 AND u.deleted_at IS NULL AND u.is_active
	`, jti, userID, issuedAt).Scan(&active)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return active, err
}

type Service struct {
	cfg      *config.Config
	sessions RefreshSessionStore

	revokedMu     sync.RWMutex
	revokedAccess map[string]time.Time
}

func New(cfg *config.Config, db *pgxpool.Pool) *Service {
	var store RefreshSessionStore
	if db != nil {
		store = &postgresSessionStore{db: trip.New(db)}
	}
	return NewWithStore(cfg, store)
}

func NewWithStore(cfg *config.Config, store RefreshSessionStore) *Service {
	return &Service{cfg: cfg, sessions: store, revokedAccess: make(map[string]time.Time)}
}

func (s *Service) GenerateTokenPair(userID string, roles []string) (access, refresh string, err error) {
	now := time.Now().UTC()
	refreshClaims := s.newClaims(userID, roles, TokenTypeRefresh, now, now.Add(refreshLifetime(roles)))
	refresh, err = s.sign(refreshClaims)
	if err != nil {
		return "", "", err
	}
	recordedAt, err := s.storeRefreshSession(refreshClaims)
	if err != nil {
		return "", "", err
	}
	if access, err = s.accessToken(userID, roles, now, recordedAt); err != nil {
		return "", "", err
	}
	return access, refresh, nil
}

func (s *Service) accessToken(userID string, roles []string, now, recordedAt time.Time) (string, error) {
	claims := s.newClaims(userID, roles, TokenTypeAccess, now, now.Add(s.accessTokenLifetime()))
	claims.IssuedAtMicros = recordedAt.UnixMicro()
	return s.sign(claims)
}

// OpenSession is GenerateTokenPair for a session that is saved with other
// things, by opening; tokens answers once it is.
func (s *Service) OpenSession(userID string, roles []string) (opening trip.Statement, tokens func() (access, refresh string, err error), err error) {
	store, ok := s.sessions.(*postgresSessionStore)
	if !ok {
		return opening, nil, errors.New("refresh session store is not a database")
	}
	now := time.Now().UTC()
	refreshClaims := s.newClaims(userID, roles, TokenTypeRefresh, now, now.Add(refreshLifetime(roles)))
	refresh, err := s.sign(refreshClaims)
	if err != nil {
		return opening, nil, err
	}
	session, err := newSession(refreshClaims)
	if err != nil {
		return opening, nil, err
	}
	var recordedAt time.Time
	opening, err = store.storing(session, &recordedAt)
	return opening, func() (string, string, error) {
		access, err := s.accessToken(userID, roles, now, recordedAt)
		return access, refresh, err
	}, err
}

// RotateRefreshToken atomically consumes a refresh session and creates its
// replacement. Presenting a consumed token again yields a session while the
// one that replaced it is unused (rotationUnanswered); any other reuse
// revokes the whole family.
func (s *Service) RotateRefreshToken(token string) (access, refresh string, err error) {
	claims, err := s.parse(token, TokenTypeRefresh)
	if err != nil || s.sessions == nil {
		return "", "", ErrInvalidToken
	}
	now := time.Now().UTC()
	refreshClaims := s.newClaims(claims.Subject, claims.Roles, TokenTypeRefresh, now, now.Add(refreshLifetime(claims.Roles)))
	refreshClaims.Remember = claims.Remember
	refresh, err = s.sign(refreshClaims)
	if err != nil {
		return "", "", err
	}
	userID, err := uuid.Parse(claims.Subject)
	if err != nil {
		return "", "", ErrInvalidToken
	}
	expiresAt, err := refreshClaims.GetExpirationTime()
	if err != nil || expiresAt == nil {
		return "", "", ErrInvalidToken
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	recordedAt, err := s.sessions.Rotate(ctx, claims.ID, RefreshSession{
		JTI: refreshClaims.ID, UserID: userID, Roles: claims.Roles, ExpiresAt: expiresAt.Time,
	})
	if err != nil {
		return "", "", err
	}
	if access, err = s.accessToken(claims.Subject, claims.Roles, now, recordedAt); err != nil {
		return "", "", err
	}
	return access, refresh, nil
}

func refreshLifetime(roles []string) time.Duration {
	for _, role := range roles {
		if role == "guest" {
			return guestRefreshLifetime
		}
	}
	return refreshTokenLifetime
}

func (s *Service) ValidateAccessToken(token string) (*Claims, error) {
	claims, err := s.ValidateAccessTokenClaims(token)
	if err != nil {
		return nil, err
	}
	if s.sessions != nil {
		userID, parseErr := uuid.Parse(claims.Subject)
		issuedAt, issuedErr := claims.RevocationTime()
		if parseErr != nil || issuedErr != nil {
			return nil, ErrInvalidToken
		}
		ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
		defer cancel()
		active, checkErr := s.sessions.IsAccessActive(ctx, claims.ID, userID, issuedAt)
		if checkErr != nil {
			return nil, fmt.Errorf("check access session: %w", checkErr)
		}
		if !active {
			return nil, ErrRevokedToken
		}
	}
	return claims, nil
}

// ValidateAccessTokenClaims validates the signed access token and the local
// revocation set without querying the persistent session store. Callers must
// apply the persistent auth_valid_after and access-revocation predicates.
func (s *Service) ValidateAccessTokenClaims(token string) (*Claims, error) {
	claims, err := s.parse(token, TokenTypeAccess)
	if err != nil {
		return nil, err
	}
	if s.isAccessRevoked(claims.ID) {
		return nil, ErrRevokedToken
	}
	return claims, nil
}

func (s *Service) ValidateRefreshToken(token string) (*Claims, error) {
	claims, err := s.parse(token, TokenTypeRefresh)
	if err != nil {
		return nil, err
	}
	if s.sessions == nil {
		return nil, ErrInvalidToken
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	active, err := s.sessions.IsActive(ctx, claims.ID)
	if err != nil {
		return nil, fmt.Errorf("check refresh session: %w", err)
	}
	if !active {
		return nil, ErrRevokedToken
	}
	return claims, nil
}

func (s *Service) RevokeRefreshToken(jti string) error {
	if s.sessions == nil {
		return ErrInvalidToken
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	return s.sessions.Revoke(ctx, jti)
}

func (s *Service) RevokeAccessToken(jti string) error {
	until := time.Now().Add(s.accessTokenLifetime())
	s.noteRevoked(jti, until)
	if s.sessions == nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	return s.sessions.RevokeAccess(ctx, jti, until)
}

// noteRevoked remembers that an access token no longer counts. Every request
// looks here, so the lock is not held while the database is told, and what has
// expired is dropped now and not by each of them.
func (s *Service) noteRevoked(jti string, until time.Time) {
	now := time.Now()
	s.revokedMu.Lock()
	defer s.revokedMu.Unlock()
	for id, expiresAt := range s.revokedAccess {
		if !expiresAt.After(now) {
			delete(s.revokedAccess, id)
		}
	}
	s.revokedAccess[jti] = until
}

// EndSession is what signing out does: neither the refresh token nor the access
// token counts from here on, whichever of them is given and ours.
func (s *Service) EndSession(refreshToken, accessToken string) error {
	var refreshJTI, accessJTI string
	if claims, err := s.parse(refreshToken, TokenTypeRefresh); err == nil {
		refreshJTI = claims.ID
	}
	until := time.Now().Add(s.accessTokenLifetime())
	if claims, err := s.parse(accessToken, TokenTypeAccess); err == nil {
		accessJTI = claims.ID
		s.noteRevoked(accessJTI, until)
	}
	if s.sessions == nil || refreshJTI == "" && accessJTI == "" {
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	return s.sessions.End(ctx, refreshJTI, accessJTI, until)
}

// KeepOnly ends every session of the person but the one refreshToken is of.
// ErrInvalidToken, with nothing ended, when it is not a live one of theirs.
func (s *Service) KeepOnly(ctx context.Context, userID uuid.UUID, refreshToken string) error {
	claims, err := s.parse(refreshToken, TokenTypeRefresh)
	if err != nil || claims.Subject != userID.String() {
		return ErrInvalidToken
	}
	store, ok := s.sessions.(*postgresSessionStore)
	if !ok {
		return errors.New("refresh session store is not a database")
	}
	return store.keepOnly(ctx, userID, claims.ID)
}

func (s *Service) RevokeUserSessions(userID uuid.UUID) error {
	if s.sessions == nil {
		return ErrInvalidToken
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	return s.sessions.RevokeUser(ctx, userID)
}

func (s *Service) ParseAccessToken(token string) (*Claims, error) {
	return s.parse(token, TokenTypeAccess)
}

// ParseRefreshToken checks a refresh token's signature and lifetime without
// consulting the session store.
func (s *Service) ParseRefreshToken(token string) (*Claims, error) {
	return s.parse(token, TokenTypeRefresh)
}

// RememberRefreshToken re-signs a refresh token with Remember set. The jti is
// unchanged, so the token still names the same session.
func (s *Service) RememberRefreshToken(token string) (string, error) {
	claims, err := s.parse(token, TokenTypeRefresh)
	if err != nil {
		return "", err
	}
	claims.Remember = true
	return s.sign(claims)
}

func (s *Service) accessTokenLifetime() time.Duration {
	ttl := time.Duration(s.cfg.AccessTokenExpireMinutes) * time.Minute
	if ttl <= 0 {
		return 15 * time.Minute
	}
	return ttl
}

func (s *Service) isAccessRevoked(jti string) bool {
	s.revokedMu.RLock()
	defer s.revokedMu.RUnlock()
	expiresAt, revoked := s.revokedAccess[jti]
	return revoked && expiresAt.After(time.Now())
}

func (s *Service) newClaims(userID string, roles []string, tokenType string, issuedAt, expiresAt time.Time) *Claims {
	return &Claims{
		Roles: roles, TokenType: tokenType,
		RegisteredClaims: golangjwt.RegisteredClaims{
			ID: uuid.NewString(), Subject: userID,
			Issuer: s.tokenIssuer(), Audience: golangjwt.ClaimStrings{s.tokenAudience()},
			IssuedAt: golangjwt.NewNumericDate(issuedAt), NotBefore: golangjwt.NewNumericDate(issuedAt),
			ExpiresAt: golangjwt.NewNumericDate(expiresAt),
		},
	}
}

func (s *Service) sign(claims *Claims) (string, error) {
	token := golangjwt.NewWithClaims(golangjwt.SigningMethodHS256, claims)
	signed, err := token.SignedString(s.signingKey(claims.TokenType))
	if err != nil {
		return "", fmt.Errorf("sign token: %w", err)
	}
	return signed, nil
}

func (s *Service) parse(token, expectedType string) (*Claims, error) {
	claims := &Claims{}
	parsed, err := golangjwt.ParseWithClaims(token, claims, func(token *golangjwt.Token) (interface{}, error) {
		if token.Method != golangjwt.SigningMethodHS256 {
			return nil, ErrInvalidToken
		}
		return s.signingKey(expectedType), nil
	}, golangjwt.WithIssuer(s.tokenIssuer()), golangjwt.WithAudience(s.tokenAudience()), golangjwt.WithLeeway(clockLeeway))
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrInvalidToken, err)
	}
	if !parsed.Valid {
		return nil, ErrInvalidToken
	}
	if claims.TokenType != expectedType {
		return nil, ErrInvalidToken
	}
	return claims, nil
}

func (s *Service) signingKey(tokenType string) []byte {
	if tokenType == TokenTypeRefresh && s.cfg.SessionSecretKey != "" {
		return []byte(s.cfg.SessionSecretKey)
	}
	return []byte(s.cfg.SecretKey)
}

func (s *Service) tokenIssuer() string {
	if s.cfg.TokenIssuer == "" {
		return "mitlist"
	}
	return s.cfg.TokenIssuer
}

func (s *Service) tokenAudience() string {
	if s.cfg.TokenAudience == "" {
		return "mitlist-api"
	}
	return s.cfg.TokenAudience
}

func (s *Service) storeRefreshSession(claims *Claims) (time.Time, error) {
	if s.sessions == nil {
		return time.Time{}, errors.New("refresh session store is not configured")
	}
	session, err := newSession(claims)
	if err != nil {
		return time.Time{}, err
	}
	ctx, cancel := context.WithTimeout(context.Background(), sessionTimeout)
	defer cancel()
	return s.sessions.Store(ctx, session)
}

// newSession is the session a sign-in's refresh token names.
func newSession(claims *Claims) (RefreshSession, error) {
	userID, err := uuid.Parse(claims.Subject)
	if err != nil {
		return RefreshSession{}, ErrInvalidToken
	}
	expiresAt, err := claims.GetExpirationTime()
	if err != nil || expiresAt == nil {
		return RefreshSession{}, ErrInvalidToken
	}
	return RefreshSession{JTI: claims.ID, FamilyID: uuid.New(), UserID: userID, Roles: claims.Roles, ExpiresAt: expiresAt.Time}, nil
}
