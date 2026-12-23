package middleware

import (
	"net"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/require"
)

func clientIPSeen(t *testing.T, remoteAddr, xff string) string {
	t.Helper()
	var seen string
	h := RealIPFromTrusted(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { seen = ExtractIP(r) }))
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	req.RemoteAddr = remoteAddr
	if xff != "" {
		req.Header.Set("X-Forwarded-For", xff)
	}
	h.ServeHTTP(httptest.NewRecorder(), req)
	return seen
}

// The stack's own network is trusted; a device elsewhere on the LAN is a
// client, and the address it claims is not believed.
func TestOwnNetworksTrustsOnlyThisHostsNetworks(t *testing.T) {
	t.Cleanup(func() { SetTrustedProxies(nil) })
	SetTrustedProxies([]string{"127.0.0.0/8", OwnNetworks})

	addrs, err := net.InterfaceAddrs()
	require.NoError(t, err)
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && !n.IP.IsLinkLocalUnicast() {
			require.True(t, isTrustedProxy(n.IP), "own address %s", n.IP)
		}
	}

	// A proxy on this host's network passes the client on.
	require.Equal(t, "203.0.113.9", clientIPSeen(t, "127.0.0.1:5000", "203.0.113.9"))
	// A LAN device (TEST-NET here) claiming to be someone else is itself.
	require.Equal(t, "198.51.100.7", clientIPSeen(t, "198.51.100.7:5000", "203.0.113.9"))
}

// A client can send any X-Real-IP, and a tunnel or Caddy passes it on: it must
// not get a new address, and with it new budgets, for each made-up one.
func TestAMadeUpRealIPIsNotTheClient(t *testing.T) {
	t.Cleanup(func() { SetTrustedProxies(nil) })
	SetTrustedProxies([]string{"172.16.0.0/12"})

	var seen string
	h := RealIPFromTrusted(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) { seen = ExtractIP(r) }))
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	req.RemoteAddr = "172.20.0.4:5000"
	req.Header.Set("X-Real-IP", "192.0.2.55")
	req.Header.Set("X-Forwarded-For", "192.0.2.66, 203.0.113.9")
	h.ServeHTTP(httptest.NewRecorder(), req)
	require.Equal(t, "203.0.113.9", seen)

	// A proxy that only sets X-Real-IP is still read.
	req.RemoteAddr = "172.20.0.4:5000"
	req.Header.Del("X-Forwarded-For")
	h.ServeHTTP(httptest.NewRecorder(), req)
	require.Equal(t, "192.0.2.55", seen)
}
