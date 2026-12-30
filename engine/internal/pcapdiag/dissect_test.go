package pcapdiag

import (
	"encoding/binary"
	"strings"
	"testing"
	"time"
)

func TestDissectAndFilterEthernetDNSAndTCP(t *testing.T) {
	// Build a synthetic Ethernet + IPv4 + UDP (53) DNS Query for "api.github.com"
	var dns []byte
	dns = binary.BigEndian.AppendUint16(dns, 0xABCD)
	dns = binary.BigEndian.AppendUint16(dns, 0x0100) // standard query
	dns = binary.BigEndian.AppendUint16(dns, 1)      // QDCOUNT=1
	dns = binary.BigEndian.AppendUint16(dns, 0)
	dns = binary.BigEndian.AppendUint16(dns, 0)
	dns = binary.BigEndian.AppendUint16(dns, 0)
	for _, lbl := range []string{"api", "github", "com"} {
		dns = append(dns, byte(len(lbl)))
		dns = append(dns, lbl...)
	}
	dns = append(dns, 0)
	dns = binary.BigEndian.AppendUint16(dns, 1) // Type A
	dns = binary.BigEndian.AppendUint16(dns, 1) // Class IN

	udpLen := 8 + len(dns)
	var udp []byte
	udp = binary.BigEndian.AppendUint16(udp, 54321)
	udp = binary.BigEndian.AppendUint16(udp, 53)
	udp = binary.BigEndian.AppendUint16(udp, uint16(udpLen))
	udp = binary.BigEndian.AppendUint16(udp, 0)
	udp = append(udp, dns...)

	ip4 := make([]byte, 20)
	ip4[0] = 0x45
	binary.BigEndian.PutUint16(ip4[2:4], uint16(20+len(udp)))
	ip4[8] = 64
	ip4[9] = 17 // UDP
	copy(ip4[12:16], []byte{192, 168, 2, 2})
	copy(ip4[16:20], []byte{10, 255, 255, 2})

	eth := make([]byte, 14)
	binary.BigEndian.PutUint16(eth[12:14], 0x0800)
	frame := append(eth, append(ip4, udp...)...)

	ts := time.Date(2026, 12, 30, 13, 50, 0, 0, time.Local)
	sum, ok := DissectAndFilter(frame, len(frame), DLTEn10MB, ts, CaptureConfig{
		ClientIP: "192.168.2.2",
		Protocol: "dns",
		Port:     53,
	})
	if !ok {
		t.Fatalf("expected DNS packet to match filter")
	}
	if sum.Protocol != "DNS" || !strings.Contains(sum.Info, "api.github.com") {
		t.Fatalf("unexpected DNS dissection: %+v", sum)
	}

	// Non-matching IP should be filtered out
	if _, ok2 := DissectAndFilter(frame, len(frame), DLTEn10MB, ts, CaptureConfig{
		ClientIP: "192.168.2.99",
		Protocol: "all",
	}); ok2 {
		t.Fatalf("expected non-matching ClientIP to be filtered out")
	}
}
