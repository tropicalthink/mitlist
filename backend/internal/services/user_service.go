package services

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/rs/zerolog/log"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
	pushvalidate "github.com/mitlist-app/mitlist/internal/services/push"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

// UserService provides business logic for user authentication and management.
type UserService struct {
	userRepo    repositories.UserRepo
	authRepo    repositories.AuthRepo
	jwt         JWTService
	password    PasswordService
	mail        MailService
	frontendURL string
	// background tracks work started after a response (afterResponse).
	background sync.WaitGroup
	// emailDisabled is set on a server with no email provider: sign-up then
	// cannot deliver a verification code, so it skips verification, and
	// password reset is refused instead of pretending a code was sent.
	emailDisabled bool
	// signup decides whether a new account may be made (SIGNUP_MODE); nil
	// is open.
	signup *SignupPolicy
	// billing stops a deleted account's web subscription; nil on a server
	// without billing.
	billing billingStopper
	// hub tells households an account left them.
	hub *sse.Hub
}

type billingStopper interface {
	StopBillingOfDeletedAccounts(ctx context.Context) error
}

// SetBillingStopper lets DeleteMe stop the deleted account's subscription.
func (s *UserService) SetBillingStopper(b billingStopper) {
	s.billing = b
}

// SetEmailConfigured tells the service whether an email provider exists
// (config.EmailConfigured). Unset, the service assumes it does.
func (s *UserService) SetEmailConfigured(configured bool) {
	s.emailDisabled = !configured
}

// EmailConfigured reports whether this server can deliver email codes.
func (s *UserService) EmailConfigured() bool {
	return !s.emailDisabled
}

// errPasswordResetUnavailable is the answer to a reset request on a server
// with no email provider: there is no way to deliver the code.
var errPasswordResetUnavailable = &api.EmailUnavailableError{
	Message: "password reset is unavailable because this server has no email provider configured",
}

// SetHub lets account deletion tell the households the account leaves, and a
// new name reach the people who see it.
func (s *UserService) SetHub(h *sse.Hub) { s.hub = h }

// SetSignupPolicy sets who may register a new account.
func (s *UserService) SetSignupPolicy(p *SignupPolicy) { s.signup = p }

// SetFrontendURL adds a clickable signup/recovery link to email messages while
// retaining the short code for clients that cannot open app links.
func (s *UserService) SetFrontendURL(frontendURL string) {
	s.frontendURL = strings.TrimRight(frontendURL, "/")
}

// A fixed bcrypt hash ensures unknown-email logins perform the same expensive
// password comparison as known accounts, reducing account-enumeration timing.
const dummyPasswordHash = "$2b$12$gJZj6I3Qm7va1CXdAY2VHe5QWxOlueQEP0li/hhhjIy.HF9LJhLF."

// ErrAccessRevoked means the persistent session predicates rejected an access
// token even though its signature and registered claims were valid.
var ErrAccessRevoked = errors.New("access token revoked")

// NewUserService creates a new UserService.
func NewUserService(
	userRepo repositories.UserRepo,
	authRepo repositories.AuthRepo,
	jwt JWTService,
	password PasswordService,
	mail MailService,
) *UserService {
	return &UserService{
		userRepo: userRepo,
		authRepo: authRepo,
		jwt:      jwt,
		password: password,
		mail:     mail,
	}
}

// RegisterInput holds fields required to create a new user account.
type RegisterInput struct {
	Email     string
	Password  string
	FirstName string
	LastName  string
	// ClientIP is the caller's address, which scopes the code-send budget
	// the sign-up spends.
	ClientIP string
	// InviteCode is the household invite the person came with, if any; an
	// invite-only server (SIGNUP_MODE=invite) needs one that still works.
	InviteCode string
	// Language is the app language the request asked for (Accept-Language);
	// the verification email is written in it.
	Language string
}

