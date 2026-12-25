package security

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// An address a person gave is called only where it is a public one, at the
// moment of the call: a server on this machine or in the house is never
// reached, neither directly nor after a redirect.
func TestPublicClientReachesNoAddressOfOurOwn(t *testing.T) {
	for _, name := range []string{"HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"} {
		t.Setenv(name, "")
	}
	reached := 0
	inside := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		reached++
		w.WriteHeader(http.StatusNoContent)
	}))
	defer inside.Close()

	client := NewPublicClient(5 * time.Second)
	resp, err := client.Post(inside.URL, "application/octet-stream", strings.NewReader("x"))
	if err == nil {
		resp.Body.Close()
		t.Fatalf("a server on this machine was reached: %d", resp.StatusCode)
	}
	if !strings.Contains(err.Error(), "address not allowed") {
		t.Fatalf("refused for another reason: %v", err)
	}
	if reached != 0 {
		t.Fatalf("the server on this machine got %d requests", reached)
	}

	for address, refused := range map[string]bool{
		"127.0.0.1:443":              true,
		"10.1.2.3:443":               true,
		"192.168.1.20:8080":          true,
		"169.254.169.254:80":         true,
		"[::1]:443":                  true,
		"[fd00::1]:443":              true,
		"[64:ff9b::7f00:1]:443":      true,
		"0.0.0.0:80":                 true,
		"not-an-address":             true,
		"example.com:443":            true, // a name is never dialled: only what it was looked up to
		"93.184.216.34:443":          false,
		"[2606:4700:4700::1111]:443": false,
	} {
		if err := refuseBlockedAddress("tcp", address, nil); (err != nil) != refused {
			t.Errorf("%s: refused %v, want %v", address, err != nil, refused)
		}
	}

	// A redirect is followed only to https.
	check := client.CheckRedirect
	plain, _ := http.NewRequest(http.MethodGet, "http://example.com/", nil)
	if check(plain, nil) != http.ErrUseLastResponse {
		t.Error("a redirect to plain http was followed")
	}
	secure, _ := http.NewRequest(http.MethodGet, "https://example.com/", nil)
	if check(secure, nil) != nil {
		t.Error("a redirect to https was not followed")
	}
}

// Behind a proxy of the environment the proxy is what is dialled, so it is
// the proxy that decides; the client must still work there.
func TestPublicClientBehindAProxyIsAPlainOne(t *testing.T) {
	t.Setenv("HTTPS_PROXY", "http://10.0.0.5:3128")
	if NewPublicClient(time.Second).Transport != nil {
		t.Fatal("a client behind a proxy got the dial check, which would refuse the proxy")
	}
}
