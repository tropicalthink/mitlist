package services

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/safego"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/validation"
)

const (
	IntegrationTokenPrefix = "ml_int_"
	IntegrationScopeRead   = "read"
	IntegrationScopeWrite  = "write"

	CredentialKindIntegration = repositories.CredentialKindIntegration
	CredentialKindWidget      = repositories.CredentialKindWidget

	// WidgetCredentialLifetime bounds a widget credential the app stopped
	// renewing (uninstalled, or signed out while offline). The app renews it
	// long before this while it is in use.
	WidgetCredentialLifetime = 90 * 24 * time.Hour

	widgetCredentialName      = "Home screen widgets"
	maxWidgetCredentialGroups = 100
	minWidgetDeviceIDLength   = 8
	maxWidgetDeviceIDLength   = 128
)

// widgetCredentialScopes is what a home screen widget needs: read its
// snapshot and register its WidgetKit push token (widget:write covers
// both), tick list items, add items and complete chores. The middleware
// narrows widget credentials further to exactly those routes.
var widgetCredentialScopes = []string{"widget:write", "lists:write", "chores:write"}

var integrationDomainScopes = map[string]struct{}{
	"lists:read": {}, "lists:write": {}, "chores:read": {}, "chores:write": {},
	"calendar:read": {}, "recipes:read": {}, "recipes:write": {},
	"finance:read": {}, "finance:write": {}, "pinwall:read": {}, "pinwall:write": {},
	"notifications:read": {}, "notifications:write": {}, "groceries:read": {}, "groceries:write": {},
	"activity:read": {}, "attachments:read": {}, "attachments:write": {},
	"groups:read": {}, "groups:write": {},
}

var integrationScopeDomains = map[string]struct{}{
	"lists": {}, "chores": {}, "calendar": {}, "recipes": {}, "finance": {},
	"pinwall": {}, "notifications": {}, "groceries": {}, "activity": {},
	"attachments": {}, "groups": {},
}

// CredentialIdentity is the authorization data carried by an integration
// bearer token. It deliberately does not contain the raw token.
type CredentialIdentity struct {
	CredentialID uuid.UUID
	UserID       uuid.UUID
	Kind         string
	GroupIDs     []uuid.UUID
	Scopes       []string
}

type IntegrationCredentialService struct {
	repo   repositories.IntegrationCredentialRepo
	groups repositories.GroupRepo
}

func NewIntegrationCredentialService(repo repositories.IntegrationCredentialRepo, groups repositories.GroupRepo) *IntegrationCredentialService {
	return &IntegrationCredentialService{repo: repo, groups: groups}
}

type CreateIntegrationCredentialInput struct {
	Name     string
	GroupIDs []uuid.UUID
	Scopes   []string
}