// Register mails a one-time code to the address and returns no account: the
// account exists only once the code comes back (VerifyEmail), so an address
// belongs to whoever proves it. Until then the claim holds the password this
// person chose; another sign-up on the same address is a separate claim with
// its own code and cannot change this one. Register returns the claim's
// reference, which the app sends back with a resend or the code so neither
// reaches another person's claim on the address. An address an account
// already owns gets no code and a reference to no claim, and the caller
// answers exactly as it does for a fresh address, so sign-up never says
// whether an address is registered.
//
// On a server with no email provider the code could never arrive, so the
// account is created verified instead and returned for the caller to sign in
// at once; a taken address is a conflict. Such an account is marked
// email_unproven: the address was claimed, not shown to belong to the
// person, and OAuth sign-in will not link to it by matching email (see
// OAuthService.processOAuthUser).
func (s *UserService) Register(ctx context.Context, input RegisterInput) (*models.User, uuid.UUID, error) {
	input.Email = validation.NormalizeEmail(input.Email)
	if err := validation.Email(input.Email); err != nil {
		return nil, uuid.Nil, &api.ValidationError{Field: "email", Message: err.Error()}
	}
	if err := validation.Password(input.Password); err != nil {
		return nil, uuid.Nil, &api.ValidationError{Field: "password", Message: err.Error()}
	}
	if input.FirstName != "" {
		if err := validation.Name(input.FirstName, "first_name"); err != nil {
			return nil, uuid.Nil, &api.ValidationError{Field: "first_name", Message: err.Error()}
		}
	}
	if input.LastName != "" {
		if err := validation.Name(input.LastName, "last_name"); err != nil {
			return nil, uuid.Nil, &api.ValidationError{Field: "last_name", Message: err.Error()}
		}
	}
	if err := s.signup.Allow(ctx, input.InviteCode); err != nil {
		return nil, uuid.Nil, err
	}

	existing, err := s.userRepo.GetByEmail(ctx, input.Email)
	if err != nil && !isNotFound(err) {
		return nil, uuid.Nil, err
	}
	taken := err == nil

	if s.emailDisabled {
		if taken {
			return nil, uuid.Nil, &api.ConflictError{Message: "email already registered"}
		}
		hash, err := s.password.Hash(input.Password)
		if err != nil {
			return nil, uuid.Nil, err
		}
		user := &models.User{
			Email:        input.Email,
			PasswordHash: hash,
			FirstName:    input.FirstName,
			LastName:     input.LastName,
			IsActive:     true,
			IsVerified:   true,
			// The tips series is opt-out; every email carries the way out.
			TipsEmailsEnabled: true,
		}
		if err := s.authRepo.CreateUnprovenUser(ctx, user); err != nil {
			return nil, uuid.Nil, err
		}
		return user, uuid.Nil, nil
	}

	// Up to the answer every address costs the same: the send budget and the
	// password hash are paid whether or not a claim follows. Storing the claim
	// and mailing its code happen only for an address that can be claimed,
	// so they run after the answer, where their time cannot be measured.
	allowed, err := s.allowEmailCodeSend(ctx, verificationCodePurpose, input.Email, "ip:"+input.ClientIP)
	if err != nil {
		return nil, uuid.Nil, err
	}
	hash, err := s.password.Hash(input.Password)
	if err != nil {
		return nil, uuid.Nil, err
	}
	claim := &models.EmailClaim{ID: uuid.New(), Email: input.Email, PasswordHash: hash, FirstName: input.FirstName, LastName: input.LastName}
	if !allowed || (taken && existing.IsVerified) {
		// claim.ID then names no claim; it only looks like one.
		return nil, claim.ID, nil
	}
	s.afterResponse(ctx, "registration verification failed", func(ctx context.Context) error {
		rawToken, tokenHash, expiresAt, err := newEmailVerificationToken()
		if err != nil {
			return err
		}
		if err := s.authRepo.CreateEmailClaim(ctx, claim, tokenHash, expiresAt); err != nil {
			return err
		}
		// A failed send leaves the claim stored; the person recovers through
		// resend.
		return sendVerificationEmail(s.mail, claim.Email, rawToken, s.frontendURL, input.Language)
	})
	return nil, claim.ID, nil
}

// afterResponse runs work only some addresses need (storing a claim or a
// reset token, mailing a code) after the caller has its answer, so the
// answer's timing cannot tell those addresses from the rest. The work outlives
// the request's context and logs its own failure.
func (s *UserService) afterResponse(ctx context.Context, failure string, work func(context.Context) error) {
	ctx = context.WithoutCancel(ctx)
	s.background.Add(1)
	go func() {
		defer s.background.Done()
		_ = safego.Run(failure, func() {
			if err := work(ctx); err != nil {
				log.Error().Err(err).Msg(failure)
			}
		})
	}()
}

// Drain waits for work started after a response, such as a code being
// mailed, to finish.
func (s *UserService) Drain() {
	s.background.Wait()
}

// DrainContext is Drain bounded by ctx. It reports whether the work finished.
func (s *UserService) DrainContext(ctx context.Context) bool {
	done := make(chan struct{})
	go func() {
		s.background.Wait()
		close(done)
	}()
	select {
	case <-done:
		return true
	case <-ctx.Done():
		return false
	}
}

