package dnsmap

import (
	"encoding/binary"
	"errors"
	"net"
	"net/netip"
	"strings"
	"time"
)

const (
	RuleTypeHosts    = "hosts"
	RuleTypeBlock    = "block"
	RuleTypeUpstream = "upstream"

	defaultPrimaryDirectDNS  = "223.5.5.5:53"
	defaultFallbackDirectDNS = "119.29.29.29:53"
)

// CustomRule defines a user-configured DNS override rule for hotspot clients.
type CustomRule struct {
	ID      string `json:"id"`
	Domain  string `json:"domain"` // exact ("api.local") or wildcard/suffix ("*.corp.local", ".ads.com")
	Type    string `json:"type"`   // "hosts" | "block" | "upstream"
	Target  string `json:"target"` // IPv4 for "hosts", DNS host[:port] for "upstream"
	Enabled bool   `json:"enabled"`
}

// UpstreamForwarder forwards a raw DNS query packet to a target DNS server
// (optionally bound to a specific physical interface to bypass host TUN).
type UpstreamForwarder func(serverAddr string, query []byte) ([]byte, error)

func DefaultUDPForwarder(serverAddr string, query []byte) ([]byte, error) {
	addr := normalizeDNSServerAddr(serverAddr)
	conn, err := net.DialTimeout("udp", addr, 2500*time.Millisecond)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(2500 * time.Millisecond))
	if _, err := conn.Write(query); err != nil {
		return nil, err
	}
	buf := make([]byte, 4096)
	n, err := conn.Read(buf)
	if err != nil {
		return nil, err
	}
	return buf[:n], nil
}

func normalizeDNSServerAddr(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return defaultPrimaryDirectDNS
	}
	if _, _, err := net.SplitHostPort(trimmed); err == nil {
		return trimmed
	}
	return net.JoinHostPort(trimmed, "53")
}

func matchDomainPattern(qname, rawPattern string) bool {
	q := strings.ToLower(strings.TrimSuffix(strings.TrimSpace(qname), "."))
	p := strings.ToLower(strings.TrimSuffix(strings.TrimSpace(rawPattern), "."))
	if q == "" || p == "" {
		return false
	}
	if p == "*" {
		return true
	}
	if strings.HasPrefix(p, "*.") {
		base := strings.TrimPrefix(p, "*.")
		return q == base || strings.HasSuffix(q, "."+base)
	}
	if strings.HasPrefix(p, ".") {
		base := strings.TrimPrefix(p, ".")
		return q == base || strings.HasSuffix(q, "."+base)
	}
	return q == p
}

func buildNXDomainResponse(req []byte, questionEnd int) []byte {
	resp := make([]byte, 0, questionEnd)
	resp = append(resp, req[0], req[1])
	// QR=1, RD copied, RA=1, RCODE=3 (NXDOMAIN)
	flags := uint16(0x8183)
	if req[2]&0x01 == 0 {
		flags &^= 0x0100
	}
	resp = binary.BigEndian.AppendUint16(resp, flags)
	resp = binary.BigEndian.AppendUint16(resp, 1) // QDCOUNT=1
	resp = binary.BigEndian.AppendUint16(resp, 0) // ANCOUNT=0
	resp = binary.BigEndian.AppendUint16(resp, 0) // NSCOUNT=0
	resp = binary.BigEndian.AppendUint16(resp, 0) // ARCOUNT=0
	resp = append(resp, req[12:questionEnd]...)
	return resp
}

func buildARecordResponse(req []byte, questionEnd int, ip netip.Addr, ttlSec uint32) []byte {
	ip4 := ip.As4()
	resp := make([]byte, 0, questionEnd+16)
	resp = append(resp, req[0], req[1])
	flags := uint16(0x8180)
	if req[2]&0x01 == 0 {
		flags &^= 0x0100
	}
	resp = binary.BigEndian.AppendUint16(resp, flags)
	resp = binary.BigEndian.AppendUint16(resp, 1) // QDCOUNT=1
	resp = binary.BigEndian.AppendUint16(resp, 1) // ANCOUNT=1
	resp = binary.BigEndian.AppendUint16(resp, 0)
	resp = binary.BigEndian.AppendUint16(resp, 0)
	resp = append(resp, req[12:questionEnd]...)
	resp = append(resp, 0xC0, 0x0C)
	resp = binary.BigEndian.AppendUint16(resp, 1)
	resp = binary.BigEndian.AppendUint16(resp, 1)
	resp = binary.BigEndian.AppendUint32(resp, ttlSec)
	resp = binary.BigEndian.AppendUint16(resp, 4)
	resp = append(resp, ip4[:]...)
	return resp
}

func buildNoDataResponse(req []byte, questionEnd int) []byte {
	resp := make([]byte, 0, questionEnd)
	resp = append(resp, req[0], req[1])
	flags := uint16(0x8180)
	if req[2]&0x01 == 0 {
		flags &^= 0x0100
	}
	resp = binary.BigEndian.AppendUint16(resp, flags)
	resp = binary.BigEndian.AppendUint16(resp, 1)
	resp = binary.BigEndian.AppendUint16(resp, 0)
	resp = binary.BigEndian.AppendUint16(resp, 0)
	resp = binary.BigEndian.AppendUint16(resp, 0)
	resp = append(resp, req[12:questionEnd]...)
	return resp
}

func forwardDirectQuery(fwd UpstreamForwarder, primaryServer string, req []byte) ([]byte, error) {
	if fwd == nil {
		fwd = DefaultUDPForwarder
	}
	if primaryServer != "" {
		return fwd(normalizeDNSServerAddr(primaryServer), req)
	}
	resp, err := fwd(defaultPrimaryDirectDNS, req)
	if err == nil && len(resp) >= 12 {
		return resp, nil
	}
	resp2, err2 := fwd(defaultFallbackDirectDNS, req)
	if err2 == nil && len(resp2) >= 12 {
		return resp2, nil
	}
	if err != nil {
		return nil, err
	}
	return nil, errors.New("direct dns upstream returned invalid packet")
}
