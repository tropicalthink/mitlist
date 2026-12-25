package oauth

import (
	"crypto"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rsa"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"sync"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/oauth2"

	"github.com/mitlist-app/mitlist/internal/config"
	"github.com/mitlist-app/mitlist/internal/watch"
)

// AppleUser represents the claims extracted from an Apple identity token.
type AppleUser struct {
	ID            string `json:"sub"`
	Email         string `json:"email"`
	EmailVerified bool   `json:"email_verified"`
	GivenName     string `json:"given_name"`
	FamilyName    string `json:"family_name"`
}

var appleEndpoint = oauth2.Endpoint{
	AuthURL:  "https://appleid.apple.com/auth/authorize",
	TokenURL: "https://appleid.apple.com/auth/token",
}

// AppleClient wraps Apple's Sign In with Apple OAuth2 endpoints.
type AppleClient struct {
	clientID    string
	teamID      string
	keyID       string
	privateKey  string
	redirectURI string
	allowlist   []string
	httpClient  *http.Client
	jwkCache    *jwkCache
}

type jwkCache struct {
	keys      map[string]crypto.PublicKey
	fetchedAt time.Time
	mu        sync.RWMutex
}

// NewAppleClient creates an Apple OAuth client from application config.
func NewAppleClient(cfg *config.Config) *AppleClient {
	allowlist := parseAllowlist(cfg.OAuthRedirectAllowlist)
	if len(allowlist) == 0 {
		allowlist = defaultClientRedirectAllowlist(cfg.FrontendURL)
	}

	return &AppleClient{
		clientID:    cfg.AppleClientID,
		teamID:      cfg.AppleTeamID,
		keyID:       cfg.AppleKeyID,
		privateKey:  cfg.ApplePrivateKey,
		redirectURI: cfg.AppleRedirectURI,
		allowlist:   allowlist,
		httpClient:  &http.Client{Timeout: 10 * time.Second},
		jwkCache:    &jwkCache{},
	}
}

// AllowRedirect reports whether a client-supplied redirect URI is permitted by
// the configured allowlist.
func (c *AppleClient) AllowRedirect(redirectURI string) bool {
	return isAllowed(redirectURI, c.allowlist)
}

// AuthURL returns the Apple authorization URL for the configured provider
// callback (RedirectURI). It does not consult the allowlist: the callback is
// operator-configured, not client-supplied.
//
// response_mode=form_post is required by Apple whenever the "name" or "email"
// scope is requested. Apple then delivers the callback as a cross-site form
// POST to RedirectURI rather than a GET redirect (see PostAppleCallback).
func (c *AppleClient) AuthURL(state string, verifier ...string) string {
	conf := &oauth2.Config{
		ClientID:    c.clientID,
		Endpoint:    appleEndpoint,
		RedirectURL: c.redirectURI,
		Scopes:      []string{"name", "email"},
	}
	options := []oauth2.AuthCodeOption{oauth2.AccessTypeOnline, oauth2.SetAuthURLParam("response_mode", "form_post")}
	if len(verifier) > 0 && verifier[0] != "" {
		options = append(options, oauth2.S256ChallengeOption(verifier[0]))
	}
	return conf.AuthCodeURL(state, options...)
}

// Configured reports whether the operator supplied Apple OAuth credentials.
func (c *AppleClient) Configured() bool {
	return c.clientID != "" && c.teamID != "" && c.keyID != "" && c.privateKey != ""
}

// ExchangeCode exchanges an authorization code for an OAuth2 token.
func (c *AppleClient) ExchangeCode(code string, verifier ...string) (*oauth2.Token, error) {
	token, err := c.exchange(code, verifier...)
	watch.Note(watch.SignInApple, err)
	return token, err
}