func newEmailVerificationToken() (raw, hash string, expiresAt time.Time, err error) {
	const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	const tokenLength = 8
	rawBytes := make([]byte, tokenLength)
	for i := range rawBytes {
		var n [1]byte
		if _, err = rand.Read(n[:]); err != nil {
			return "", "", time.Time{}, err
		}
		rawBytes[i] = alphabet[int(n[0])%len(alphabet)]
	}
	raw = string(rawBytes)
	return raw, resetTokenHash(raw), time.Now().UTC().Add(30 * time.Minute), nil
}

// VerifyEmail atomically consumes a verification credential and returns the
// newly verified account. With a claim reference (the verify screen of the
// app that made the claim) the code proves that claim or nothing; without
// one (a code from an email link) it proves the claim it was issued for.
func (s *UserService) VerifyEmail(ctx context.Context, token, claim string) (*models.User, error) {
	invalid := &api.ValidationError{Message: "invalid or expired verification code"}
	if token == "" {
		return nil, &api.ValidationError{Field: "token", Message: "verification code is required"}
	}
	claimID, ok := parseClaimRef(claim)
	if !ok {
		return nil, invalid
	}
	userID, err := s.authRepo.ConsumeEmailVerification(ctx, resetTokenHash(token), claimID)
	if err != nil {
		return nil, invalid
	}
	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		return nil, err
	}
	return user, nil
}

// parseClaimRef reads a claim reference from a client. Empty is no reference
// (uuid.Nil); anything else that is not a claim id is not ok.
func parseClaimRef(claim string) (uuid.UUID, bool) {
	if claim == "" {
		return uuid.Nil, true
	}
	id, err := uuid.Parse(claim)
	return id, err == nil && id != uuid.Nil
}

// Every code-sending endpoint is public and answers the same way for every
// address, which makes it a free way to flood someone's inbox and burn the
// mail quota. Three sends per window from one requester (a client address,
// or the app holding a sign-up's claim) is plenty for a person and nothing
// for an abuser, and spending it throttles only that requester: a stranger
// cannot hold back the owner's own sign-up or reset code. Sends spread over
// many requesters meet the looser cap on the address itself. A throttled
// request is dropped silently, because a 429 would confirm the address
// exists.
const (
	emailCodeSendLimit        = 3
	emailCodeSendAddressLimit = 20
	emailCodeSendWindow       = 15 * time.Minute
	// verificationCodePurpose is the budget sign-up and resend share: both
	// mail the same kind of code to the same inbox.
	verificationCodePurpose = "verify-resend"
)

// allowEmailCodeSend reserves one send for the address under the given
// purpose, from requester's budget and the address's. It reports true when
// the send may go ahead.
func (s *UserService) allowEmailCodeSend(ctx context.Context, purpose, email, requester string) (bool, error) {
	if s.authRepo == nil {
		return true, nil
	}
	allowed, err := s.authRepo.ReserveLoginAttempt(ctx, purpose+":"+email+"|"+requester, emailCodeSendLimit, emailCodeSendWindow)
	if err == nil && allowed {
		allowed, err = s.authRepo.ReserveLoginAttempt(ctx, purpose+":"+email, emailCodeSendAddressLimit, emailCodeSendWindow)
	}
	if err != nil {
		return false, err
	}
	if !allowed {
		log.Info().Str("purpose", purpose).Msg("email code send throttled")
	}
	return allowed, nil
}

// ResendEmailVerification mails a new code for the claim the caller names, and
// for no other claim on the address. It intentionally returns no
// account-existence signal. clientIP is the caller's address; language, the
// app language the request asked for, is the email's.
func (s *UserService) ResendEmailVerification(ctx context.Context, email, claim, clientIP, language string) error {
	if s.emailDisabled {
		// Nothing can be delivered; answering like every other address keeps
		// this endpoint as uninformative as it is with mail.
		return nil
	}
	claimID, ok := parseClaimRef(claim)
	if !ok {
		return nil
	}
	email = validation.NormalizeEmail(email)
	// The app that made a claim names it, and only it can: its budget is
	// that claim's. A resend by address alone spends the client's.
	requester := "ip:" + clientIP
	if claimID != uuid.Nil {
		requester = "claim:" + claimID.String()
	}
	if allowed, err := s.allowEmailCodeSend(ctx, verificationCodePurpose, email, requester); err != nil || !allowed {
		return err
	}
	// Only an address with a pending claim gets a renewed code and a mail, so
	// both happen after the answer: a pending sign-up must not answer
	// measurably slower than an address with none.
	s.afterResponse(ctx, "verification resend failed", func(ctx context.Context) error {
		raw, hash, expiresAt, err := newEmailVerificationToken()
		if err != nil {
			return err
		}
		renewed, err := s.authRepo.RenewEmailClaim(ctx, claimID, email, hash, expiresAt)
		if err != nil || !renewed {
			return err
		}
		return sendVerificationEmail(s.mail, email, raw, s.frontendURL, language)
	})
	return nil
}

