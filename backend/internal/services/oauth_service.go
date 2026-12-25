package services

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	oauthclient "github.com/mitlist-app/mitlist/internal/services/oauth"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

// OAuthService handles OAuth login flows.
type OAuthService struct {
	userRepo     repositories.UserRepo
	authRepo     repositories.AuthRepo
	jwtService   JWTService
	googleClient *oauthclient.GoogleClient
	appleClient  *oauthclient.AppleClient
	// signup decides whether a first sign-in may create an account; nil is
	// open.
	signup *SignupPolicy
	hub    *sse.Hub
}

// SetHub enables telling a guest's housemates the name and picture they save
// their account under.
func (s *OAuthService) SetHub(hub *sse.Hub) { s.hub = hub }

// SetSignupPolicy sets who may create an account by a first sign-in.
func (s *OAuthService) SetSignupPolicy(p *SignupPolicy) { s.signup = p }

// NewOAuthService creates a new OAuthService.
func NewOAuthService(
	userRepo repositories.UserRepo,
	authRepo repositories.AuthRepo,
	jwtService JWTService,
	googleClient *oauthclient.GoogleClient,
	appleClient *oauthclient.AppleClient,
) *OAuthService {
	return &OAuthService{
		userRepo:     userRepo,
		authRepo:     authRepo,
		jwtService:   jwtService,
		googleClient: googleClient,
		appleClient:  appleClient,
	}
}

// providerIdentity is what a provider vouches for once its code has been
// exchanged: a stable id, a verified address, and whatever name it shares.
// A guest link carries it from the provider callback to the app, which
// finishes the link with the guest's own session.
type providerIdentity struct {
	Provider       string `json:"provider"`
	ProviderUserID string `json:"provider_user_id"`
	Email          string `json:"email"`
	FirstName      string `json:"first_name,omitempty"`
	LastName       string `json:"last_name,omitempty"`
	AvatarURL      string `json:"avatar_url,omitempty"`
}

// googleProfile exchanges the code and returns Google's verified identity
// without touching the user table.
func (s *OAuthService) googleProfile(code, redirectURI string, pkceVerifier ...string) (*providerIdentity, error) {
	if redirectURI != "" {
		if !s.googleClient.AllowRedirect(redirectURI) {
			return nil, &api.ValidationError{Field: "redirect_uri", Message: "redirect URI not allowed"}
		}
	}

	token, err := s.googleClient.ExchangeCode(code, pkceVerifier...)
	if err != nil {
		return nil, fmt.Errorf("exchange code: %w", err)
	}

	googleUser, err := s.googleClient.GetUserInfo(token)
	if err != nil {
		return nil, fmt.Errorf("get user info: %w", err)
	}

	if !googleUser.VerifiedEmail {
		return nil, &api.ValidationError{Field: "email", Message: "provider email is not verified"}
	}
	return &providerIdentity{
		Provider:       "google",
		ProviderUserID: googleUser.ID,
		Email:          googleUser.Email,
		FirstName:      googleUser.GivenName,
		LastName:       googleUser.FamilyName,
		AvatarURL:      googleUser.Picture,
	}, nil
}

// GoogleIdentity validates the redirect URI, exchanges the code, fetches user
// info, and creates or links the user.
func (s *OAuthService) GoogleIdentity(ctx context.Context, code, redirectURI string, pkceVerifier ...string) (*models.User, error) {
	id, err := s.googleProfile(code, redirectURI, pkceVerifier...)
	if err != nil {
		return nil, err
	}
	return s.processOAuthUser(ctx, id.Provider, id.ProviderUserID, id.Email, id.FirstName, id.LastName, id.AvatarURL)
}

// GoogleLinkHandoff verifies the Google account the guest [guestID] chose
// and returns the handoff the guest's app completes the link with.
func (s *OAuthService) GoogleLinkHandoff(ctx context.Context, guestID uuid.UUID, code, redirectURI string, pkceVerifier ...string) (string, error) {
	id, err := s.googleProfile(code, redirectURI, pkceVerifier...)
	if err != nil {
		return "", err
	}
	return s.createLinkHandoff(ctx, guestID, id)
}

func (s *OAuthService) GoogleLogin(ctx context.Context, code, redirectURI string, pkceVerifier ...string) (*models.User, string, string, error) {
	user, err := s.GoogleIdentity(ctx, code, redirectURI, pkceVerifier...)
	if err != nil {
		return nil, "", "", err
	}
	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), nil)
	return user, access, refresh, err
}

