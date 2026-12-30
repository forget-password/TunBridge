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

// Mapper maps queried domain names to synthetic 198.19.x.y Fake-IPs for VPN-routed
// clients while evaluating custom DNS rules (hosts, NXDOMAIN block, custom upstream DNS)
// and forwarding real DNS queries for direct-routed clients.
type Mapper struct {
	mu        sync.RWMutex
	nextSlot  uint16
	ipToHost  map[netip.Addr]string
	hostToIP  map[string]netip.Addr
	ring      [poolSize]netip.Addr
	rules     []CustomRule
	staticIPs map[netip.Addr]bool
	forwarder UpstreamForwarder
}

func NewMapper() *Mapper {
	return &Mapper{
		ipToHost:  make(map[netip.Addr]string, 256),
		hostToIP:  make(map[string]netip.Addr, 256),
		staticIPs: make(map[netip.Addr]bool),
		forwarder: DefaultUDPForwarder,
	}
}

func (m *Mapper) SetRules(rules []CustomRule) {
	m.mu.Lock()
	defer m.mu.Unlock()
	filtered := make([]CustomRule, 0, len(rules))
	staticMap := make(map[netip.Addr]bool)
	for _, r := range rules {
		if !r.Enabled || strings.TrimSpace(r.Domain) == "" {
			continue
		}
		filtered = append(filtered, r)
		if r.Type == RuleTypeHosts {
			if addr, err := netip.ParseAddr(strings.TrimSpace(r.Target)); err == nil && addr.Is4() {
				staticMap[addr] = true
			}
		}
	}
	m.rules = filtered
	m.staticIPs = staticMap
}

func (m *Mapper) SetUpstreamForwarder(fwd UpstreamForwarder) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if fwd == nil {
		m.forwarder = DefaultUDPForwarder
		return
	}
	m.forwarder = fwd
}

func (m *Mapper) IsStaticHostsIP(ip netip.Addr) bool {
	m.mu.RLock()
	defer m.mu.RUnlock()
	return m.staticIPs[ip]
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

// HandleQuery preserves the default Fake-IP VPN responder signature.
func (m *Mapper) HandleQuery(req []byte, blockIPv6 bool) ([]byte, error) {
	return m.HandleClientQuery(req, blockIPv6, true)
}

// HandleClientQuery evaluates custom DNS rules first, then either synthesizes
// a 198.19.x.y Fake-IP (when useFakeIP is true) or resolves via real upstream DNS
// (when useFakeIP is false for direct-routed hotspot devices).
func (m *Mapper) HandleClientQuery(req []byte, blockIPv6 bool, useFakeIP bool) ([]byte, error) {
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

	m.mu.RLock()
	rulesSnapshot := m.rules
	fwd := m.forwarder
	m.mu.RUnlock()

	if name != "" {
		for _, rule := range rulesSnapshot {
			if !matchDomainPattern(name, rule.Domain) {
				continue
			}
			switch rule.Type {
			case RuleTypeBlock:
				return buildNXDomainResponse(req, questionEnd), nil
			case RuleTypeHosts:
				addr, parseErr := netip.ParseAddr(strings.TrimSpace(rule.Target))
				if parseErr == nil && addr.Is4() {
					if qType == 1 && qClass == 1 {
						return buildARecordResponse(req, questionEnd, addr, 60), nil
					}
					return buildNoDataResponse(req, questionEnd), nil
				}
			case RuleTypeUpstream:
				if qType == 28 && blockIPv6 {
					return buildNoDataResponse(req, questionEnd), nil
				}
				return forwardDirectQuery(fwd, rule.Target, req)
			}
		}
	}

	if !useFakeIP {
		if qType == 28 && blockIPv6 {
			return buildNoDataResponse(req, questionEnd), nil
		}
		return forwardDirectQuery(fwd, "", req)
	}

	if qType == 1 && qClass == 1 && name != "" {
		ip := m.Allocate(name)
		return buildARecordResponse(req, questionEnd, ip, 60), nil
	}

	_ = blockIPv6
	return buildNoDataResponse(req, questionEnd), nil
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