// Sign-in budgets. Guessing one address from one client gets a few tries;
// spending them throttles only that client, so a stranger cannot lock the
// owner out of signing in from their own connection. Guessing spread over
// many clients meets the looser cap on the address itself.
const (
	loginAttemptsPerClient  = 5
	loginClientWindow       = 5 * time.Minute
	loginAttemptsPerAddress = 30
	loginAddressWindow      = 15 * time.Minute
)

// Login validates credentials and returns the user with an access/refresh
// token pair. clientIP is the caller's address, which scopes the sign-in
// budget it spends.
func (s *UserService) Login(ctx context.Context, email, password, clientIP string) (*models.User, string, string, error) {
	email = validation.NormalizeEmail(email)
	clientKey, addressKey := "login:"+email+"|"+clientIP, "login:"+email
	var user *models.User
	var err error // of reading the user, who may not be there
	if refused := trip.Together(ctx, func(ctx context.Context) error {
		if s.authRepo == nil {
			return nil
		}
		allowed, err := s.authRepo.ReserveLoginAttempts(ctx,
			repositories.LoginLimit{Identifier: clientKey, Limit: loginAttemptsPerClient, Window: loginClientWindow},
			repositories.LoginLimit{Identifier: addressKey, Limit: loginAttemptsPerAddress, Window: loginAddressWindow})
		if err == nil && !allowed {
			return &api.ValidationError{Message: "too many attempts, please wait and try again"}
		}
		return err
	}, func(ctx context.Context) error {
		if user, err = s.userRepo.GetByEmail(ctx, email); err != nil && !isNotFound(err) {
			return err
		}
		return nil
	}); refused != nil {
		return nil, "", "", refused
	}
	if err != nil || !user.IsVerified {
		// No account owns the address yet. The password may be the one chosen
		// on a sign-up still waiting for its code: say so, distinct from a bad
		// credential, so the client opens the verification step instead of a
		// dead end.
		claimID, err := s.matchesPendingClaim(ctx, email, password)
		if err != nil {
			return nil, "", "", err
		}
		if claimID != uuid.Nil {
			return nil, "", "", &api.EmailUnverifiedError{Claim: claimID.String()}
		}
		return nil, "", "", &api.ValidationError{Message: "invalid email or password"}
	}

	if !s.password.Compare(user.PasswordHash, password) {
		return nil, "", "", &api.ValidationError{Message: "invalid email or password"}
	}
	if !user.IsActive {
		return nil, "", "", &api.ValidationError{Message: "account is inactive"}
	}

	var access, refresh string
	if err := trip.Together(ctx, func(ctx context.Context) error {
		if s.authRepo == nil {
			return nil
		}
		return s.authRepo.ClearLoginAttempts(trip.Unhurried(ctx), clientKey, addressKey)
	}, func(ctx context.Context) (err error) {
		trip.Pause(ctx, func() { access, refresh, err = s.jwt.GenerateTokenPair(user.ID.String(), []string{}) })
		return err
	}); err != nil {
		return nil, "", "", err
	}

	return user, access, refresh, nil
}

// matchesPendingClaim returns the claim still waiting on the address whose
// chosen password this is, or uuid.Nil. With no claim it still pays for one
// comparison, so an unknown address answers no faster than a known one.
func (s *UserService) matchesPendingClaim(ctx context.Context, email, password string) (uuid.UUID, error) {
	var claims []models.EmailClaim
	if s.authRepo != nil {
		var err error
		if claims, err = s.authRepo.PendingClaims(ctx, email); err != nil {
			return uuid.Nil, err
		}
	}
	if len(claims) == 0 {
		s.password.Compare(dummyPasswordHash, password)
		return uuid.Nil, nil
	}
	for _, claim := range claims {
		if s.password.Compare(claim.PasswordHash, password) {
			return claim.ID, nil
		}
	}
	return uuid.Nil, nil
}

// GetMe returns the authenticated user's profile from PostgreSQL.
func (s *UserService) GetMe(ctx context.Context, userID uuid.UUID) (*models.User, error) {
	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		if isNotFound(err) {
			return nil, &api.NotFoundError{Resource: "user"}
		}
		return nil, err
	}
	return s.validateCurrentUser(ctx, user)
}