// Create issues a random 256-bit secret. Only its SHA-256 digest is persisted,
// and the returned raw token must be shown to the caller exactly once.
func (s *IntegrationCredentialService) Create(ctx context.Context, userID uuid.UUID, input CreateIntegrationCredentialInput) (*models.IntegrationCredential, string, error) {
	name := strings.TrimSpace(input.Name)
	if err := validation.RequiredString(name, "name"); err != nil {
		return nil, "", &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if err := validation.MaxLength(name, 100, "name"); err != nil {
		return nil, "", &api.ValidationError{Field: "name", Message: err.Error()}
	}
	if len(input.GroupIDs) == 0 {
		return nil, "", &api.ValidationError{Field: "group_ids", Message: "at least one group is required"}
	}
	groupIDs, err := uniqueUUIDs(input.GroupIDs)
	if err != nil {
		return nil, "", &api.ValidationError{Field: "group_ids", Message: err.Error()}
	}
	for _, groupID := range groupIDs {
		membership, membershipErr := s.groups.GetMembership(ctx, groupID, userID)
		if membershipErr != nil || membership == nil || (membership.Role != "admin" && membership.Role != "member") {
			return nil, "", &api.PermissionDeniedError{Message: "you must belong to every selected group"}
		}
	}

	scopes, err := normalizeIntegrationScopes(input.Scopes)
	if err != nil {
		return nil, "", &api.ValidationError{Field: "scopes", Message: err.Error()}
	}
	rawSecret, err := randomIntegrationSecret()
	if err != nil {
		return nil, "", err
	}
	rawToken := IntegrationTokenPrefix + rawSecret

	credential := &models.IntegrationCredential{
		UserID: userID, Name: name, TokenPrefix: tokenDisplayPrefix(rawToken),
		GroupIDs: groupIDs, Scopes: scopes, CreatedAt: time.Now().UTC(),
	}
	if err := s.repo.Create(ctx, credential, HashIntegrationToken(rawToken)); err != nil {
		return nil, "", err
	}
	return credential, rawToken, nil
}

func (s *IntegrationCredentialService) List(ctx context.Context, userID uuid.UUID) ([]models.IntegrationCredential, error) {
	return s.repo.ListByUser(ctx, userID)
}

func (s *IntegrationCredentialService) Revoke(ctx context.Context, userID, id uuid.UUID) error {
	err := s.repo.Revoke(ctx, userID, id)
	if errors.Is(err, repositories.ErrIntegrationCredentialNotFound) {
		return &api.NotFoundError{Resource: "integration credential", ID: id.String()}
	}
	return err
}

// Authenticate hashes a presented token and looks up only active rows. Last
// use metadata is best effort and never turns a valid request into a failure.
func (s *IntegrationCredentialService) Authenticate(ctx context.Context, rawToken, ip, userAgent string) (*CredentialIdentity, error) {
	if !strings.HasPrefix(rawToken, IntegrationTokenPrefix) || len(rawToken) <= len(IntegrationTokenPrefix) {
		return nil, repositories.ErrIntegrationCredentialNotFound
	}
	credential, err := s.repo.GetActiveByHash(ctx, HashIntegrationToken(rawToken))
	if err != nil {
		return nil, err
	}
	// When it was last used is written beside the request, which needs
	// nothing of it; if that fails the next request does it.
	touch, cancel := context.WithTimeout(trip.Unhurried(trip.Alone(ctx)), 5*time.Second)
	safego.Go("note credential use", func() {
		defer cancel()
		_ = s.repo.TouchLastUsed(touch, credential.ID, ip, userAgent)
	})
	return &CredentialIdentity{CredentialID: credential.ID, UserID: credential.UserID, Kind: credential.Kind,
		GroupIDs: append([]uuid.UUID(nil), credential.GroupIDs...), Scopes: append([]string(nil), credential.Scopes...)}, nil
}

// IssueWidgetCredential gives one device's home screen widgets a credential
// of their own, replacing any the device held before. It covers every
// household the user currently belongs to, so the app re-issues it when that
// set changes. The raw token is returned once; only its digest is stored.
func (s *IntegrationCredentialService) IssueWidgetCredential(ctx context.Context, userID uuid.UUID, deviceID string) (*models.IntegrationCredential, string, error) {
	deviceID, err := normalizeWidgetDeviceID(deviceID)
	if err != nil {
		return nil, "", err
	}
	groups, err := s.groups.ListGroupsByUser(ctx, userID, maxWidgetCredentialGroups, 0)
	if err != nil {
		return nil, "", err
	}
	groupIDs := make([]uuid.UUID, 0, len(groups))
	for _, group := range groups {
		groupIDs = append(groupIDs, group.ID)
	}
	rawSecret, err := randomIntegrationSecret()
	if err != nil {
		return nil, "", err
	}
	rawToken := IntegrationTokenPrefix + rawSecret
	expiresAt := time.Now().UTC().Add(WidgetCredentialLifetime)
	credential := &models.IntegrationCredential{
		UserID: userID, Name: widgetCredentialName, Kind: CredentialKindWidget,
		TokenPrefix: tokenDisplayPrefix(rawToken), GroupIDs: groupIDs,
		Scopes: append([]string(nil), widgetCredentialScopes...), DeviceID: deviceID, ExpiresAt: &expiresAt,
	}
	if err := s.repo.ReplaceWidgetCredential(ctx, credential, HashIntegrationToken(rawToken)); err != nil {
		return nil, "", err
	}
	return credential, rawToken, nil
}

// RevokeWidgetCredential ends the widget credential of one device, for
// example when the app signs out. A device without one is not an error.
func (s *IntegrationCredentialService) RevokeWidgetCredential(ctx context.Context, userID uuid.UUID, deviceID string) error {
	deviceID, err := normalizeWidgetDeviceID(deviceID)
	if err != nil {
		return err
	}
	return s.repo.RevokeWidgetCredential(ctx, userID, deviceID)
}

// normalizeWidgetDeviceID accepts the app's install id: an opaque string of
// letters, digits and "-_.:", long enough not to collide by accident.
func normalizeWidgetDeviceID(deviceID string) (string, error) {
	deviceID = strings.TrimSpace(deviceID)
	if len(deviceID) < minWidgetDeviceIDLength || len(deviceID) > maxWidgetDeviceIDLength {
		return "", &api.ValidationError{Field: "device_id", Message: "device_id must be 8 to 128 characters"}
	}
	for _, r := range deviceID {
		isAlnum := (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9')
		if !isAlnum && r != '-' && r != '_' && r != '.' && r != ':' {
			return "", &api.ValidationError{Field: "device_id", Message: "device_id contains unsupported characters"}
		}
	}
	return deviceID, nil
}

func (s *IntegrationCredentialService) Validate(ctx context.Context, rawToken, ip, userAgent string) (*CredentialIdentity, error) {
	return s.Authenticate(ctx, rawToken, ip, userAgent)
}

func HashIntegrationToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

func randomIntegrationSecret() (string, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

func tokenDisplayPrefix(token string) string {
	const visible = 12
	if len(token) <= visible {
		return token
	}
	return token[:visible]
}

func uniqueUUIDs(ids []uuid.UUID) ([]uuid.UUID, error) {
	seen := make(map[uuid.UUID]struct{}, len(ids))
	out := make([]uuid.UUID, 0, len(ids))
	for _, id := range ids {
		if id == uuid.Nil {
			return nil, errors.New("group_ids contains an invalid UUID")
		}
		if _, ok := seen[id]; ok {
			continue
		}
		seen[id] = struct{}{}
		out = append(out, id)
	}
	return out, nil
}

func normalizeIntegrationScopes(scopes []string) ([]string, error) {
	if len(scopes) == 0 {
		return []string{IntegrationScopeRead}, nil
	}
	seen := make(map[string]struct{}, len(scopes))
	out := make([]string, 0, len(scopes))
	for _, scope := range scopes {
		scope = strings.ToLower(strings.TrimSpace(scope))
		if scope != IntegrationScopeRead && scope != IntegrationScopeWrite && scope != "*" {
			if _, ok := integrationDomainScopes[scope]; !ok {
				parts := strings.Split(scope, ":")
				if len(parts) == 2 && parts[1] == "*" {
					if _, domainOK := integrationScopeDomains[parts[0]]; domainOK {
						seen[scope] = struct{}{}
						out = append(out, scope)
						continue
					}
				}
				return nil, errors.New("unsupported integration scope")
			}
		}
		if _, ok := seen[scope]; ok {
			continue
		}
		seen[scope] = struct{}{}
		out = append(out, scope)
	}
	return out, nil
}
