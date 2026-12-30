package dnsmap

import (
	"encoding/binary"
	"net/netip"
	"strings"
	"testing"
)

func buildTestDNSQuery(txID uint16, domain string, qtype uint16) []byte {
	var q []byte
	q = binary.BigEndian.AppendUint16(q, txID)
	q = binary.BigEndian.AppendUint16(q, 0x0100)
	q = binary.BigEndian.AppendUint16(q, 1)
	q = binary.BigEndian.AppendUint16(q, 0)
	q = binary.BigEndian.AppendUint16(q, 0)
	q = binary.BigEndian.AppendUint16(q, 0)
	for _, label := range strings.Split(domain, ".") {
		q = append(q, byte(len(label)))
		q = append(q, label...)
	}
	q = append(q, 0x00)
	q = binary.BigEndian.AppendUint16(q, qtype)
	q = binary.BigEndian.AppendUint16(q, 1)
	return q
}

func TestMapperAllocateAndLookup(t *testing.T) {
	m := NewMapper()
	ip1 := m.Allocate("Example.COM.")
	ip2 := m.Allocate("example.com")
	if ip1 != ip2 {
		t.Fatalf("expected deterministic Fake-IP for same domain, got %s vs %s", ip1, ip2)
	}
	if !strings.HasPrefix(ip1.String(), "198.19.") {
		t.Fatalf("expected 198.19.0.0/16 Fake-IP, got %s", ip1)
	}
	host, ok := m.LookupDomain(ip1)
	if !ok || host != "example.com" {
		t.Fatalf("LookupDomain mismatch: ok=%v host=%q", ok, host)
	}
}

func TestHandleQuerySynthesizesFakeIP(t *testing.T) {
	m := NewMapper()
	query := buildTestDNSQuery(0x1234, "www.google.com", 1)

	resp, err := m.HandleQuery(query, true)
	if err != nil {
		t.Fatalf("HandleQuery error: %v", err)
	}
	if len(resp) < 16 {
		t.Fatalf("response too short: %d", len(resp))
	}
	if binary.BigEndian.Uint16(resp[0:2]) != 0x1234 {
		t.Fatalf("txid mismatch")
	}
	if binary.BigEndian.Uint16(resp[6:8]) != 1 {
		t.Fatalf("expected ANCOUNT=1, got %d", binary.BigEndian.Uint16(resp[6:8]))
	}
	var ipBytes [4]byte
	copy(ipBytes[:], resp[len(resp)-4:])
	fakeIP := netip.AddrFrom4(ipBytes)
	domain, ok := m.LookupDomain(fakeIP)
	if !ok || domain != "www.google.com" {
		t.Fatalf("expected www.google.com mapped to %s, got ok=%v domain=%q", fakeIP, ok, domain)
	}
}

func TestCustomDNSRulesHostsBlockAndUpstream(t *testing.T) {
	m := NewMapper()
	var forwardedTo string
	m.SetUpstreamForwarder(func(serverAddr string, query []byte) ([]byte, error) {
		forwardedTo = serverAddr
		return buildARecordResponse(query, len(query), netip.MustParseAddr("10.10.10.10"), 30), nil
	})
	m.SetRules([]CustomRule{
		{ID: "1", Domain: "dev.local", Type: RuleTypeHosts, Target: "192.168.99.50", Enabled: true},
		{ID: "2", Domain: "*.ads.example.com", Type: RuleTypeBlock, Enabled: true},
		{ID: "3", Domain: "*.corp.internal", Type: RuleTypeUpstream, Target: "192.168.99.1", Enabled: true},
	})

	// 1. Static hosts rule
	hostsQ := buildTestDNSQuery(0x1111, "dev.local", 1)
	hostsResp, err := m.HandleClientQuery(hostsQ, true, true)
	if err != nil {
		t.Fatalf("hosts rule error: %v", err)
	}
	gotIP := netip.AddrFrom4([4]byte(hostsResp[len(hostsResp)-4:]))
	if gotIP.String() != "192.168.99.50" || !m.IsStaticHostsIP(gotIP) {
		t.Fatalf("expected static hosts IP 192.168.99.50, got %s", gotIP)
	}

	// 2. Wildcard block rule -> NXDOMAIN (RCODE=3)
	blockQ := buildTestDNSQuery(0x2222, "track.ads.example.com", 1)
	blockResp, err := m.HandleClientQuery(blockQ, true, true)
	if err != nil {
		t.Fatalf("block rule error: %v", err)
	}
	rcode := binary.BigEndian.Uint16(blockResp[2:4]) & 0x000F
	if rcode != 3 {
		t.Fatalf("expected NXDOMAIN rcode=3, got %d", rcode)
	}

	// 3. Wildcard upstream DNS rule -> forwards to 192.168.99.1:53
	upQ := buildTestDNSQuery(0x3333, "git.corp.internal", 1)
	upResp, err := m.HandleClientQuery(upQ, true, true)
	if err != nil {
		t.Fatalf("upstream rule error: %v", err)
	}
	if forwardedTo != "192.168.99.1:53" {
		t.Fatalf("expected upstream 192.168.99.1:53, got %q", forwardedTo)
	}
	upIP := netip.AddrFrom4([4]byte(upResp[len(upResp)-4:]))
	if upIP.String() != "10.10.10.10" {
		t.Fatalf("expected 10.10.10.10, got %s", upIP)
	}

	// 4. Direct-routed client (useFakeIP=false) unmatched domain -> forwards to default direct DNS
	forwardedTo = ""
	directQ := buildTestDNSQuery(0x4444, "baidu.com", 1)
	_, err = m.HandleClientQuery(directQ, true, false)
	if err != nil {
		t.Fatalf("direct client query error: %v", err)
	}
	if forwardedTo != defaultPrimaryDirectDNS {
		t.Fatalf("expected direct client query forwarded to %s, got %q", defaultPrimaryDirectDNS, forwardedTo)
	}
}