// GetMeForAccessToken combines the persistent access-token check and user load
// in one database query. Signature and registered-claim validation happens in
// the JWT service before this method is called.
func (s *UserService) GetMeForAccessToken(
	ctx context.Context,
	userID uuid.UUID,
	jti string,
	issuedAt time.Time,
) (*models.User, error) {
	user, accessActive, err := s.userRepo.GetByAccessToken(ctx, userID, jti, issuedAt)
	if err != nil {
		if isNotFound(err) {
			return nil, ErrAccessRevoked
		}
		return nil, err
	}
	if !accessActive {
		return nil, ErrAccessRevoked
	}
	user, err = s.validateCurrentUser(ctx, user)
	if err != nil {
		return nil, err
	}
	// Only a person's own access token counts as using the app; integration
	// credentials (Home Assistant) resolve through GetMe and would otherwise
	// keep a lapsed account looking active forever. The row already says when
	// the last touch was, so most requests skip the write. A failed touch is
	// bookkeeping for the re-engagement email and never fails the request.
	if !user.IsGuest && seenLongAgo(user.LastActiveAt) {
		s.touch(ctx, user.ID, s.userRepo.TouchActivity)
	}
	return user, nil
}

// ProvesAccess stands in for GetMeForAccessToken in the transaction of a
// change that is sent before that has answered (trip.DB.Ahead).
func (s *UserService) ProvesAccess(userID uuid.UUID, jti string, issuedAt time.Time) trip.Statement {
	return s.userRepo.ProvesAccess(userID, jti, issuedAt)
}

func (s *UserService) validateCurrentUser(ctx context.Context, user *models.User) (*models.User, error) {
	if !user.IsActive {
		return nil, &api.ValidationError{Message: "account is inactive"}
	}
	if user.IsGuest && seenLongAgo(user.GuestLastSeenAt) {
		// Activity is deliberately refreshed only after the account has passed
		// the active checks above. A stale token cannot revive a locked guest.
		s.touch(ctx, user.ID, s.userRepo.TouchGuestActivity)
	}
	// A guest that has supplied an email but has not completed verification may
	// continue the guest session long enough to enter the emailed code. It does
	// not receive a normal account session until verification consumes the code.
	if !user.IsVerified && !user.IsGuest {
		return nil, &api.ValidationError{Message: "account is not verified"}
	}

	return user, nil
}

// seenLongAgo reports whether a note of when someone last used the app is due
// again; the note itself is written at most hourly.
func seenLongAgo(at *time.Time) bool { return at == nil || time.Since(*at) > time.Hour }

// touch notes that someone used the app, beside the request: nobody waits
// for it, and one that fails is due again with the next request.
func (s *UserService) touch(ctx context.Context, id uuid.UUID, note func(context.Context, uuid.UUID) error) {
	ctx = trip.Alone(ctx)
	safego.Go("note activity", func() {
		ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
		defer cancel()
		_ = note(trip.Unhurried(ctx), id)
	})
}

// RefreshFor rotates userID's refresh session with rotate, which proves they
// hold a live one, and unlocks an inactive guest: a locked guest can return
// without an email-based account-recovery flow, while an expired guest remains
// permanently unavailable after cleanup. Who they are is read meanwhile.
func (s *UserService) RefreshFor(ctx context.Context, userID uuid.UUID, rotate func() error) error {
	var user *models.User
	var err error
	if refused := trip.Together(ctx, func(ctx context.Context) (err error) {
		trip.Pause(ctx, func() { err = rotate() })
		return err
	}, func(ctx context.Context) error {
		user, err = s.userRepo.GetByID(ctx, userID)
		return nil
	}); refused != nil {
		return refused
	}
	if err != nil {
		if isNotFound(err) {
			return api.ErrUnauthorized
		}
		return err
	}
	if !user.IsGuest {
		if !user.IsActive {
			return &api.ValidationError{Message: "account is inactive"}
		}
		return nil
	}
	if user.IsActive {
		return nil
	}
	return s.userRepo.ReactivateGuest(ctx, userID)
}

// UpdateMeInput holds optional fields for updating the current user.
type UpdateMeInput struct {
	FirstName         *string
	LastName          *string
	AvatarURL         *string
	TipsEmailsEnabled *bool
	// Language is the app's UI language; an empty string clears it.
	Language *string
	// TimeZone is the device's IANA zone.
	TimeZone *string
}