func (c *AppleClient) exchange(code string, verifier ...string) (*oauth2.Token, error) {
	if c.clientID == "" || c.teamID == "" || c.keyID == "" || c.privateKey == "" {
		return nil, fmt.Errorf("apple oauth not fully configured")
	}

	clientSecret, err := c.generateClientSecret()
	if err != nil {
		return nil, watch.As(watch.Credentials, fmt.Errorf("generate apple client secret: %w", err))
	}

	redirectURI := c.redirectURI
	if redirectURI == "" && len(c.allowlist) > 0 {
		redirectURI = c.allowlist[0]
	}

	conf := &oauth2.Config{
		ClientID:     c.clientID,
		ClientSecret: clientSecret,
		Endpoint:     appleEndpoint,
		RedirectURL:  redirectURI,
	}

	options := []oauth2.AuthCodeOption{}
	if len(verifier) > 0 && verifier[0] != "" {
		options = append(options, oauth2.VerifierOption(verifier[0]))
	}
	token, err := conf.Exchange(bounded(), code, options...)
	return token, exchanged(err)
}

// ValidateIdentityToken verifies an Apple ID token (JWT) and returns the user.
func (c *AppleClient) ValidateIdentityToken(idToken string) (*AppleUser, error) {
	unverified, _, err := new(jwt.Parser).ParseUnverified(idToken, jwt.MapClaims{})
	if err != nil {
		return nil, fmt.Errorf("parse apple id token: %w", err)
	}

	kid, ok := unverified.Header["kid"].(string)
	if !ok {
		return nil, errors.New("missing kid in apple id token header")
	}

	pubKey, err := c.getPublicKey(kid)
	if err != nil {
		return nil, fmt.Errorf("fetch apple public key: %w", err)
	}

	parsed, err := jwt.Parse(idToken, func(token *jwt.Token) (interface{}, error) {
		// Apple signs identity tokens with RS256; ECDSA is kept for safety
		// should they ever rotate to EC keys.
		switch token.Method.(type) {
		case *jwt.SigningMethodRSA, *jwt.SigningMethodECDSA:
			return pubKey, nil
		default:
			return nil, fmt.Errorf("unexpected signing method: %v", token.Header["alg"])
		}
	})
	if err != nil {
		return nil, fmt.Errorf("verify apple id token: %w", err)
	}

	claims, ok := parsed.Claims.(jwt.MapClaims)
	if !ok {
		return nil, errors.New("invalid apple id token claims")
	}

	iss, _ := claims["iss"].(string)
	if iss != "https://appleid.apple.com" {
		return nil, errors.New("invalid apple id token issuer")
	}

	aud, _ := claims["aud"].(string)
	if aud != c.clientID {
		return nil, errors.New("invalid apple id token audience")
	}

	user := &AppleUser{
		ID:    stringClaim(claims, "sub"),
		Email: stringClaim(claims, "email"),
	}

	if ev, ok := claims["email_verified"].(bool); ok {
		user.EmailVerified = ev
	} else if evStr, ok := claims["email_verified"].(string); ok {
		user.EmailVerified = evStr == "true"
	}

	return user, nil
}

func (c *AppleClient) generateClientSecret() (string, error) {
	now := time.Now()
	tok := jwt.NewWithClaims(jwt.SigningMethodES256, jwt.MapClaims{
		"iss": c.teamID,
		"iat": now.Unix(),
		"exp": now.Add(24 * time.Hour).Unix(),
		"aud": "https://appleid.apple.com",
		"sub": c.clientID,
	})
	tok.Header["kid"] = c.keyID

	privateKey, err := jwt.ParseECPrivateKeyFromPEM([]byte(c.privateKey))
	if err != nil {
		return "", fmt.Errorf("parse apple private key: %w", err)
	}

	return tok.SignedString(privateKey)
}

