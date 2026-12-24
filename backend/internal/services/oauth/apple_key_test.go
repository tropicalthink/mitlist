package oauth

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"encoding/base64"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestJWKToECPublicKey(t *testing.T) {
	b64 := base64.RawURLEncoding.EncodeToString
	for name, curve := range map[string]elliptic.Curve{
		"P-256": elliptic.P256(), "P-384": elliptic.P384(), "P-521": elliptic.P521(),
	} {
		// Enough keys that some have a coordinate beginning with a zero,
		// which a sender may leave out.
		for range 300 {
			key, err := ecdsa.GenerateKey(curve, rand.Reader)
			require.NoError(t, err)
			point, err := key.PublicKey.Bytes()
			require.NoError(t, err)
			size := (len(point) - 1) / 2
			x, y := point[1:1+size], point[1+size:]
			for x[0] == 0 {
				x = x[1:]
			}
			got, err := jwkToECPublicKey(map[string]interface{}{"crv": name, "x": b64(x), "y": b64(y)})
			require.NoError(t, err)
			require.True(t, key.PublicKey.Equal(got))

			// A point beside the curve is no key.
			off := append([]byte(nil), y...)
			off[len(off)-1] ^= 1
			_, err = jwkToECPublicKey(map[string]interface{}{"crv": name, "x": b64(x), "y": b64(off)})
			require.Error(t, err)
		}
	}
	_, err := jwkToECPublicKey(map[string]interface{}{"crv": "P-256", "x": b64(make([]byte, 33)), "y": b64(make([]byte, 32))})
	assert.Error(t, err)
	_, err = jwkToECPublicKey(map[string]interface{}{"crv": "P-256", "x": b64(nil), "y": b64(nil)})
	assert.Error(t, err)
}