// UpdateMe updates the authenticated user's profile fields.
func (s *UserService) UpdateMe(ctx context.Context, userID uuid.UUID, input UpdateMeInput) (*models.User, error) {
	var user *models.User
	if caller, ok := api.UserFromContext(ctx); ok && caller.ID == userID {
		read := *caller // with the session, just now
		user = &read
	} else {
		var err error
		if user, err = s.userRepo.GetByID(ctx, userID); err != nil {
			if isNotFound(err) {
				return nil, &api.NotFoundError{Resource: "user"}
			}
			return nil, err
		}
	}
	if !user.IsActive {
		return nil, &api.ValidationError{Message: "account is inactive"}
	}
	if !user.IsVerified {
		return nil, &api.ValidationError{Message: "account is not verified"}
	}
	before := *user

	if input.FirstName != nil {
		if err := validation.Name(*input.FirstName, "first_name"); err != nil {
			return nil, &api.ValidationError{Field: "first_name", Message: err.Error()}
		}
		user.FirstName = *input.FirstName
	}
	if input.LastName != nil {
		// Empty is a one-word name, as at sign-up.
		if err := validation.MaxLength(*input.LastName, validation.MaxNameLength, "last_name"); err != nil {
			return nil, &api.ValidationError{Field: "last_name", Message: err.Error()}
		}
		user.LastName = *input.LastName
	}
	if input.AvatarURL != nil {
		if err := validation.MaxLength(*input.AvatarURL, 500, "avatar_url"); err != nil {
			return nil, &api.ValidationError{Field: "avatar_url", Message: err.Error()}
		}
		user.AvatarURL = input.AvatarURL
	}
	if input.TipsEmailsEnabled != nil {
		user.TipsEmailsEnabled = *input.TipsEmailsEnabled
	}
	// The device's zone, sent unasked with the language: one this server
	// cannot read is dropped rather than refusing the whole update.
	if input.TimeZone != nil && !householdtime.Valid(*input.TimeZone) {
		input.TimeZone = nil
	}
	var language *string
	if input.Language != nil && *input.Language != "" {
		if err := validation.Language(*input.Language, "language"); err != nil {
			return nil, &api.ValidationError{Field: "language", Message: err.Error()}
		}
		language = input.Language
	}

	if input.Language != nil {
		user.Language = language
	}
	if err := s.userRepo.UpdateProfile(ctx, user, repositories.ProfileEdit{Language: input.Language != nil, TimeZone: input.TimeZone}); err != nil {
		return nil, err
	}
	if before.FirstName != user.FirstName || before.LastName != user.LastName ||
		input.AvatarURL != nil {
		s.publishMemberUpdated(ctx, user)
	}
	return user, nil
}

// publishMemberUpdated tells the person's households that how they are shown
// changed, so open apps stop saying the old name. It never fails the change.
func (s *UserService) publishMemberUpdated(ctx context.Context, user *models.User) {
	if s.hub == nil {
		return
	}
	households := user.Households // read with the session
	if households == nil {
		var err error
		if households, err = s.userRepo.HouseholdIDs(ctx, user.ID); err != nil {
			return
		}
	}
	for _, id := range households {
		publishDomainEvent(s.hub, "member:updated", id, map[string]string{"user_id": user.ID.String()})
	}
}

// DeleteMe soft-deletes the authenticated user's account.
func (s *UserService) DeleteMe(ctx context.Context, userID uuid.UUID) error {
	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		if isNotFound(err) {
			return &api.NotFoundError{Resource: "user"}
		}
		return err
	}
	if !user.IsActive {
		return &api.ValidationError{Message: "account is inactive"}
	}
	if !user.IsVerified {
		return &api.ValidationError{Message: "account is not verified"}
	}
	if s.jwt != nil {
		if err := s.jwt.RevokeUserSessions(userID); err != nil {
			return err
		}
	}
	left, err := s.userRepo.SoftDelete(ctx, userID)
	if err != nil {
		return err
	}
	PublishMembersLeft(s.hub, left)
	// After the answer and never failing it: the billing job retries.
	if s.billing != nil {
		s.afterResponse(ctx, "stop billing of a deleted account", s.billing.StopBillingOfDeletedAccounts)
	}
	return nil
}

// ChangePassword updates the user's password after verifying the current one.
func (s *UserService) ChangePassword(ctx context.Context, userID uuid.UUID, oldPassword, newPassword string) error {
	if err := validation.Password(newPassword); err != nil {
		return &api.ValidationError{Field: "new_password", Message: err.Error()}
	}

	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		if isNotFound(err) {
			return &api.NotFoundError{Resource: "user"}
		}
		return err
	}
	if !user.IsActive {
		return &api.ValidationError{Message: "account is inactive"}
	}
	if !user.IsVerified {
		return &api.ValidationError{Message: "account is not verified"}
	}

	if !s.password.Compare(user.PasswordHash, oldPassword) {
		return &api.ValidationError{Message: "incorrect current password"}
	}

	hash, err := s.password.Hash(newPassword)
	if err != nil {
		return err
	}
	if err := s.authRepo.UpdatePasswordAndRevokeSessions(ctx, userID, hash); err != nil {
		return err
	}
	return nil
}