// appleProfile exchanges the code, validates the identity token and returns
// Apple's verified identity without touching the user table.
func (s *OAuthService) appleProfile(code, redirectURI, idToken string, pkceVerifier ...string) (*providerIdentity, error) {
	if redirectURI != "" {
		if !s.appleClient.AllowRedirect(redirectURI) {
			return nil, &api.ValidationError{Field: "redirect_uri", Message: "redirect URI not allowed"}
		}
	}

	token, err := s.appleClient.ExchangeCode(code, pkceVerifier...)
	if err != nil {
		return nil, fmt.Errorf("exchange code: %w", err)
	}

	if idToken == "" && token != nil {
		if rawIDToken, ok := token.Extra("id_token").(string); ok {
			idToken = rawIDToken
		}
	}
	if idToken == "" {
		return nil, &api.ValidationError{Field: "id_token", Message: "identity token is required"}
	}

	appleUser, err := s.appleClient.ValidateIdentityToken(idToken)
	if err != nil {
		return nil, fmt.Errorf("validate identity token: %w", err)
	}
	if !appleUser.EmailVerified {
		return nil, &api.ValidationError{Field: "email", Message: "provider email is not verified"}
	}
	return &providerIdentity{
		Provider:       "apple",
		ProviderUserID: appleUser.ID,
		Email:          appleUser.Email,
		FirstName:      appleUser.GivenName,
		LastName:       appleUser.FamilyName,
	}, nil
}

// AppleIdentity validates the redirect URI, exchanges the code, validates the
// identity token, and creates or links the user.
func (s *OAuthService) AppleIdentity(ctx context.Context, code, redirectURI, idToken string, pkceVerifier ...string) (*models.User, error) {
	id, err := s.appleProfile(code, redirectURI, idToken, pkceVerifier...)
	if err != nil {
		return nil, err
	}
	return s.processOAuthUser(ctx, id.Provider, id.ProviderUserID, id.Email, id.FirstName, id.LastName, id.AvatarURL)
}

// AppleLinkHandoff verifies the Apple account the guest [guestID] chose and
// returns the handoff the guest's app completes the link with.
func (s *OAuthService) AppleLinkHandoff(ctx context.Context, guestID uuid.UUID, code, redirectURI, idToken string, pkceVerifier ...string) (string, error) {
	id, err := s.appleProfile(code, redirectURI, idToken, pkceVerifier...)
	if err != nil {
		return "", err
	}
	return s.createLinkHandoff(ctx, guestID, id)
}

// linkGuest upgrades a guest in place: the provider's verified address and
// identity go onto the guest's own row, so every list, expense and household
// membership the guest built up stays theirs. Nothing is merged — a provider
// identity or address that already belongs to another account is refused,
// because silently joining two accounts is how people lose data.
func (s *OAuthService) linkGuest(ctx context.Context, guestID uuid.UUID, id *providerIdentity) (*models.User, error) {
	guest, err := s.userRepo.GetByID(ctx, guestID)
	if err != nil {
		return nil, refusal(err, &api.NotFoundError{Resource: "guest user", ID: guestID.String()})
	}
	if !guest.IsGuest {
		return nil, &api.ValidationError{Field: "user", Message: "user is not a guest"}
	}
	if !guest.IsActive {
		return nil, &api.ValidationError{Message: "guest account is locked; refresh the app session to reactivate it"}
	}

	if _, err := s.authRepo.GetOAuthByProviderID(ctx, id.Provider, id.ProviderUserID); err == nil {
		return nil, &api.ConflictError{Message: "that " + id.Provider + " account already signs in to another mitlist account"}
	} else if !isNotFound(err) {
		return nil, fmt.Errorf("get oauth account: %w", err)
	}

	email := validation.NormalizeEmail(id.Email)
	if email == "" {
		return nil, &api.ValidationError{Field: "email", Message: "provider did not share an email address"}
	}
	if existing, err := s.userRepo.GetByEmail(ctx, email); err == nil && existing.ID != guestID {
		return nil, &api.ConflictError{Message: "email is not available"}
	} else if err != nil && !isNotFound(err) {
		return nil, fmt.Errorf("get user by email: %w", err)
	}

	guest.Email = email
	// A guest keeps a name they typed themselves; the generated one gives way
	// to what the provider knows.
	if models.IsPlaceholderGuestName(guest.FirstName, guest.LastName) && (id.FirstName != "" || id.LastName != "") {
		guest.FirstName = id.FirstName
		guest.LastName = id.LastName
	}
	if guest.AvatarURL == nil && id.AvatarURL != "" {
		avatar := id.AvatarURL
		guest.AvatarURL = &avatar
	}
	guest.IsGuest = false
	guest.IsVerified = true

	if err := s.userRepo.Update(ctx, guest); err != nil {
		return nil, fmt.Errorf("upgrade guest: %w", err)
	}
	publishMemberUpdated(ctx, s.hub, s.userRepo, guest.ID, nil)
	if err := s.authRepo.CreateOAuthAccount(ctx, &models.OAuthAccount{
		UserID:         guest.ID,
		Provider:       id.Provider,
		ProviderUserID: id.ProviderUserID,
	}); err != nil {
		return nil, fmt.Errorf("link oauth account: %w", err)
	}
	// The guest-scoped sessions must not outlive the guest. The handoff that
	// follows issues the account its first real pair.
	if err := s.jwtService.RevokeUserSessions(guest.ID); err != nil {
		return nil, fmt.Errorf("revoke guest sessions: %w", err)
	}
	return guest, nil
}

