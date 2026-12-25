package services

import (
	"context"
	cryptorand "crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"math/big"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/internal/watch"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

var ErrGuestCreationLimit = errors.New("guest creation limit reached")

// GuestProfile is what a new guest may bring (POST /auth/guest): the name
// the person typed, and the app's language and the device's time zone, as an
// account reports them later (PATCH /auth/me). All optional: a guest without
// a name gets a placeholder (models.IsPlaceholderGuestName, D-79).
type GuestProfile struct {
	FirstName string
	Language  string
	TimeZone  string
}

// GuestLimits are the creation budgets beyond the fixed ones: guests per IP
// address an hour and per install a day (GUEST_CREATE_IP_HOURLY_LIMIT,
// GUEST_CREATE_DEVICE_DAILY_LIMIT). Zero leaves that budget out.
//
// PerIPHourWithInstall (GUEST_CREATE_IP_HOURLY_LIMIT_WITH_INSTALL) is the
// looser hourly ceiling of an address for requests the per-install budget
// already holds: many phones share one address behind a mobile carrier
// (carrier-grade NAT), and a busy one would otherwise lock all of them out
// after ten guests. Install ids are made by the client, so the address keeps
// a ceiling: zero leaves the hourly one out for such requests, and the daily
// one stays (guestIPDayLimitWithInstall).
type GuestLimits struct {
	PerIPHour            int
	PerDeviceDay         int
	PerIPHourWithInstall int
}

// Guests one address may make a day: without an install id, and when the
// request carries one the per-install budget holds (see GuestLimits).
const (
	guestIPDayLimit            = 30
	guestIPDayLimitWithInstall = 150
)

// GuestService manages guest user lifecycle.
type GuestService struct {
	userRepo        repositories.UserRepo
	jwtService      JWTService
	passwordService PasswordService
	authRepo        repositories.AuthRepo
	limits          GuestLimits
	// letters mails the code of a conversion.
	letters guestLetters
	// emailDisabled: the server has no email provider, so a conversion
	// cannot mail a code (see SetEmailConfigured).
	emailDisabled bool
	hub           *sse.Hub
}

// SetHub enables telling a guest's housemates the name they save their
// account under.
func (s *GuestService) SetHub(hub *sse.Hub) { s.hub = hub }

// guestLetters mails the code of an upgrade: Letters, or a stand-in in tests.
type guestLetters interface {
	Ready() error
	Upgrade(ctx context.Context, claim *models.EmailClaim, language string) error
}

// SetLetters connects what mails the code.
func (s *GuestService) SetLetters(l guestLetters) { s.letters = l }

// SetLimits sets the per-IP hourly and per-install daily creation budgets.
func (s *GuestService) SetLimits(limits GuestLimits) { s.limits = limits }

// SetEmailConfigured tells the service whether an email provider exists
// (config.EmailConfigured). Unset, the service assumes it does.
func (s *GuestService) SetEmailConfigured(configured bool) {
	s.emailDisabled = !configured
}

// NewGuestService creates a new GuestService.
func NewGuestService(
	userRepo repositories.UserRepo,
	jwtService JWTService,
	passwordService PasswordService,
) *GuestService {
	return &GuestService{
		userRepo:        userRepo,
		jwtService:      jwtService,
		passwordService: passwordService,
	}
}

// NewGuestServiceWithAuth wires the verification dependencies required when a
// guest supplies an email address. Keeping the plain constructor is useful for
// isolated callers that only create guests; conversion in production must use
// this constructor so an arbitrary address is never treated as verified.
func NewGuestServiceWithAuth(
	userRepo repositories.UserRepo,
	jwtService JWTService,
	passwordService PasswordService,
	authRepo repositories.AuthRepo,
) *GuestService {
	svc := NewGuestService(userRepo, jwtService, passwordService)
	svc.authRepo = authRepo
	return svc
}

// CreateGuest generates a random guest name and creates a guest user.
func (s *GuestService) CreateGuest(ctx context.Context) (*models.User, string, string, error) {
	return s.createGuest(ctx, GuestProfile{})
}

// CreateGuestForIdentity applies database-backed quotas before allocating a
// permanent user row. The installation ID is the primary signal; the wider IP
// budgets limit clients that deliberately omit or rotate it. installID is
// the verified identity (App Check or Turnstile bound), rawInstallID the
// app's own install id header, which is not proof but still keeps one honest
// device from minting guests in a loop.
func (s *GuestService) CreateGuestForIdentity(ctx context.Context, ip, installID, rawInstallID string, profile GuestProfile) (*models.User, string, string, error) {
	profile, err := checkGuestProfile(profile)
	if err != nil {
		return nil, "", "", err
	}
	if s.authRepo != nil {
		type budget = repositories.LoginLimit
		var budgets []budget
		// Held per install: the address's own budgets can be looser.
		perInstall := false
		if installID != "" {
			budgets = append(budgets, budget{Identifier: guestQuotaKey("install", installID), Limit: 3, Window: 30 * 24 * time.Hour})
			perInstall = true
		}
		if device := deviceQuotaIdentity(rawInstallID); device != "" && s.limits.PerDeviceDay > 0 {
			budgets = append(budgets, budget{Identifier: guestQuotaKey("device", device), Limit: s.limits.PerDeviceDay, Window: 24 * time.Hour})
			perInstall = true
		}
		// One count per address whatever the request carries, checked against
		// the limit of its kind: requests without an install id stop at the
		// strict limit even when phones behind the address made more.
		ipHour, ipDay := s.limits.PerIPHour, guestIPDayLimit
		if perInstall {
			ipHour, ipDay = s.limits.PerIPHourWithInstall, guestIPDayLimitWithInstall
		}
		if ipHour > 0 {
			budgets = append(budgets, budget{Identifier: guestQuotaKey("ip-hour", ip), Limit: ipHour, Window: time.Hour})
		}
		budgets = append(budgets, budget{Identifier: guestQuotaKey("ip", ip), Limit: ipDay, Window: 24 * time.Hour})
		allowed, err := s.authRepo.ReserveLoginAttempts(ctx, budgets...)
		if err != nil {
			return nil, "", "", err
		}
		if !allowed {
			return nil, "", "", ErrGuestCreationLimit
		}
	}
	return s.createGuest(ctx, profile)
}

// checkGuestProfile validates what a new guest brought. A name must be a
// real one; a language or zone this server cannot read is dropped rather
// than refusing the guest, as an account's own report of them is.
func checkGuestProfile(p GuestProfile) (GuestProfile, error) {
	p.FirstName = strings.TrimSpace(p.FirstName)
	if p.FirstName != "" {
		if err := validation.Name(p.FirstName, "first_name"); err != nil {
			return p, &api.ValidationError{Field: "first_name", Message: err.Error()}
		}
	}
	if p.Language != "" && validation.Language(p.Language, "language") != nil {
		p.Language = ""
	}
	if p.TimeZone != "" && !householdtime.Valid(p.TimeZone) {
		p.TimeZone = ""
	}
	return p, nil
}

// deviceQuotaIdentity is the install id header as a budget key: only a
// well-formed UUID counts, so junk cannot spend another device's budget.
func deviceQuotaIdentity(raw string) string {
	parsed, err := uuid.Parse(strings.TrimSpace(raw))
	if err != nil || parsed == uuid.Nil {
		return ""
	}
	return parsed.String()
}

func (s *GuestService) createGuest(ctx context.Context, profile GuestProfile) (*models.User, string, string, error) {
	// No last name: a guest who then gives one word ("Sam") is "Sam", not
	// "Sam Guest" in English whatever the household's language. A guest
	// who gave no name gets a placeholder, so the feed, notifications and
	// balances always have a name to show; has_name tells the app to ask.
	name := profile.FirstName
	if name == "" {
		name = generateGuestName()
	}
	user := &models.User{
		ID:         uuid.New(),
		Email:      fmt.Sprintf("guest_%s@mitlist.local", uuid.NewString()),
		FirstName:  name,
		IsActive:   true,
		IsVerified: true,
		IsGuest:    true,
	}
	// The language decides the words of the guest's notifications, and the
	// zone the days of a household made without one (CreateGroup).
	if profile.Language != "" {
		user.Language = &profile.Language
	}
	tokens := func() (string, string, error) {
		return s.jwtService.GenerateTokenPair(user.ID.String(), []string{"guest"})
	}
	var session []trip.Statement
	if jwtService, ok := s.jwtService.(sessionOpener); ok {
		opening, opened, err := jwtService.OpenSession(user.ID.String(), []string{"guest"})
		if err != nil {
			return nil, "", "", fmt.Errorf("generate tokens: %w", err)
		}
		session, tokens = []trip.Statement{opening}, opened
	}
	if err := s.userRepo.CreateGuest(ctx, user, profile.TimeZone, session...); err != nil {
		return nil, "", "", fmt.Errorf("create guest: %w", err)
	}
	access, refresh, err := tokens()
	if err != nil {
		return nil, "", "", fmt.Errorf("generate tokens: %w", err)
	}

	return user, access, refresh, nil
}

func guestQuotaKey(kind, value string) string {
	digest := sha256.Sum256([]byte(strings.TrimSpace(value)))
	return "guest:" + kind + ":" + hex.EncodeToString(digest[:])
}

// GetGuest retrieves a guest user by ID.
func (s *GuestService) GetGuest(ctx context.Context, userID uuid.UUID) (*models.User, error) {
	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil {
		return nil, refusal(err, &api.NotFoundError{Resource: "guest user", ID: userID.String()})
	}
	if !user.IsGuest {
		return nil, &api.ValidationError{Field: "user", Message: "user is not a guest"}
	}
	if !user.IsActive {
		return nil, &api.ValidationError{Message: "guest account is locked; refresh the app session to reactivate it"}
	}
	return user, nil
}

// ConvertGuest starts turning a guest into a normal account: it mails a code
// to the address and stores the address and password on a claim, leaving the
// guest's row exactly as it is. Proving the code (UserService.VerifyEmail)
// upgrades the row in place, so the guest keeps its data; an address the
// guest cannot prove never reaches its row.
// GuestConversion is a guest's pending upgrade: its session, and the claim
// its emailed code proves.
type GuestConversion struct {
	User         *models.User
	AccessToken  string
	RefreshToken string
	Claim        uuid.UUID
}

func (s *GuestService) ConvertGuest(ctx context.Context, guestID uuid.UUID, email, password, firstName, lastName, requestLanguage string) (*GuestConversion, error) {
	email = validation.NormalizeEmail(email)
	if err := validation.Email(email); err != nil {
		return nil, &api.ValidationError{Field: "email", Message: err.Error()}
	}
	if err := validation.Password(password); err != nil {
		return nil, &api.ValidationError{Field: "password", Message: err.Error()}
	}
	if err := validation.Name(firstName, "first_name"); err != nil {
		return nil, &api.ValidationError{Field: "first_name", Message: err.Error()}
	}
	// One name is a whole name, as at sign-up: the last name may be empty.
	if lastName != "" {
		if err := validation.Name(lastName, "last_name"); err != nil {
			return nil, &api.ValidationError{Field: "last_name", Message: err.Error()}
		}
	}
	user, err := s.userRepo.GetByID(ctx, guestID)
	if err != nil {
		return nil, refusal(err, &api.NotFoundError{Resource: "guest user", ID: guestID.String()})
	}
	if !user.IsGuest {
		return nil, &api.ValidationError{Field: "user", Message: "user is not a guest"}
	}
	if !user.IsActive {
		return nil, &api.ValidationError{Message: "guest account is locked; refresh the app session to reactivate it"}
	}
	if s.authRepo == nil || s.letters == nil && !s.emailDisabled {
		return nil, fmt.Errorf("guest conversion verification is not configured")
	}
	if s.emailDisabled {
		return s.convertGuestWithoutEmail(ctx, user, email, password, firstName, lastName)
	}
	if err := s.letters.Ready(); err != nil {
		return nil, err
	}
	if existing, lookupErr := s.userRepo.GetByEmail(ctx, email); lookupErr == nil && existing.ID != guestID && existing.IsVerified {
		return nil, &api.ConflictError{Message: "email is not available"}
	}

	hash, err := s.passwordService.Hash(password)
	if err != nil {
		return nil, fmt.Errorf("hash password: %w", err)
	}

	claim := &models.EmailClaim{ID: uuid.New(), Email: email, PasswordHash: hash, FirstName: firstName, LastName: lastName, GuestID: &guestID}
	if err := s.letters.Upgrade(ctx, claim, emailLanguage(user.Language, requestLanguage)); err != nil {
		return nil, fmt.Errorf("create guest verification: %w", err)
	}
	watch.Count("guest_upgrade", "begun")
	// The guest stays signed in as they are until the code is proven, which
	// ends their sessions itself: were they ended here and this answer lost on
	// the way, the phone would be signed out of the only way in.
	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), []string{"guest"})
	if err != nil {
		return nil, fmt.Errorf("generate tokens: %w", err)
	}

	return &GuestConversion{User: user, AccessToken: access, RefreshToken: refresh, Claim: claim.ID}, nil
}