// RequestPasswordReset generates a reset token and sends it via email.
// To prevent email enumeration, it always returns nil when the email is not found.
// On a server with no email provider it refuses every request alike with
// an EmailUnavailableError, which says nothing about the address. The email
// is in the account's app language, else the one the request asked for.
func (s *UserService) RequestPasswordReset(ctx context.Context, email, clientIP, requestLanguage string) error {
	if s.emailDisabled {
		return errPasswordResetUnavailable
	}
	email = validation.NormalizeEmail(email)
	if allowed, err := s.allowEmailCodeSend(ctx, "password-reset", email, "ip:"+clientIP); err != nil || !allowed {
		return err
	}
	user, err := s.userRepo.GetByEmail(ctx, email)
	if err != nil || !user.IsActive || !user.IsVerified {
		return nil
	}
	// Only a real account gets a token and an email, so both happen after the
	// answer: an unknown address must not answer measurably faster.
	s.afterResponse(ctx, "password reset delivery failed", func(ctx context.Context) error {
		tokenStr, tokenHash, expiresAt, err := newEmailVerificationToken()
		if err != nil {
			return err
		}
		resetToken := &models.PasswordResetToken{UserID: user.ID, Token: tokenHash, ExpiresAt: expiresAt}
		if err := s.authRepo.CreatePasswordResetToken(ctx, resetToken); err != nil {
			return err
		}
		if err := sendPasswordResetEmail(s.mail, user.Email, tokenStr, s.frontendURL, emailLanguage(user.Language, requestLanguage)); err != nil {
			return fmt.Errorf("send password reset email: %w", err)
		}
		return nil
	})
	return nil
}

// ConfirmPasswordReset validates a reset token, updates the user's password,
// and returns the account so the caller can sign it in. Holding the emailed
// code is as strong a proof as knowing the new password, and asking the
// person to type that password again on the login screen right after
// choosing it is a step nobody wants. Every older session is revoked by the
// consume; the one issued from this result is the only one left.
func (s *UserService) ConfirmPasswordReset(ctx context.Context, token, newPassword string) (*models.User, error) {
	if err := validation.Password(newPassword); err != nil {
		return nil, &api.ValidationError{Field: "new_password", Message: err.Error()}
	}

	hash, err := s.password.Hash(newPassword)
	if err != nil {
		return nil, err
	}
	userID, err := s.authRepo.ConsumePasswordReset(ctx, resetTokenHash(token), hash)
	if err != nil {
		return nil, &api.ValidationError{Message: "invalid or expired token"}
	}
	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		return nil, err
	}
	return user, nil
}

func resetTokenHash(token string) string {
	digest := sha256.Sum256([]byte(strings.ToUpper(strings.TrimSpace(token))))
	return hex.EncodeToString(digest[:])
}

// ClaimAccountInput holds fields for claiming a pre-created or guest account.
type ClaimAccountInput struct {
	Password  string
	FirstName string
	LastName  string
}

// ClaimAccount allows a user to set a password and claim their account.
func (s *UserService) ClaimAccount(ctx context.Context, userID uuid.UUID, input ClaimAccountInput) (*models.User, error) {
	if err := validation.Password(input.Password); err != nil {
		return nil, &api.ValidationError{Field: "password", Message: err.Error()}
	}
	if input.FirstName != "" {
		if err := validation.Name(input.FirstName, "first_name"); err != nil {
			return nil, &api.ValidationError{Field: "first_name", Message: err.Error()}
		}
	}
	if input.LastName != "" {
		if err := validation.Name(input.LastName, "last_name"); err != nil {
			return nil, &api.ValidationError{Field: "last_name", Message: err.Error()}
		}
	}

	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		if isNotFound(err) {
			return nil, &api.NotFoundError{Resource: "user"}
		}
		return nil, err
	}
	if user.IsGuest {
		return nil, &api.ValidationError{Message: "guest accounts must be converted and email-verified before claiming"}
	}
	if !user.IsVerified {
		return nil, &api.ValidationError{Message: "email verification is required before claiming this account"}
	}
	if user.IsActive && user.IsVerified && user.PasswordHash != "" && !user.IsGuest {
		return nil, &api.ConflictError{Message: "account already claimed"}
	}

	hash, err := s.password.Hash(input.Password)
	if err != nil {
		return nil, err
	}

	user.PasswordHash = hash
	user.FirstName = input.FirstName
	user.LastName = input.LastName
	user.IsActive = true
	// Claiming never proves ownership of an email address. Verification must
	// have happened through the one-time email credential before this method is
	// allowed to set a password.
	user.IsVerified = true
	user.IsGuest = false

	if err := s.userRepo.Update(ctx, user); err != nil {
		return nil, err
	}
	if err := s.jwt.RevokeUserSessions(user.ID); err != nil {
		return nil, err
	}
	return user, nil
}

