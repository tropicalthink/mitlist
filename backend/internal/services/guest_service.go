package services

import (
	"context"
	cryptorand "crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"math/big"
	"slices"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

var ErrGuestCreationLimit = errors.New("guest creation limit reached")

var (
	guestAdjectives = []string{
		"Happy", "Clever", "Brave", "Mighty", "Swift", "Bright", "Calm", "Jolly",
	}
	guestNouns = []string{
		"Guest", "Visitor", "Traveler", "Wanderer", "Friend", "Penguin", "Otter", "Fox",
	}
)

// GuestService manages guest user lifecycle.
type GuestService struct {
	userRepo        repositories.UserRepo
	jwtService      JWTService
	passwordService PasswordService
	authRepo        repositories.AuthRepo
	mailService     MailService
	frontendURL     string
	// emailDisabled: the server has no email provider, so a conversion
	// cannot mail a code (see SetEmailConfigured).
	emailDisabled bool
}

// SetEmailConfigured tells the service whether an email provider exists
// (config.EmailConfigured). Unset, the service assumes it does.
func (s *GuestService) SetEmailConfigured(configured bool) {
	s.emailDisabled = !configured
}

// SetFrontendURL configures the web fallback link included in verification
// emails. The code remains usable when the app link cannot be opened.
func (s *GuestService) SetFrontendURL(frontendURL string) {
	s.frontendURL = strings.TrimRight(frontendURL, "/")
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
	mailService MailService,
) *GuestService {
	svc := NewGuestService(userRepo, jwtService, passwordService)
	svc.authRepo = authRepo
	svc.mailService = mailService
	return svc
}

// CreateGuest generates a random guest name and creates a guest user.
func (s *GuestService) CreateGuest(ctx context.Context) (*models.User, string, string, error) {
	return s.createGuest(ctx)
}

// CreateGuestForIdentity applies database-backed quotas before allocating a
// permanent user row. The installation ID is the primary signal; the wider IP
// budget limits clients that deliberately omit or rotate it.
func (s *GuestService) CreateGuestForIdentity(ctx context.Context, ip, installID string) (*models.User, string, string, error) {
	if s.authRepo != nil {
		if installID != "" {
			allowed, err := s.authRepo.ReserveLoginAttempt(ctx, guestQuotaKey("install", installID), 3, 30*24*time.Hour)
			if err != nil {
				return nil, "", "", err
			}
			if !allowed {
				return nil, "", "", ErrGuestCreationLimit
			}
		}
		allowed, err := s.authRepo.ReserveLoginAttempt(ctx, guestQuotaKey("ip", ip), 30, 24*time.Hour)
		if err != nil {
			return nil, "", "", err
		}
		if !allowed {
			return nil, "", "", ErrGuestCreationLimit
		}
	}
	return s.createGuest(ctx)
}

func (s *GuestService) createGuest(ctx context.Context) (*models.User, string, string, error) {
	// No last name: a guest who then gives one word ("Sam") is "Sam", not
	// "Sam Guest" in English whatever the household's language.
	user := &models.User{
		ID:         uuid.New(),
		Email:      fmt.Sprintf("guest_%s@mitlist.local", uuid.NewString()),
		FirstName:  generateGuestName(),
		IsActive:   true,
		IsVerified: true,
		IsGuest:    true,
	}
	if err := s.userRepo.Create(ctx, user); err != nil {
		return nil, "", "", fmt.Errorf("create guest: %w", err)
	}

	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), []string{"guest"})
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
		return nil, &api.NotFoundError{Resource: "guest user", ID: userID.String()}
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
		return nil, &api.NotFoundError{Resource: "guest user", ID: guestID.String()}
	}
	if !user.IsGuest {
		return nil, &api.ValidationError{Field: "user", Message: "user is not a guest"}
	}
	if !user.IsActive {
		return nil, &api.ValidationError{Message: "guest account is locked; refresh the app session to reactivate it"}
	}
	if s.authRepo == nil || s.mailService == nil {
		return nil, fmt.Errorf("guest conversion verification is not configured")
	}
	if s.emailDisabled {
		return s.convertGuestWithoutEmail(ctx, user, email, password, firstName, lastName)
	}
	if existing, lookupErr := s.userRepo.GetByEmail(ctx, email); lookupErr == nil && existing.ID != guestID && existing.IsVerified {
		return nil, &api.ConflictError{Message: "email is not available"}
	}

	hash, err := s.passwordService.Hash(password)
	if err != nil {
		return nil, fmt.Errorf("hash password: %w", err)
	}

	rawToken, tokenHash, expiresAt, err := newEmailVerificationToken()
	if err != nil {
		return nil, err
	}
	claim := &models.EmailClaim{ID: uuid.New(), Email: email, PasswordHash: hash, FirstName: firstName, LastName: lastName, GuestID: &guestID}
	if err := s.authRepo.CreateEmailClaim(ctx, claim, tokenHash, expiresAt); err != nil {
		return nil, fmt.Errorf("create guest verification: %w", err)
	}
	if err := sendVerificationEmail(s.mailService, email, rawToken, s.frontendURL, emailLanguage(user.Language, requestLanguage)); err != nil {
		return nil, fmt.Errorf("send guest verification email: %w", err)
	}
	if err := s.jwtService.RevokeUserSessions(user.ID); err != nil {
		return nil, fmt.Errorf("revoke guest sessions: %w", err)
	}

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
	if err != nil {
		return nil, fmt.Errorf("upgrade guest: %w", err)
	}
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
	adj := guestAdjectives[secureIndex(len(guestAdjectives))]
	noun := guestNouns[secureIndex(len(guestNouns))]
	return fmt.Sprintf("%s %s", adj, noun)
}

// isGeneratedGuestName reports whether a guest still has the name it was
// made with: "<adjective> <noun>", with the last name "Guest" on a guest
// made before 2026-12-12.
func isGeneratedGuestName(first, last string) bool {
	if last == "Guest" {
		return true
	}
	adjective, noun, ok := strings.Cut(first, " ")
	return last == "" && ok && slices.Contains(guestAdjectives, adjective) && slices.Contains(guestNouns, noun)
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