// convertGuestWithoutEmail upgrades a guest on a server with no email
// provider, where no code could reach it: the row becomes a full account at
// once, as a sign-up does there (UserService.Register), with its address
// recorded as claimed, not proven. No claim is left waiting for a code.
func (s *GuestService) convertGuestWithoutEmail(ctx context.Context, user *models.User, email, password, firstName, lastName string) (*GuestConversion, error) {
	existing, err := s.userRepo.GetByEmail(ctx, email)
	if err != nil && !isNotFound(err) {
		return nil, err
	}
	if err == nil && existing.ID != user.ID {
		return nil, &api.ConflictError{Message: "email already registered"}
	}
	hash, err := s.passwordService.Hash(password)
	if err != nil {
		return nil, fmt.Errorf("hash password: %w", err)
	}
	upgraded, err := s.authRepo.UpgradeGuestUnproven(ctx, user.ID, email, hash, firstName, lastName)
	if isNotFound(err) { // The same button pressed twice: the other one did it.
		return nil, &api.ValidationError{Field: "user", Message: "user is not a guest"}
	}
	if err != nil {
		return nil, fmt.Errorf("upgrade guest: %w", err)
	}
	publishMemberUpdated(ctx, s.hub, s.userRepo, user.ID, nil)
	if err := s.jwtService.RevokeUserSessions(user.ID); err != nil {
		return nil, fmt.Errorf("revoke guest sessions: %w", err)
	}
	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), []string{})
	if err != nil {
		return nil, fmt.Errorf("generate tokens: %w", err)
	}
	return &GuestConversion{User: upgraded, AccessToken: access, RefreshToken: refresh}, nil
}

func generateGuestName() string {
	adj := models.GuestNameAdjectives[secureIndex(len(models.GuestNameAdjectives))]
	noun := models.GuestNameNouns[secureIndex(len(models.GuestNameNouns))]
	return fmt.Sprintf("%s %s", adj, noun)
}

func secureIndex(length int) int {
	if length <= 1 {
		return 0
	}
	n, err := cryptorand.Int(cryptorand.Reader, big.NewInt(int64(length)))
	if err != nil {
		// Failure to obtain entropy should not make guest creation panic. The
		// value is cosmetic; the account ID remains generated by uuid.New.
		return 0
	}
	return int(n.Int64())
}