func (c *AppleClient) getPublicKey(kid string) (crypto.PublicKey, error) {
	c.jwkCache.mu.RLock()
	if key, ok := c.jwkCache.keys[kid]; ok && time.Since(c.jwkCache.fetchedAt) < time.Hour {
		c.jwkCache.mu.RUnlock()
		return key, nil
	}
	c.jwkCache.mu.RUnlock()

	resp, err := c.httpClient.Get("https://appleid.apple.com/auth/keys")
	if err != nil {
		return nil, fmt.Errorf("fetch apple jwks: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("apple jwks returned status %d", resp.StatusCode)
	}

	var jwks struct {
		Keys []map[string]interface{} `json:"keys"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&jwks); err != nil {
		return nil, fmt.Errorf("decode apple jwks: %w", err)
	}

	keys := make(map[string]crypto.PublicKey, len(jwks.Keys))
	for _, jwk := range jwks.Keys {
		key, err := jwkToPublicKey(jwk)
		if err != nil {
			continue
		}
		if k, ok := jwk["kid"].(string); ok {
			keys[k] = key
		}
	}

	c.jwkCache.mu.Lock()
	defer c.jwkCache.mu.Unlock()

	if key, ok := c.jwkCache.keys[kid]; ok && time.Since(c.jwkCache.fetchedAt) < time.Hour {
		return key, nil
	}

	c.jwkCache.keys = keys
	c.jwkCache.fetchedAt = time.Now()

	if key, ok := keys[kid]; ok {
		return key, nil
	}
	return nil, fmt.Errorf("apple public key %q not found", kid)
}

// jwkToPublicKey converts a JWK to a public key. Apple's JWKS currently
// contains only RSA (RS256) keys; EC support is kept for completeness.
func jwkToPublicKey(jwk map[string]interface{}) (crypto.PublicKey, error) {
	switch kty, _ := jwk["kty"].(string); kty {
	case "RSA":
		return jwkToRSAPublicKey(jwk)
	case "EC":
		return jwkToECPublicKey(jwk)
	default:
		return nil, fmt.Errorf("unsupported key type: %q", kty)
	}
}

func jwkToRSAPublicKey(jwk map[string]interface{}) (*rsa.PublicKey, error) {
	nStr, ok := jwk["n"].(string)
	if !ok {
		return nil, errors.New("missing modulus")
	}
	eStr, ok := jwk["e"].(string)
	if !ok {
		return nil, errors.New("missing exponent")
	}

	nBytes, err := base64.RawURLEncoding.DecodeString(nStr)
	if err != nil {
		return nil, err
	}
	eBytes, err := base64.RawURLEncoding.DecodeString(eStr)
	if err != nil {
		return nil, err
	}

	e := new(big.Int).SetBytes(eBytes)
	if !e.IsInt64() || e.Int64() <= 0 || e.Int64() > 1<<31-1 {
		return nil, errors.New("invalid exponent")
	}

	return &rsa.PublicKey{N: new(big.Int).SetBytes(nBytes), E: int(e.Int64())}, nil
}

func jwkToECPublicKey(jwk map[string]interface{}) (*ecdsa.PublicKey, error) {
	crv, _ := jwk["crv"].(string)
	var curve elliptic.Curve
	switch crv {
	case "P-256":
		curve = elliptic.P256()
	case "P-384":
		curve = elliptic.P384()
	case "P-521":
		curve = elliptic.P521()
	default:
		return nil, fmt.Errorf("unsupported curve: %s", crv)
	}

	xStr, ok := jwk["x"].(string)
	if !ok {
		return nil, errors.New("missing x coordinate")
	}
	yStr, ok := jwk["y"].(string)
	if !ok {
		return nil, errors.New("missing y coordinate")
	}

	xBytes, err := base64.RawURLEncoding.DecodeString(xStr)
	if err != nil {
		return nil, err
	}
	yBytes, err := base64.RawURLEncoding.DecodeString(yStr)
	if err != nil {
		return nil, err
	}

	// The point in its standard form, each coordinate at full length: the
	// parser refuses one that is not on the curve.
	size := (curve.Params().BitSize + 7) / 8
	if len(xBytes) > size || len(yBytes) > size {
		return nil, errors.New("coordinate too long for its curve")
	}
	point := make([]byte, 1+2*size)
	point[0] = 4
	copy(point[1+size-len(xBytes):], xBytes)
	copy(point[1+2*size-len(yBytes):], yBytes)

	return ecdsa.ParseUncompressedPublicKey(curve, point)
}

func stringClaim(claims jwt.MapClaims, key string) string {
	if v, ok := claims[key].(string); ok {
		return v
	}
	return ""
}
