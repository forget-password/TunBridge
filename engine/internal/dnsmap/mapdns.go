package dnsmap

import (
	"encoding/binary"
	"errors"
	"net/netip"
	"strings"
	"sync"
)

const (
	poolSize = 4096
)

// Mapper maps queried domain names to synthetic 198.19.x.y Fake-IPs so
// downstream TCP/UDP connections can recover the original hostname and send it
// via SOCKS5 domain addressing (ATYP=0x03), preventing local DNS leaks.
type Mapper struct {
	mu       sync.RWMutex
	nextSlot uint16
	ipToHost map[netip.Addr]string
	hostToIP map[string]netip.Addr
	ring     [poolSize]netip.Addr
}

func NewMapper() *Mapper {
	return &Mapper{
		ipToHost: make(map[netip.Addr]string, 256),
		hostToIP: make(map[string]netip.Addr, 256),
	}
}

func (m *Mapper) Allocate(domain string) netip.Addr {
	norm := strings.ToLower(strings.TrimSuffix(domain, "."))
	m.mu.Lock()
	defer m.mu.Unlock()

	if existing, ok := m.hostToIP[norm]; ok {
		return existing
	}

	slot := m.nextSlot
	m.nextSlot = (m.nextSlot + 1) % poolSize
	ip := slotToAddr(slot)

	if oldHost, occupied := m.ipToHost[ip]; occupied {
		delete(m.hostToIP, oldHost)
	}
	m.ring[slot] = ip
	m.ipToHost[ip] = norm
	m.hostToIP[norm] = ip
	return ip
}

func (m *Mapper) LookupDomain(ip netip.Addr) (string, bool) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	host, ok := m.ipToHost[ip]
	return host, ok
}

func slotToAddr(slot uint16) netip.Addr {
	// 198.19.1.1 .. 198.19.17.0
	hi := byte(1 + (slot / 254))
	lo := byte(1 + (slot % 254))
	return netip.AddrFrom4([4]byte{198, 19, hi, lo})
}

// HandleQuery answers a standard RFC 1035 DNS query packet with a synthetic A
// record from 198.19.0.0/16 (or empty NODATA for AAAA when blockIPv6 is true).
func (m *Mapper) HandleQuery(req []byte, blockIPv6 bool) ([]byte, error) {
	if len(req) < 12 {
		return nil, errors.New("dns packet too short")
	}
	qdCount := binary.BigEndian.Uint16(req[4:6])
	if qdCount == 0 {
		return nil, errors.New("dns query has no questions")
	}

	name, offset, err := parseQName(req, 12)
	if err != nil {
		return nil, err
	}
	if offset+4 > len(req) {
		return nil, errors.New("dns question truncated")
	}
	qType := binary.BigEndian.Uint16(req[offset : offset+2])
	qClass := binary.BigEndian.Uint16(req[offset+2 : offset+4])
	questionEnd := offset + 4

	resp := make([]byte, 0, questionEnd+16)
	// Header (12 bytes)
	resp = append(resp, req[0], req[1]) // Transaction ID
	// Flags: QR=1, RD copied, RA=1, RCODE=0
	flags := uint16(0x8180)
	if req[2]&0x01 == 0 {
		flags &^= 0x0100
	}
	resp = binary.BigEndian.AppendUint16(resp, flags)
	resp = binary.BigEndian.AppendUint16(resp, 1) // QDCOUNT=1

	// Only synthesize A record for IN class A queries (qType=1, qClass=1)
	if qType == 1 && qClass == 1 && name != "" {
		ip := m.Allocate(name)
		ip4 := ip.As4()
		resp = binary.BigEndian.AppendUint16(resp, 1) // ANCOUNT=1
		resp = binary.BigEndian.AppendUint16(resp, 0) // NSCOUNT=0
		resp = binary.BigEndian.AppendUint16(resp, 0) // ARCOUNT=0
		resp = append(resp, req[12:questionEnd]...)
		// Answer: pointer to offset 12 (0xC00C), Type A, Class IN, TTL 60s, RDLEN 4
		resp = append(resp, 0xC0, 0x0C)
		resp = binary.BigEndian.AppendUint16(resp, 1)
		resp = binary.BigEndian.AppendUint16(resp, 1)
		resp = binary.BigEndian.AppendUint32(resp, 60)
		resp = binary.BigEndian.AppendUint16(resp, 4)
		resp = append(resp, ip4[:]...)
		return resp, nil
	}

	// For AAAA (28) when blockIPv6 is enabled, or unsupported types, return NODATA
	resp = binary.BigEndian.AppendUint16(resp, 0) // ANCOUNT=0
	resp = binary.BigEndian.AppendUint16(resp, 0) // NSCOUNT=0
	resp = binary.BigEndian.AppendUint16(resp, 0) // ARCOUNT=0
	resp = append(resp, req[12:questionEnd]...)
	_ = blockIPv6
	return resp, nil
}

func parseQName(msg []byte, offset int) (string, int, error) {
	var labels []string
	for offset < len(msg) {
		length := int(msg[offset])
		if length == 0 {
			return strings.Join(labels, "."), offset + 1, nil
		}
		if length&0xC0 != 0 {
			return "", 0, errors.New("compressed qname not supported in question")
		}
		offset++
		if offset+length > len(msg) {
			return "", 0, errors.New("qname label out of bounds")
		}
		labels = append(labels, string(msg[offset:offset+length]))
		offset += length
	}
	return "", 0, errors.New("unterminated qname")
}
