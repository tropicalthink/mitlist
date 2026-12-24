package middleware

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"

	"github.com/getsentry/sentry-go"
	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/api"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	jwtservice "github.com/mitlist-app/mitlist/internal/services/jwt"
	"github.com/mitlist-app/mitlist/internal/trip"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type integrationCredentialContextKey struct{}

// IntegrationCredentialFromContext returns the integration authorization
// identity, if this request was authenticated with a scoped bearer token.
func IntegrationCredentialFromContext(ctx context.Context) (*services.CredentialIdentity, bool) {
	identity, ok := ctx.Value(integrationCredentialContextKey{}).(*services.CredentialIdentity)
	return identity, ok
}

func WithIntegrationCredential(ctx context.Context, identity *services.CredentialIdentity) context.Context {
	return context.WithValue(ctx, integrationCredentialContextKey{}, identity)
}

// HasScope reports whether the current integration credential grants scope.
// Interactive JWT sessions always have full application permissions.
func HasScope(ctx context.Context, scope string) bool {
	identity, ok := IntegrationCredentialFromContext(ctx)
	if !ok {
		return true
	}
	for _, granted := range identity.Scopes {
		if granted == "write" && strings.HasSuffix(scope, ":read") {
			return true
		}
		if granted == scope || granted == "*" || granted == "read" || granted == "write" {
			if granted == "read" || granted == "write" {
				if strings.HasSuffix(scope, ":"+granted) {
					return true
				}
				if scope == granted {
					return true
				}
			}
			return true
		}
		if strings.HasSuffix(scope, ":read") && granted == strings.TrimSuffix(scope, ":read")+":*" {
			return true
		}
		if strings.HasSuffix(scope, ":write") && granted == strings.TrimSuffix(scope, ":write")+":*" {
			return true
		}
	}
	return false
}

// AllowsGroup reports whether an integration credential is scoped to groupID.
// Interactive JWT sessions are not group-scoped here; feature services still
// perform their normal membership checks.
func AllowsGroup(ctx context.Context, groupID uuid.UUID) bool {
	identity, ok := IntegrationCredentialFromContext(ctx)
	if !ok {
		return true
	}
	for _, allowed := range identity.GroupIDs {
		if allowed == groupID {
			return true
		}
	}
	return false
}

// CredentialAllowsGroup is the explicit-name alias used by handlers that
// need to authorize a group before calling a feature service.
func CredentialAllowsGroup(ctx context.Context, groupID uuid.UUID) bool {
	return AllowsGroup(ctx, groupID)
}

func CredentialHasScope(ctx context.Context, scope string) bool {
	return HasScope(ctx, scope)
}

// IsIntegrationCredential reports whether authentication came from a managed
// integration token rather than a browser/mobile session.
func IsIntegrationCredential(ctx context.Context) bool {
	_, ok := IntegrationCredentialFromContext(ctx)
	return ok
}

// Auth validates the access token from either an "access_token" cookie or the
// Authorization header. On success it injects the user ID into the request
// context so downstream handlers can identify the caller.
func Auth(jwt *jwtservice.Service, userSvc *services.UserService) func(next http.Handler) http.Handler {
	return AuthWithCredentials(jwt, userSvc, nil)
}

