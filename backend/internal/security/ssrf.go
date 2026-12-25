package security

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"syscall"
	"time"
)

var blockedIPNetworks = mustParseCIDRs(
	"0.0.0.0/8",
	"100.64.0.0/10",
	"192.0.0.0/24",
	"192.0.2.0/24",
	"198.18.0.0/15",
	"198.51.100.0/24",
	"203.0.113.0/24",
	"240.0.0.0/4",
	"2001:db8::/32",
	// IPv6 forms that carry an IPv4 address inside (IPv4-compatible, NAT64,
	// 6to4, Teredo): where one is routed, it leads to that IPv4 address,
	// which this list would not see.
	"::/96",
	"64:ff9b::/96",
	"64:ff9b:1::/48",
	"2002::/16",
	"2001::/32",
)

// NewPublicClient is a client for an address a person gave that is called
// later, when nobody is there to check it again (a web push endpoint). Every
// connection it opens is refused when it would reach an address IsBlockedIP
// names: the first one and one after a redirect, whatever the name answers to
// at that moment. A redirect is followed only to https.
//
// Where the server reaches the outside through a proxy of its environment
// (HTTPS_PROXY and the like), the connection goes to that proxy and it is the
// proxy that decides what may be reached: then this is a plain client.
func NewPublicClient(timeout time.Duration) *http.Client {
	for _, name := range []string{"HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"} {
		if strings.TrimSpace(os.Getenv(name)) != "" {
			return &http.Client{Timeout: timeout}
		}
	}
	dialer := &net.Dialer{Timeout: 10 * time.Second, KeepAlive: 30 * time.Second, Control: refuseBlockedAddress}
	return &http.Client{
		Timeout: timeout,
		Transport: &http.Transport{
			DialContext:           dialer.DialContext,
			ForceAttemptHTTP2:     true,
			MaxIdleConns:          20,
			IdleConnTimeout:       90 * time.Second,
			TLSHandshakeTimeout:   10 * time.Second,
			ExpectContinueTimeout: time.Second,
		},
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if req.URL.Scheme != "https" || len(via) >= 5 {
				return http.ErrUseLastResponse
			}
			return nil
		},
	}
}

// refuseBlockedAddress is a net.Dialer's Control: it sees the address a
// connection is about to be opened to, after the name was looked up.
func refuseBlockedAddress(_, address string, _ syscall.RawConn) error {
	host, _, err := net.SplitHostPort(address)
	if err != nil {
		return fmt.Errorf("address not allowed")
	}
	ip := net.ParseIP(host)
	if ip == nil || IsBlockedIP(ip) {
		return fmt.Errorf("address not allowed")
	}
	return nil
}

type ValidatedURL struct {
	URL         *url.URL
	ResolvedIPs []net.IP
	Port        string
}

func ValidateAndResolveURL(ctx context.Context, raw string) (*ValidatedURL, error) {
	u, resolvedIPs, err := validateAndResolve(ctx, raw)
	if err != nil {
		return nil, err
	}

	port := u.Port()
	if port == "" {
		if u.Scheme == "https" {
			port = "443"
		} else {
			port = "80"
		}
	}

	return &ValidatedURL{
		URL:         u,
		ResolvedIPs: resolvedIPs,
		Port:        port,
	}, nil
}

func NewPinnedTransport(v *ValidatedURL) *http.Transport {
	if len(v.ResolvedIPs) == 0 {
		return nil
	}

	dialer := &net.Dialer{
		Timeout: 30 * time.Second,
	}

	return &http.Transport{
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			for _, ip := range v.ResolvedIPs {
				target := net.JoinHostPort(ip.String(), v.Port)
				conn, err := dialer.DialContext(ctx, network, target)
				if err == nil {
					return conn, nil
				}
			}
			return nil, fmt.Errorf("dial: no validated address available")
		},
		Proxy:                 http.ProxyFromEnvironment,
		ForceAttemptHTTP2:     true,
		TLSHandshakeTimeout:   10 * time.Second,
		ResponseHeaderTimeout: 10 * time.Second,
		ExpectContinueTimeout: 1 * time.Second,
	}
}

func validateAndResolve(ctx context.Context, raw string) (*url.URL, []net.IP, error) {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil {
		return nil, nil, fmt.Errorf("invalid url")
	}
	if u.Scheme != "http" && u.Scheme != "https" {
		return nil, nil, fmt.Errorf("unsupported url scheme")
	}
	if u.Hostname() == "" {
		return nil, nil, fmt.Errorf("url must include hostname")
	}
	if u.User != nil {
		return nil, nil, fmt.Errorf("userinfo not allowed in url")
	}

	host := strings.TrimSpace(u.Hostname())
	if host == "" {
		return nil, nil, fmt.Errorf("url must include hostname")
	}

	hostLower := strings.ToLower(host)
	if hostLower == "localhost" || strings.HasSuffix(hostLower, ".localhost") {
		return nil, nil, fmt.Errorf("localhost not allowed")
	}

	if ip := net.ParseIP(host); ip != nil {
		if IsBlockedIP(ip) {
			return nil, nil, fmt.Errorf("ip not allowed")
		}
		return u, []net.IP{ip}, nil
	}

	lookupCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	addrs, err := net.DefaultResolver.LookupIPAddr(lookupCtx, host)
	if err != nil || len(addrs) == 0 {
		return nil, nil, fmt.Errorf("could not resolve host")
	}

	resolvedIPs := make([]net.IP, 0, len(addrs))
	for _, a := range addrs {
		if IsBlockedIP(a.IP) {
			return nil, nil, fmt.Errorf("host resolves to a blocked network")
		}
		resolvedIPs = append(resolvedIPs, a.IP)
	}

	return u, resolvedIPs, nil
}

func IsBlockedIP(ip net.IP) bool {
	if ip == nil {
		return true
	}
	if v4 := ip.To4(); v4 != nil {
		ip = v4
	}
	if ip.IsLoopback() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() || ip.IsMulticast() || ip.IsUnspecified() {
		return true
	}
	if ip.IsPrivate() {
		return true
	}
	for _, network := range blockedIPNetworks {
		if network.Contains(ip) {
			return true
		}
	}

	if ip.To4() == nil {
		if len(ip) == net.IPv6len {
			if ip[0]&0xfe == 0xfc {
				return true
			}
		}
	}

	return false
}

func mustParseCIDRs(values ...string) []*net.IPNet {
	out := make([]*net.IPNet, 0, len(values))
	for _, value := range values {
		_, network, err := net.ParseCIDR(value)
		if err != nil {
			panic(err)
		}
		out = append(out, network)
	}
	return out
}