// linkTokenDigest keys link tokens apart from handoff codes in the shared
// table, so a link token can never be cashed in at the handoff exchange.
func linkTokenDigest(code string) string {
	digest := sha256.Sum256([]byte("link:" + code))
	return hex.EncodeToString(digest[:])
}

// CreateLinkToken mints the one-time token a guest carries into the provider
// round-trip, so the callback can tell whose account to upgrade.
func (s *OAuthService) CreateLinkToken(ctx context.Context, guestID uuid.UUID) (string, error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", err
	}
	code := base64.RawURLEncoding.EncodeToString(raw)
	if err := s.authRepo.CreateOAuthHandoff(ctx, linkTokenDigest(code), guestID, time.Now().UTC().Add(10*time.Minute)); err != nil {
		return "", err
	}
	return code, nil
}

// linkHandoffDigest keys link handoffs apart from sign-in handoffs and link
// tokens, so a link handoff can only be completed with the guest's session.
func linkHandoffDigest(code string) string {
	digest := sha256.Sum256([]byte("link-handoff:" + code))
	return hex.EncodeToString(digest[:])
}

// createLinkHandoff parks a verified provider identity for the guest
// [guestID]. Nothing changes on the guest's account yet: the browser that
// finished the provider round-trip may not be the guest's, since anyone can
// open a link URL. The handoff carries the identity, and the stored digest
// of the whole handoff proves the server issued it.
func (s *OAuthService) createLinkHandoff(ctx context.Context, guestID uuid.UUID, id *providerIdentity) (string, error) {
	payload, err := json.Marshal(id)
	if err != nil {
		return "", err
	}
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", err
	}
	code := base64.RawURLEncoding.EncodeToString(payload) + "." + base64.RawURLEncoding.EncodeToString(raw)
	if err := s.authRepo.CreateOAuthHandoff(ctx, linkHandoffDigest(code), guestID, time.Now().UTC().Add(2*time.Minute)); err != nil {
		return "", err
	}
	return code, nil
}

// CompleteGuestLink finishes a link for the signed-in guest [callerID]: the
// handoff must have been issued for that same guest, so a link URL opened by
// anyone else never attaches their provider account to the guest.
func (s *OAuthService) CompleteGuestLink(ctx context.Context, callerID uuid.UUID, code string) (*models.User, string, string, error) {
	invalid := &api.ValidationError{Message: "invalid or expired link request"}
	guestID, err := s.authRepo.ConsumeOAuthHandoff(ctx, linkHandoffDigest(code))
	if err != nil || guestID != callerID {
		return nil, "", "", invalid
	}
	encoded, _, _ := strings.Cut(code, ".")
	payload, err := base64.RawURLEncoding.DecodeString(encoded)
	if err != nil {
		return nil, "", "", invalid
	}
	var id providerIdentity
	if err := json.Unmarshal(payload, &id); err != nil {
		return nil, "", "", invalid
	}
	user, err := s.linkGuest(ctx, guestID, &id)
	if err != nil {
		return nil, "", "", err
	}
	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), nil)
	return user, access, refresh, err
}

// ConsumeLinkToken returns the guest a link token was minted for, once.
func (s *OAuthService) ConsumeLinkToken(ctx context.Context, code string) (uuid.UUID, error) {
	guestID, err := s.authRepo.ConsumeOAuthHandoff(ctx, linkTokenDigest(code))
	if err != nil {
		return uuid.Nil, refusal(err, &api.ValidationError{Message: "invalid or expired link request"})
	}
	return guestID, nil
}

func (s *OAuthService) AppleLogin(ctx context.Context, code, redirectURI, idToken string, pkceVerifier ...string) (*models.User, string, string, error) {
	user, err := s.AppleIdentity(ctx, code, redirectURI, idToken, pkceVerifier...)
	if err != nil {
		return nil, "", "", err
	}
	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), nil)
	return user, access, refresh, err
}

