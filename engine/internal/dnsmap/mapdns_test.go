package dnsmap

import (
	"encoding/binary"
	"net/netip"
	"testing"
)

func buildAQuery(domain string) []byte {
	pkt := make([]byte, 12)
	pkt[0], pkt[1] = 0x12, 0x34 // ID
	pkt[2], pkt[3] = 0x01, 0x00 // RD=1
	binary.BigEndian.PutUint16(pkt[4:6], 1)
	labels := splitLabels(domain)
	for _, lbl := range labels {
		pkt = append(pkt, byte(len(lbl)))
		pkt = append(pkt, lbl...)
	}
	pkt = append(pkt, 0x00)
	pkt = binary.BigEndian.AppendUint16(pkt, 1) // QTYPE=A
	pkt = binary.BigEndian.AppendUint16(pkt, 1) // QCLASS=IN
	return pkt
}

func splitLabels(domain string) []string {
	var out []string
	start := 0
	for i := 0; i <= len(domain); i++ {
		if i == len(domain) || domain[i] == '.' {
			if i > start {
				out = append(out, domain[start:i])
			}
			start = i + 1
		}
	}
	return out
}

func TestMapperAllocateAndLookup(t *testing.T) {
	m := NewMapper()
	ip1 := m.Allocate("Example.COM.")
	ip2 := m.Allocate("example.com")
	if ip1 != ip2 {
		t.Fatalf("expected deterministic fake ip, got %v vs %v", ip1, ip2)
	}
	host, ok := m.LookupDomain(ip1)
	if !ok || host != "example.com" {
		t.Fatalf("expected reverse lookup example.com, got %q (ok=%v)", host, ok)
	}
}

func TestHandleQuerySynthesizesFakeIP(t *testing.T) {
	m := NewMapper()
	req := buildAQuery("api.github.com")
	resp, err := m.HandleQuery(req, true)
	if err != nil {
		t.Fatalf("HandleQuery failed: %v", err)
	}
	if len(resp) < len(req)+16 {
		t.Fatalf("response too short: %d", len(resp))
	}
	if resp[0] != 0x12 || resp[1] != 0x34 {
		t.Fatalf("txid mismatch")
	}
	if anCount := binary.BigEndian.Uint16(resp[6:8]); anCount != 1 {
		t.Fatalf("expected ANCOUNT=1, got %d", anCount)
	}
	ipBytes := resp[len(resp)-4:]
	addr, _ := netip.AddrFromSlice(ipBytes)
	if !addr.Is4() || ipBytes[0] != 198 || ipBytes[1] != 19 {
		t.Fatalf("expected 198.19.x.y fake ip, got %v", addr)
	}
	host, ok := m.LookupDomain(addr)
	if !ok || host != "api.github.com" {
		t.Fatalf("expected reverse lookup api.github.com, got %q", host)
	}
}