// AuthWithCredentials accepts normal JWT sessions and, when credentialSvc is
// configured, scoped integration bearer tokens. The latter can never access
// credential-management endpoints and must have read/write scope matching the
// HTTP method.
func AuthWithCredentials(jwt *jwtservice.Service, userSvc *services.UserService, credentialSvc *services.IntegrationCredentialService) func(next http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			token := ExtractToken(r)
			if token == "" {
				api.WriteError(w, fmt.Errorf("sign in required: %w", api.ErrUnauthorized))
				return
			}
			if credentialSvc != nil && strings.HasPrefix(token, services.IntegrationTokenPrefix) {
				if strings.Contains(r.URL.Path, "/auth/integration-credentials") {
					api.WriteError(w, fmt.Errorf("integration credentials require an interactive session: %w", api.ErrPermissionDenied))
					return
				}
				identity, credentialErr := credentialSvc.Authenticate(r.Context(), token, ExtractIP(r), r.UserAgent())
				if credentialErr != nil && !errors.Is(credentialErr, repositories.ErrIntegrationCredentialNotFound) {
					// The database could not say: a 401 would have the
					// widgets tell the person to sign in again.
					api.WriteError(w, fmt.Errorf("check integration credential: %w", credentialErr))
					return
				}
				if credentialErr != nil {
					api.WriteError(w, fmt.Errorf("invalid integration credential: %w", api.ErrUnauthorized))
					return
				}
				if identity.Kind == services.CredentialKindWidget && !widgetCredentialAllowsRoute(r.Method, r.URL.Path) {
					api.WriteError(w, fmt.Errorf("widget credentials only reach widget actions: %w", api.ErrPermissionDenied))
					return
				}
				requiredScope := services.IntegrationScopeRead
				if r.Method != http.MethodGet && r.Method != http.MethodHead && r.Method != http.MethodOptions {
					requiredScope = services.IntegrationScopeWrite
				}
				domain := integrationDomain(r.URL.Path)
				if !hasCredentialScope(identity, domain, requiredScope) {
					api.WriteError(w, fmt.Errorf("integration credential lacks %s scope: %w", credentialScopeName(domain, requiredScope), api.ErrPermissionDenied))
					return
				}
				groupID, hasGroup := integrationGroupID(r)
				if requiresIntegrationGroup(domain) && !hasGroup {
					api.WriteError(w, fmt.Errorf("integration requests must include group_id or X-Mitlist-Group-ID: %w", api.ErrPermissionDenied))
					return
				}
				if hasGroup && !identityAllowsGroup(identity, groupID) {
					api.WriteError(w, fmt.Errorf("integration credential is not scoped to this group: %w", api.ErrPermissionDenied))
					return
				}
				userID := identity.UserID
				user, userErr := userSvc.GetMe(r.Context(), userID)
				if userErr != nil && api.Unavailable(userErr) {
					api.WriteError(w, fmt.Errorf("check integration credential: %w", userErr))
					return
				}
				if userErr != nil {
					api.WriteError(w, fmt.Errorf("%s: %w", userErr.Error(), api.ErrUnauthorized))
					return
				}
				ctx := WithIntegrationCredential(r.Context(), identity)
				// The credential's households are the only ones its user
				// counts as a member of for this request.
				ctx = repositories.WithGroupScope(ctx, identity.GroupIDs)
				ctx = WithUserID(ctx, userID.String())
				ctx = api.WithUser(ctx, user)
				next.ServeHTTP(w, r.WithContext(ctx))
				return
			}

			claims, err := jwt.ValidateAccessTokenClaims(token)
			if err != nil {
				msg := "session expired or invalid"
				if errors.Is(err, jwtservice.ErrRevokedToken) {
					msg = "session revoked"
				}
				api.WriteError(w, fmt.Errorf("%s: %w", msg, api.ErrUnauthorized))
				return
			}

			userID, err := uuid.Parse(claims.Subject)
			if err != nil {
				api.WriteError(w, fmt.Errorf("invalid session: %w", api.ErrUnauthorized))
				return
			}
			issuedAt, err := claims.RevocationTime()
			if err != nil {
				api.WriteError(w, fmt.Errorf("invalid session: %w", api.ErrUnauthorized))
				return
			}

			asked := askSession(r.Context(), userID, func(ctx context.Context) (*models.User, error) {
				return userSvc.GetMeForAccessToken(ctx, userID, claims.ID, issuedAt)
			})
			ahead := trip.Travels(r.Context()) && (readsAhead(r) || claimsKey(r))
			if !ahead {
				if err := asked.stands(r.Context()); err != nil {
					refuseSession(w, err)
					return
				}
			}

			ctx := WithUserID(r.Context(), claims.Subject)

			// Attribute Sentry events (panics, captured errors) for this request
			// to the authenticated user. This middleware runs inside sentryhttp,
			// so the request hub is present on the context.
			if hub := sentry.GetHubFromContext(ctx); hub != nil {
				hub.Scope().SetUser(sentry.User{ID: claims.Subject})
			}
			// Carry user_id on the request logger so downstream error logs — and
			// thus the Sentry bridge — can attribute issues to the user.
			ctx = logger.ToContext(ctx, logger.FromContext(ctx).WithField("user_id", claims.Subject))

			if ahead {
				serveAhead(next, w, r.WithContext(ctx), asked, refuseSession)
				return
			}
			next.ServeHTTP(w, r.WithContext(api.WithUser(ctx, asked.user)))
		})
	}
}

// refuseSession answers a request whose session does not stand.
func refuseSession(w http.ResponseWriter, err error) {
	if errors.Is(err, services.ErrAccessRevoked) {
		api.WriteError(w, fmt.Errorf("session revoked: %w", api.ErrUnauthorized))
		return
	}
	var refused *api.ValidationError
	if errors.As(err, &refused) {
		// Preserve the original message (e.g., "account is not
		// active") while still returning an unauthorized code.
		api.WriteError(w, fmt.Errorf("%s: %w", err.Error(), api.ErrUnauthorized))
		return
	}
	// The session store could not answer (a database error or
	// timeout): the server failed, the session did not. A 401
	// would send the app to sign the person out.
	api.WriteError(w, fmt.Errorf("check session: %w", err))
}

func hasCredentialScope(identity *services.CredentialIdentity, domain, required string) bool {
	for _, scope := range identity.Scopes {
		if scope == required || (scope == "write" && required == "read") || scope == "*" || (domain != "" && scope == domain+":"+required) || (domain != "" && scope == domain+":*") || (domain != "" && scope == domain+":write" && required == "read") {
			return true
		}
	}
	return false
}