func (s *OAuthService) processOAuthUser(
	ctx context.Context,
	provider, providerUserID, email, firstName, lastName, avatarURL string,
) (*models.User, error) {
	// Try existing OAuth link.
	oauthAccount, err := s.authRepo.GetOAuthByProviderID(ctx, provider, providerUserID)
	if err == nil {
		user, err := s.userRepo.GetByID(ctx, oauthAccount.UserID)
		if err != nil {
			return nil, fmt.Errorf("get linked user: %w", err)
		}
		return user, nil
	}
	if !isNotFound(err) {
		return nil, fmt.Errorf("get oauth account: %w", err)
	}

	// Try to find user by email.
	var user *models.User
	createdUser := false
	if email != "" {
		email = validation.NormalizeEmail(email)
		user, err = s.userRepo.GetByEmail(ctx, email)
		if err != nil && !isNotFound(err) {
			return nil, fmt.Errorf("get user by email: %w", err)
		}
		if err != nil {
			user = nil
		}
	}
	if user != nil {
		// The provider has proven the address. Joining its identity to an
		// existing account is only safe when that account proved the same
		// address too; otherwise whoever typed the address first (a pending
		// registration, a guest mid-conversion, or a password account made on
		// a server with no email provider) would be handed the provider's
		// sign-in and everything its owner then puts in the account.
		proven, err := s.emailProven(ctx, user)
		if err != nil {
			return nil, err
		}
		if !proven {
			return nil, &api.ConflictError{Message: "an account with this email already exists but its address was never confirmed; sign in with its email and password instead"}
		}
	}

	if user == nil {
		if err := s.signup.Allow(ctx, signupInviteFrom(ctx)); err != nil {
			return nil, err
		}
		user = &models.User{
			ID:         uuid.New(),
			Email:      email,
			FirstName:  firstName,
			LastName:   lastName,
			IsActive:   true,
			IsVerified: true,
			// The tips series is opt-out; every email carries the way out.
			TipsEmailsEnabled: true,
		}
		if avatarURL != "" {
			user.AvatarURL = &avatarURL
		}
		if err := s.userRepo.Create(ctx, user); err != nil {
			return nil, fmt.Errorf("create user: %w", err)
		}
		createdUser = true
	}

	// Link OAuth account.
	account := &models.OAuthAccount{
		UserID:         user.ID,
		Provider:       provider,
		ProviderUserID: providerUserID,
	}
	// Provider bearer tokens are intentionally not persisted. mitlist uses the
	// provider only to establish identity and has no post-login provider API use.
	if err := s.authRepo.CreateOAuthAccount(ctx, account); err != nil {
		if createdUser {
			_, _ = s.userRepo.SoftDelete(ctx, user.ID)
		}
		return nil, fmt.Errorf("link oauth account: %w", err)
	}
	return user, nil
}

// emailProven reports whether an account's address was shown to belong to
// its owner: verified by an emailed code or by a provider, and not merely
// claimed at a sign-up that had no way to send a code.
func (s *OAuthService) emailProven(ctx context.Context, user *models.User) (bool, error) {
	if !user.IsVerified || user.IsGuest {
		return false, nil
	}
	unproven, err := s.authRepo.IsEmailUnproven(ctx, user.ID)
	if err != nil {
		return false, fmt.Errorf("check email proof: %w", err)
	}
	return !unproven, nil
}

func (s *OAuthService) CreateHandoff(ctx context.Context, userID uuid.UUID) (string, error) {
	raw := make([]byte, 32)
	if _, err := rand.Read(raw); err != nil {
		return "", err
	}
	code := base64.RawURLEncoding.EncodeToString(raw)
	digest := sha256.Sum256([]byte(code))
	if err := s.authRepo.CreateOAuthHandoff(ctx, hex.EncodeToString(digest[:]), userID, time.Now().UTC().Add(2*time.Minute)); err != nil {
		return "", err
	}
	return code, nil
}

func (s *OAuthService) ExchangeHandoff(ctx context.Context, code string) (*models.User, string, string, error) {
	digest := sha256.Sum256([]byte(code))
	userID, err := s.authRepo.ConsumeOAuthHandoff(ctx, hex.EncodeToString(digest[:]))
	if err != nil {
		return nil, "", "", refusal(err, &api.ValidationError{Message: "invalid or expired oauth handoff"})
	}
	user, err := s.userRepo.GetByID(ctx, userID)
	if err != nil || !user.IsActive || !user.IsVerified {
		return nil, "", "", api.ErrUnauthorized
	}
	access, refresh, err := s.jwtService.GenerateTokenPair(user.ID.String(), nil)
	return user, access, refresh, err
}
