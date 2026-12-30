package mdnsbridge

import (
	"encoding/binary"
	"strings"
)

// allowedServiceTokens restricts cross-interface mDNS bridging strictly to
// device collaboration, screen casting, and wireless debugging services.
// General LAN chatter, SMB, printers, and macOS system hostnames are excluded
// to prevent hostname (2) conflicts and zero office LAN pollution.
var allowedServiceTokens = []string{
	"_lyra-mdns._udp",
	"_miplay._tcp",
	"_milink._tcp",
	"_mishare._tcp",
	"_adb-tls-connect._tcp",
	"_adb-tls-pairing._tcp",
	"_adb._tcp",
	"_airplay._tcp",
	"_raop._tcp",
	"_googlecast._tcp",
}

// BuildLyraPtrQuery builds a standard mDNS PTR query for _lyra-mdns._udp.local.
// When unicastResponse is true, the QU bit (0x8000) is set in QCLASS so the
// responder sends a unicast reply directly to the querier address.
func BuildLyraPtrQuery(unicastResponse bool) []byte {
	qclass := uint16(0x0001)
	if unicastResponse {
		qclass |= 0x8000
	}
	pkt := []byte{
		0x00, 0x00, // ID
		0x00, 0x00, // Flags (standard query)
		0x00, 0x01, // QDCOUNT = 1
		0x00, 0x00, // ANCOUNT = 0
		0x00, 0x00, // NSCOUNT = 0
		0x00, 0x00, // ARCOUNT = 0
		0x0a, '_', 'l', 'y', 'r', 'a', '-', 'm', 'd', 'n', 's',
		0x04, '_', 'u', 'd', 'p',
		0x05, 'l', 'o', 'c', 'a', 'l',
		0x00,
		0x00, 0x0c, // QTYPE = PTR (12)
		byte(qclass >> 8), byte(qclass),
	}
	return pkt
}

// InspectCollaborationPacket parses a DNS/mDNS wire packet safely and checks
// whether any Question or Resource Record belongs to an allowlisted collaboration
// service. Returns (allowed, isResponse, primaryServiceKey).
func InspectCollaborationPacket(pkt []byte) (bool, bool, string) {
	if len(pkt) < 12 {
		return false, false, ""
	}
	flags := binary.BigEndian.Uint16(pkt[2:4])
	// Reject packets with non-zero OPCODE or RCODE
	if (flags&0x7800) != 0 || (flags&0x000f) != 0 {
		return false, false, ""
	}
	isResponse := (flags & 0x8000) != 0

	qdCount := int(binary.BigEndian.Uint16(pkt[4:6]))
	anCount := int(binary.BigEndian.Uint16(pkt[6:8]))
	nsCount := int(binary.BigEndian.Uint16(pkt[8:10]))
	arCount := int(binary.BigEndian.Uint16(pkt[10:12]))
	totalRRs := anCount + nsCount + arCount

	if qdCount == 0 && totalRRs == 0 {
		return false, isResponse, ""
	}
	if qdCount > 64 || totalRRs > 128 {
		return false, isResponse, ""
	}

	offset := 12
	matchedKey := ""

	for i := 0; i < qdCount; i++ {
		name, nextOff, ok := readDNSName(pkt, offset)
		if !ok || nextOff+4 > len(pkt) {
			return false, isResponse, ""
		}
		offset = nextOff + 4
		if matchedKey == "" {
			if tok := matchAllowedToken(name); tok != "" {
				matchedKey = strings.ToLower(name)
			}
		}
	}

	for i := 0; i < totalRRs; i++ {
		name, nextOff, ok := readDNSName(pkt, offset)
		if !ok || nextOff+10 > len(pkt) {
			return matchedKey != "", isResponse, matchedKey
		}
		rrType := binary.BigEndian.Uint16(pkt[nextOff : nextOff+2])
		rdLen := int(binary.BigEndian.Uint16(pkt[nextOff+8 : nextOff+10]))
		rdataOff := nextOff + 10
		if rdataOff+rdLen > len(pkt) {
			return false, isResponse, ""
		}

		if matchedKey == "" {
			if tok := matchAllowedToken(name); tok != "" {
				matchedKey = strings.ToLower(name)
			}
		}

		// Also inspect PTR (12) and SRV (33) target names inside RDATA
		if matchedKey == "" {
			switch rrType {
			case 12: // PTR
				if target, _, ok := readDNSName(pkt, rdataOff); ok {
					if tok := matchAllowedToken(target); tok != "" {
						matchedKey = strings.ToLower(target)
					}
				}
			case 33: // SRV
				if rdLen > 6 {
					if target, _, ok := readDNSName(pkt, rdataOff+6); ok {
						if tok := matchAllowedToken(target); tok != "" {
							matchedKey = strings.ToLower(name)
						}
					}
				}
			}
		}

		offset = rdataOff + rdLen
	}

	return matchedKey != "", isResponse, matchedKey
}

// WithUnicastResponseBit returns a copy of a DNS query packet with the QU bit
// (0x8000) set on every Question's QCLASS. If pkt is malformed or not a query,
// a plain copy is returned.
func WithUnicastResponseBit(pkt []byte) []byte {
	out := make([]byte, len(pkt))
	copy(out, pkt)
	if len(out) < 12 {
		return out
	}
	flags := binary.BigEndian.Uint16(out[2:4])
	if (flags & 0x8000) != 0 {
		return out
	}
	qdCount := int(binary.BigEndian.Uint16(out[4:6]))
	if qdCount <= 0 || qdCount > 64 {
		return out
	}
	offset := 12
	for i := 0; i < qdCount; i++ {
		_, nextOff, ok := readDNSName(out, offset)
		if !ok || nextOff+4 > len(out) {
			return out
		}
		qclass := binary.BigEndian.Uint16(out[nextOff+2 : nextOff+4])
		binary.BigEndian.PutUint16(out[nextOff+2:nextOff+4], qclass|0x8000)
		offset = nextOff + 4
	}
	return out
}

func matchAllowedToken(name string) string {
	lower := strings.ToLower(name)
	for _, tok := range allowedServiceTokens {
		if strings.Contains(lower, tok) {
			return tok
		}
	}
	return ""
}

func readDNSName(pkt []byte, start int) (string, int, bool) {
	if start < 0 || start >= len(pkt) {
		return "", 0, false
	}
	var b strings.Builder
	cur := start
	nextAfter := -1
	jumped := false
	jumps := 0
	totalLen := 0

	for {
		if cur < 0 || cur >= len(pkt) {
			return "", 0, false
		}
		l := int(pkt[cur])
		if l == 0 {
			if !jumped {
				nextAfter = cur + 1
			}
			return b.String(), nextAfter, true
		}
		switch l & 0xC0 {
		case 0x00:
			cur++
			if cur+l > len(pkt) {
				return "", 0, false
			}
			totalLen += l + 1
			if totalLen > 255 {
				return "", 0, false
			}
			if b.Len() > 0 {
				b.WriteByte('.')
			}
			b.Write(pkt[cur : cur+l])
			cur += l
		case 0xC0:
			if cur+1 >= len(pkt) {
				return "", 0, false
			}
			ptr := ((l & 0x3F) << 8) | int(pkt[cur+1])
			if ptr < 12 || ptr >= len(pkt) || ptr == cur {
				return "", 0, false
			}
			if !jumped {
				nextAfter = cur + 2
				jumped = true
			}
			jumps++
			if jumps > 16 {
				return "", 0, false
			}
			cur = ptr
		default:
			return "", 0, false
		}
	}
}