// CreatePushSubscription registers a web-push subscription for the current user.
func (s *UserService) CreatePushSubscription(ctx context.Context, sub *models.PushSubscription) error {
	if sub == nil {
		return &api.ValidationError{Message: "subscription is required"}
	}
	if sub.UserID == uuid.Nil {
		return &api.ValidationError{Message: "user_id is required"}
	}
	if sub.Endpoint == "" || sub.P256dh == "" || sub.Auth == "" {
		return &api.ValidationError{Message: "endpoint, p256dh, and auth are required"}
	}
	// Browser-provided key material is short base64url data. Bound each field
	// before it reaches storage so a malicious registration cannot consume
	// oversized rows or memory in downstream push code.
	const maxPushKeyLength = 512
	if len(sub.P256dh) > maxPushKeyLength {
		return &api.ValidationError{Field: "p256dh", Message: "p256dh exceeds maximum length of 512 bytes"}
	}
	if len(sub.Auth) > maxPushKeyLength {
		return &api.ValidationError{Field: "auth", Message: "auth exceeds maximum length of 512 bytes"}
	}
	if err := pushvalidate.ValidatePushEndpoint(sub.Endpoint); err != nil {
		return err
	}
	if err := s.authRepo.CreatePushSubscription(ctx, sub); err != nil {
		return err
	}
	return nil
}

// ListPushSubscriptions lists all web-push subscriptions for the current user.
func (s *UserService) ListPushSubscriptions(ctx context.Context, userID uuid.UUID) ([]models.PushSubscription, error) {
	if userID == uuid.Nil {
		return nil, &api.ValidationError{Message: "user_id is required"}
	}
	return s.authRepo.ListPushSubscriptionsByUser(ctx, userID)
}

// DeletePushSubscription deletes a web-push subscription by ID.
func (s *UserService) DeletePushSubscription(ctx context.Context, userID, subID uuid.UUID) error {
	if userID == uuid.Nil || subID == uuid.Nil {
		return &api.ValidationError{Message: "user_id and subscription id are required"}
	}
	// We don't currently enforce ownership in the repo layer; do a best-effort check first.
	subs, err := s.authRepo.ListPushSubscriptionsByUser(ctx, userID)
	if err != nil {
		return err
	}
	owned := false
	for _, s := range subs {
		if s.ID == subID {
			owned = true
			break
		}
	}
	if !owned {
		return &api.NotFoundError{Resource: "push subscription", ID: subID.String()}
	}
	return s.authRepo.DeletePushSubscription(ctx, subID)
}

// ---------------------------------------------------------------------------
// Device tokens (FCM — mobile push)
// ---------------------------------------------------------------------------

// SaveDeviceToken upserts an FCM device token for the current user, with
// the install's push relay key when the app sent one (32 bytes).
func (s *UserService) SaveDeviceToken(ctx context.Context, userID uuid.UUID, platform, token string, relayKey []byte) (*models.DeviceToken, error) {
	if userID == uuid.Nil {
		return nil, &api.ValidationError{Field: "user_id", Message: "user_id is required"}
	}
	if platform != "android" && platform != "ios" {
		return nil, &api.ValidationError{Field: "platform", Message: "platform must be android or ios"}
	}
	if token == "" {
		return nil, &api.ValidationError{Field: "token", Message: "token is required"}
	}
	const maxDeviceTokenLength = 4096
	if len(token) > maxDeviceTokenLength {
		return nil, &api.ValidationError{Field: "token", Message: "token exceeds maximum length of 4096 bytes"}
	}
	if relayKey != nil && len(relayKey) != 32 {
		return nil, &api.ValidationError{Field: "relay_key", Message: "relay_key must be 32 bytes"}
	}
	return s.authRepo.SaveDeviceToken(ctx, userID, platform, token, relayKey)
}

// DeleteDeviceToken removes a device token by ID, scoped to the owning user.
func (s *UserService) DeleteDeviceToken(ctx context.Context, userID, tokenID uuid.UUID) error {
	err := s.authRepo.DeleteDeviceToken(ctx, userID, tokenID)
	if errors.Is(err, pgx.ErrNoRows) {
		return &api.NotFoundError{Resource: "device token", ID: tokenID.String()}
	}
	return err
}

// isNotFound reports whether err indicates a missing resource from any repository.
func isNotFound(err error) bool {
	if err == nil {
		return false
	}
	if errors.Is(err, pgx.ErrNoRows) {
		return true
	}
	switch err.Error() {
	case "user not found",
		"oauth account not found",
		"token not found",
		"token not found or already used",
		"push subscription not found":
		return true
	}
	return false
}