func identityAllowsGroup(identity *services.CredentialIdentity, groupID uuid.UUID) bool {
	for _, allowed := range identity.GroupIDs {
		if allowed == groupID {
			return true
		}
	}
	return false
}

func credentialScopeName(domain, action string) string {
	if domain == "" {
		return action
	}
	return domain + ":" + action
}

func integrationDomain(path string) string {
	path = strings.TrimPrefix(path, "/")
	parts := strings.Split(path, "/")
	for _, part := range parts {
		switch part {
		case "lists", "chores", "calendar", "recipes", "expenses", "finance", "pinwall", "notifications", "grocery", "groceries", "activity", "attachments", "groups", "widget":
			if part == "expenses" {
				return "finance"
			}
			if part == "grocery" {
				return "groceries"
			}
			return part
		case "shopping", "shopping-locations", "products":
			return "lists"
		case "chore-templates":
			return "chores"
		case "meal-plans", "collections":
			return "recipes"
		case "recurring-expenses", "fx":
			return "finance"
		case "events":
			return "groups"
		}
	}
	return ""
}

// widgetCredentialAllowsRoute is the whole surface a home screen widget may
// reach: its snapshot and WidgetKit push token, adding and updating list
// items, and completing a chore. Scopes alone would also allow deleting
// lists or editing chores.
// Paths are matched from the end, so the API prefix does not matter.
func widgetCredentialAllowsRoute(method, path string) bool {
	parts := strings.Split(strings.Trim(path, "/"), "/")
	n := len(parts)
	isID := func(s string) bool { _, err := uuid.Parse(s); return err == nil }
	switch method {
	case http.MethodGet:
		return n >= 2 && parts[n-2] == "widget" && parts[n-1] == "snapshot"
	case http.MethodPost:
		if n >= 3 && parts[n-3] == "lists" && isID(parts[n-2]) && parts[n-1] == "items" {
			return true
		}
		return n >= 3 && parts[n-3] == "chores" && isID(parts[n-2]) && parts[n-1] == "complete"
	case http.MethodPatch:
		return n >= 4 && parts[n-4] == "lists" && isID(parts[n-3]) && parts[n-2] == "items" && isID(parts[n-1])
	case http.MethodPut:
		return n >= 2 && parts[n-2] == "widget" && parts[n-1] == "push-token"
	}
	return false
}

func integrationGroupID(r *http.Request) (uuid.UUID, bool) {
	if raw := r.Header.Get("X-Mitlist-Group-ID"); raw != "" {
		id, err := uuid.Parse(raw)
		return id, err == nil
	}
	if raw := r.URL.Query().Get("group_id"); raw != "" {
		id, err := uuid.Parse(raw)
		return id, err == nil
	}
	// The groups endpoint's first UUID is unambiguously a group id. Other
	// resources use entity IDs, so they must provide group_id explicitly.
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	for i, part := range parts {
		if part == "groups" && i+1 < len(parts) {
			id, err := uuid.Parse(parts[i+1])
			return id, err == nil
		}
	}
	return uuid.Nil, false
}

func requiresIntegrationGroup(domain string) bool {
	switch domain {
	case "lists", "chores", "calendar", "recipes", "finance", "pinwall", "groceries", "activity", "attachments":
		return true
	default:
		return false
	}
}

// OptionalAuth attributes a request to the signed-in user when it carries a
// valid session and lets it through anonymously otherwise, never rejecting
// it. It exists for endpoints that also serve people who have not signed up
// yet (product events); never put it in front of household data.
// Integration credentials are not sessions and are ignored.
func OptionalAuth(jwt *jwtservice.Service, userSvc *services.UserService) func(next http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			token := ExtractToken(r)
			if token == "" || strings.HasPrefix(token, services.IntegrationTokenPrefix) {
				next.ServeHTTP(w, r)
				return
			}
			claims, err := jwt.ValidateAccessTokenClaims(token)
			if err != nil {
				next.ServeHTTP(w, r)
				return
			}
			userID, err := uuid.Parse(claims.Subject)
			if err != nil {
				next.ServeHTTP(w, r)
				return
			}
			issuedAt, err := claims.RevocationTime()
			if err != nil {
				next.ServeHTTP(w, r)
				return
			}
			user, err := userSvc.GetMeForAccessToken(r.Context(), userID, claims.ID, issuedAt)
			if err != nil {
				next.ServeHTTP(w, r)
				return
			}
			ctx := WithUserID(r.Context(), claims.Subject)
			ctx = api.WithUser(ctx, user)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}

func ExtractToken(r *http.Request) string {
	if cookie, err := r.Cookie("access_token"); err == nil && cookie.Value != "" {
		return cookie.Value
	}
	bearer := r.Header.Get("Authorization")
	if strings.HasPrefix(bearer, "Bearer ") {
		return strings.TrimPrefix(bearer, "Bearer ")
	}
	return ""
}
