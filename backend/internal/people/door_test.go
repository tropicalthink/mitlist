package people

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"os"
	"testing"

	"github.com/stretchr/testify/require"
)

// contracts/people-door.json is one signed request, made with a key that
// opens nothing. Staffroom holds a copy and must produce the same signature
// (Ed25519 signatures of one text are always the same).
func TestDoorContract(t *testing.T) {
	const path = "../../../contracts/people-door.json"
	var c struct {
		About      string `json:"about"`
		SecretSeed string `json:"secret_seed"`
		PublicKey  string `json:"public_key"`
		Host       string `json:"host"`
		Method     string `json:"method"`
		Path       string `json:"path"`
		Query      string `json:"query"`
		Body       string `json:"body"`
		Time       string `json:"time"`
		Nonce      string `json:"nonce"`
		Asker      string `json:"asker"`
		Text       string `json:"text"`
		Signature  string `json:"signature"`
	}
	raw, err := os.ReadFile(path)
	require.NoError(t, err)
	require.NoError(t, json.Unmarshal(raw, &c))
	seed, err := base64.RawURLEncoding.DecodeString(c.SecretSeed)
	require.NoError(t, err)
	key := ed25519.NewKeyFromSeed(seed)
	text := signedText(c.Host, c.Method, c.Path, c.Query, []byte(c.Body), c.Time, c.Nonce, c.Asker)
	signature := base64.RawURLEncoding.EncodeToString(ed25519.Sign(key, text))
	public := base64.StdEncoding.EncodeToString(key.Public().(ed25519.PublicKey))
	if os.Getenv("UPDATE_PEOPLE_DOOR") != "" {
		c.Text, c.Signature, c.PublicKey = string(text), signature, public
		raw, err := json.MarshalIndent(c, "", "  ")
		require.NoError(t, err)
		require.NoError(t, os.WriteFile(path, append(raw, '\n'), 0o600))
	}
	require.Equal(t, c.Text, string(text))
	require.Equal(t, c.PublicKey, public)
	require.Equal(t, c.Signature, signature)
}
