package middleware

import (
	"net"
	"net/http"
	"strings"
)

var trustedProxies []*net.IPNet

// OwnNetworks is the TRUSTED_PROXIES entry for the networks this process is
// attached to. In the self-host compose that is the stack's own Docker
// network, where the web container, Caddy and the host's gateway (a reverse
// proxy on the host) reach the API, and nothing else: a device on the LAN is
// a client, so the address it claims in X-Forwarded-For is not believed.
const OwnNetworks = "own-networks"

// SetTrustedProxies sets the peers whose X-Real-IP and X-Forwarded-For are
// believed: CIDRs, bare addresses, and OwnNetworks.
func SetTrustedProxies(cidrs []string) {
	trustedProxies = make([]*net.IPNet, 0, len(cidrs))
	for _, cidr := range cidrs {
		cidr = strings.TrimSpace(cidr)
		if cidr == "" {
			continue
		}
		if cidr == OwnNetworks {
			trustedProxies = append(trustedProxies, ownNetworks()...)
			continue
		}
		_, ipNet, err := net.ParseCIDR(cidr)
		if err != nil {
			if ip := net.ParseIP(cidr); ip != nil {
				if ip.To4() != nil {
					ipNet = &net.IPNet{IP: ip, Mask: net.CIDRMask(32, 32)}
				} else {
					ipNet = &net.IPNet{IP: ip, Mask: net.CIDRMask(128, 128)}
				}
			}
		}
		if ipNet != nil {
			trustedProxies = append(trustedProxies, ipNet)
		}
	}
}

// ownNetworks lists the subnets of this host's interfaces.
func ownNetworks() []*net.IPNet {
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		return nil
	}
	var out []*net.IPNet
	for _, a := range addrs {
		if n, ok := a.(*net.IPNet); ok && !n.IP.IsLinkLocalUnicast() {
			out = append(out, &net.IPNet{IP: n.IP.Mask(n.Mask), Mask: n.Mask})
		}
	}
	return out
}

func isTrustedProxy(ip net.IP) bool {
	if len(trustedProxies) == 0 {
		return false
	}
	for _, n := range trustedProxies {
		if n.Contains(ip) {
			return true
		}
	}
	return false
}

func peerIP(r *http.Request) net.IP {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	return net.ParseIP(host)
}

func RealIPFromTrusted(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if peer := peerIP(r); peer != nil && isTrustedProxy(peer) {
			// X-Forwarded-For first: a proxy adds the address it saw to the
			// end of it, while an X-Real-IP a client made up passes through
			// a proxy that does not set one (Caddy, a Cloudflare tunnel).
			if xff := strings.Join(r.Header.Values("X-Forwarded-For"), ","); xff != "" {
				parts := strings.Split(xff, ",")
				for i := len(parts) - 1; i >= 0; i-- {
					candidate := strings.TrimSpace(parts[i])
					ip := net.ParseIP(candidate)
					if ip != nil && !isTrustedProxy(ip) {
						r.RemoteAddr = ip.String() + ":0"
						break
					}
				}
			} else if xri := r.Header.Get("X-Real-Ip"); xri != "" {
				if ip := net.ParseIP(strings.TrimSpace(xri)); ip != nil {
					r.RemoteAddr = ip.String() + ":0"
				}
			}
		}
		next.ServeHTTP(w, r)
	})
}

func ExtractIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

// LimitAddress is who a request counts as for every budget kept per address
// (requests, sign-ins, new guests, code guesses, mails asked for, open
// streams): its ClientNetwork. Use ExtractIP only where the exact address is
// wanted, to show or to pass on.
func LimitAddress(r *http.Request) string {
	return ClientNetwork(ExtractIP(r))
}

// ClientNetwork is the network a client address speaks for: an IPv4 address
// itself, or the /64 of an IPv6 one, since one host usually holds a whole
// /64. A rate limit keyed by it cannot be dodged by changing addresses.
func ClientNetwork(addr string) string {
	ip := net.ParseIP(addr)
	if ip == nil || ip.To4() != nil {
		return addr
	}
	return ip.Mask(net.CIDRMask(64, 128)).String() + "/64"
}
