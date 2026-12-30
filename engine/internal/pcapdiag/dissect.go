package pcapdiag

import (
	"encoding/binary"
	"fmt"
	"net/netip"
	"strings"
	"time"
)

const (
	DLTNull   uint32 = 0 // BSD loopback / macOS utun (4-byte AF family header)
	DLTEn10MB uint32 = 1 // Ethernet (14-byte MAC + EtherType header)
)

type CaptureConfig struct {
	Interface   string `json:"interface"`   // e.g. "bridge100", "en7", "utun9"
	ClientIP    string `json:"clientIp"`    // optional IP filter (matches src or dst)
	Protocol    string `json:"protocol"`    // "all" | "tcp" | "udp" | "dns" | "mdns" | "icmp" | "arp"
	Port        int    `json:"port"`        // optional port filter (0 = all)
	MaxPackets  int    `json:"maxPackets"`  // default 5000, max 10000
	DurationSec int    `json:"durationSec"` // default 60, max 300
}

type PacketSummary struct {
	Seq       int    `json:"seq"`
	Timestamp string `json:"timestamp"`
	Protocol  string `json:"protocol"`
	Src       string `json:"src"`
	Dst       string `json:"dst"`
	Length    int    `json:"length"`
	Info      string `json:"info"`
}

type Status struct {
	OK              bool            `json:"ok"`
	Capturing       bool            `json:"capturing"`
	Interface       string          `json:"interface"`
	FilterSummary   string          `json:"filterSummary"`
	CapturedPackets int             `json:"capturedPackets"`
	CapturedBytes   uint64          `json:"capturedBytes"`
	PcapFilePath    string          `json:"pcapFilePath"`
	ElapsedSec      int             `json:"elapsedSec"`
	Packets         []PacketSummary `json:"packets"`
	Message         string          `json:"message"`
}

type parsedPacket struct {
	protocol string
	srcIP    string
	dstIP    string
	srcPort  int
	dstPort  int
	info     string
}

// DissectAndFilter parses an Ethernet (DLT_EN10MB) or BSD utun/loopback (DLT_NULL)
// frame, checks whether it matches cfg's filter criteria, and returns a human-readable
// Wireshark-style PacketSummary.
func DissectAndFilter(
	frame []byte,
	origLen int,
	dlt uint32,
	ts time.Time,
	cfg CaptureConfig,
) (PacketSummary, bool) {
	parsed, ok := parseLinkFrame(frame, dlt)
	if !ok {
		return PacketSummary{}, false
	}

	if filterIP := strings.TrimSpace(cfg.ClientIP); filterIP != "" {
		if parsed.srcIP != filterIP && parsed.dstIP != filterIP {
			return PacketSummary{}, false
		}
	}

	if cfg.Port > 0 {
		if parsed.srcPort != cfg.Port && parsed.dstPort != cfg.Port {
			return PacketSummary{}, false
		}
	}

	wantProto := strings.ToLower(strings.TrimSpace(cfg.Protocol))
	if wantProto != "" && wantProto != "all" {
		gotProto := strings.ToLower(parsed.protocol)
		if wantProto == "udp" {
			if gotProto != "udp" && gotProto != "dns" && gotProto != "mdns" && gotProto != "dhcp" {
				return PacketSummary{}, false
			}
		} else if wantProto == "tcp" {
			if gotProto != "tcp" && gotProto != "dns" {
				return PacketSummary{}, false
			}
		} else if gotProto != wantProto {
			return PacketSummary{}, false
		}
	}

	srcLabel := parsed.srcIP
	dstLabel := parsed.dstIP
	if parsed.srcPort > 0 {
		srcLabel = fmt.Sprintf("%s:%d", parsed.srcIP, parsed.srcPort)
	}
	if parsed.dstPort > 0 {
		dstLabel = fmt.Sprintf("%s:%d", parsed.dstIP, parsed.dstPort)
	}

	return PacketSummary{
		Timestamp: ts.Format("15:04:05.000"),
		Protocol:  parsed.protocol,
		Src:       srcLabel,
		Dst:       dstLabel,
		Length:    origLen,
		Info:      parsed.info,
	}, true
}

func parseLinkFrame(frame []byte, dlt uint32) (parsedPacket, bool) {
	switch dlt {
	case DLTEn10MB:
		if len(frame) < 14 {
			return parsedPacket{}, false
		}
		etherType := binary.BigEndian.Uint16(frame[12:14])
		payload := frame[14:]
		// Optional 802.1Q VLAN tag
		if etherType == 0x8100 && len(payload) >= 4 {
			etherType = binary.BigEndian.Uint16(payload[2:4])
			payload = payload[4:]
		}
		switch etherType {
		case 0x0800:
			return parseIPv4(payload)
		case 0x86DD:
			return parseIPv6(payload)
		case 0x0806:
			return parseARP(payload)
		default:
			return parsedPacket{}, false
		}
	case DLTNull:
		if len(frame) < 4 {
			return parsedPacket{}, false
		}
		af := binary.LittleEndian.Uint32(frame[0:4])
		if af > 0xFFFF {
			af = binary.BigEndian.Uint32(frame[0:4])
		}
		payload := frame[4:]
		switch af {
		case 2: // AF_INET
			return parseIPv4(payload)
		case 30: // AF_INET6 on Darwin
			return parseIPv6(payload)
		default:
			if len(payload) > 0 && (payload[0]>>4) == 4 {
				return parseIPv4(payload)
			}
			if len(payload) > 0 && (payload[0]>>4) == 6 {
				return parseIPv6(payload)
			}
			return parsedPacket{}, false
		}
	default:
		return parsedPacket{}, false
	}
}

func parseARP(pkt []byte) (parsedPacket, bool) {
	if len(pkt) < 28 {
		return parsedPacket{}, false
	}
	op := binary.BigEndian.Uint16(pkt[6:8])
	spa := netip.AddrFrom4([4]byte(pkt[14:18])).String()
	tpa := netip.AddrFrom4([4]byte(pkt[24:28])).String()
	info := fmt.Sprintf("ARP op=%d %s -> %s", op, spa, tpa)
	if op == 1 {
		info = fmt.Sprintf("Who has %s? Tell %s", tpa, spa)
	} else if op == 2 {
		info = fmt.Sprintf("%s is at %02x:%02x:%02x:%02x:%02x:%02x", spa, pkt[8], pkt[9], pkt[10], pkt[11], pkt[12], pkt[13])
	}
	return parsedPacket{
		protocol: "ARP",
		srcIP:    spa,
		dstIP:    tpa,
		info:     info,
	}, true
}

func parseIPv4(pkt []byte) (parsedPacket, bool) {
	if len(pkt) < 20 || (pkt[0]>>4) != 4 {
		return parsedPacket{}, false
	}
	ihl := int(pkt[0]&0x0F) * 4
	if ihl < 20 || len(pkt) < ihl {
		return parsedPacket{}, false
	}
	proto := pkt[9]
	src := netip.AddrFrom4([4]byte(pkt[12:16])).String()
	dst := netip.AddrFrom4([4]byte(pkt[16:20])).String()
	return parseTransport(proto, src, dst, pkt[ihl:], false)
}

func parseIPv6(pkt []byte) (parsedPacket, bool) {
	if len(pkt) < 40 || (pkt[0]>>4) != 6 {
		return parsedPacket{}, false
	}
	nextHdr := pkt[6]
	src := netip.AddrFrom16([16]byte(pkt[8:24])).String()
	dst := netip.AddrFrom16([16]byte(pkt[24:40])).String()
	return parseTransport(nextHdr, src, dst, pkt[40:], true)
}

func parseTransport(proto byte, srcIP, dstIP string, l4 []byte, isV6 bool) (parsedPacket, bool) {
	switch proto {
	case 6: // TCP
		if len(l4) < 14 {
			return parsedPacket{protocol: "TCP", srcIP: srcIP, dstIP: dstIP, info: "TCP (truncated)"}, true
		}
		sp := int(binary.BigEndian.Uint16(l4[0:2]))
		dp := int(binary.BigEndian.Uint16(l4[2:4]))
		dataOff := int(l4[12]>>4) * 4
		flags := l4[13]
		flagStr := formatTCPFlags(flags)
		payloadLen := 0
		if dataOff >= 20 && len(l4) >= dataOff {
			payloadLen = len(l4) - dataOff
		}
		pName := "TCP"
		info := fmt.Sprintf("[%s] Len=%d", flagStr, payloadLen)
		if (sp == 53 || dp == 53) && dataOff >= 20 && len(l4) > dataOff+14 {
			if dnsInfo := summarizeDNSPayload(l4[dataOff+2:], false); dnsInfo != "" {
				pName = "DNS"
				info = dnsInfo + " (TCP)"
			}
		}
		return parsedPacket{
			protocol: pName,
			srcIP:    srcIP,
			dstIP:    dstIP,
			srcPort:  sp,
			dstPort:  dp,
			info:     info,
		}, true

	case 17: // UDP
		if len(l4) < 8 {
			return parsedPacket{protocol: "UDP", srcIP: srcIP, dstIP: dstIP, info: "UDP (truncated)"}, true
		}
		sp := int(binary.BigEndian.Uint16(l4[0:2]))
		dp := int(binary.BigEndian.Uint16(l4[2:4]))
		uLen := int(binary.BigEndian.Uint16(l4[4:6]))
		payload := l4[8:]

		if sp == 53 || dp == 53 {
			if dnsInfo := summarizeDNSPayload(payload, false); dnsInfo != "" {
				return parsedPacket{
					protocol: "DNS",
					srcIP:    srcIP,
					dstIP:    dstIP,
					srcPort:  sp,
					dstPort:  dp,
					info:     dnsInfo,
				}, true
			}
		}
		if sp == 5353 || dp == 5353 {
			if mdnsInfo := summarizeDNSPayload(payload, true); mdnsInfo != "" {
				return parsedPacket{
					protocol: "mDNS",
					srcIP:    srcIP,
					dstIP:    dstIP,
					srcPort:  sp,
					dstPort:  dp,
					info:     mdnsInfo,
				}, true
			}
		}
		if (sp == 67 && dp == 68) || (sp == 68 && dp == 67) {
			return parsedPacket{
				protocol: "DHCP",
				srcIP:    srcIP,
				dstIP:    dstIP,
				srcPort:  sp,
				dstPort:  dp,
				info:     fmt.Sprintf("DHCP Discovery/Lease (len=%d)", uLen),
			}, true
		}

		return parsedPacket{
			protocol: "UDP",
			srcIP:    srcIP,
			dstIP:    dstIP,
			srcPort:  sp,
			dstPort:  dp,
			info:     fmt.Sprintf("UDP Payload=%dB", len(payload)),
		}, true

	case 1: // ICMPv4
		info := "ICMP"
		if len(l4) >= 2 {
			switch l4[0] {
			case 8:
				info = "Echo (ping) request"
			case 0:
				info = "Echo (ping) reply"
			case 3:
				info = fmt.Sprintf("Destination unreachable (code=%d)", l4[1])
			default:
				info = fmt.Sprintf("ICMP type=%d code=%d", l4[0], l4[1])
			}
		}
		return parsedPacket{protocol: "ICMP", srcIP: srcIP, dstIP: dstIP, info: info}, true

	case 58: // ICMPv6
		_ = isV6
		info := "ICMPv6"
		if len(l4) >= 2 {
			switch l4[0] {
			case 128:
				info = "ICMPv6 Echo request"
			case 129:
				info = "ICMPv6 Echo reply"
			case 135:
				info = "Neighbor Solicitation"
			case 136:
				info = "Neighbor Advertisement"
			default:
				info = fmt.Sprintf("ICMPv6 type=%d", l4[0])
			}
		}
		return parsedPacket{protocol: "ICMP", srcIP: srcIP, dstIP: dstIP, info: info}, true

	default:
		return parsedPacket{
			protocol: fmt.Sprintf("IP(%d)", proto),
			srcIP:    srcIP,
			dstIP:    dstIP,
			info:     fmt.Sprintf("L4 proto=%d len=%d", proto, len(l4)),
		}, true
	}
}

func formatTCPFlags(f byte) string {
	var parts []string
	if f&0x02 != 0 {
		parts = append(parts, "SYN")
	}
	if f&0x10 != 0 {
		parts = append(parts, "ACK")
	}
	if f&0x01 != 0 {
		parts = append(parts, "FIN")
	}
	if f&0x04 != 0 {
		parts = append(parts, "RST")
	}
	if f&0x08 != 0 {
		parts = append(parts, "PSH")
	}
	if len(parts) == 0 {
		return "NONE"
	}
	return strings.Join(parts, ",")
}

func summarizeDNSPayload(msg []byte, isMDNS bool) string {
	if len(msg) < 12 {
		return ""
	}
	flags := binary.BigEndian.Uint16(msg[2:4])
	isResp := (flags & 0x8000) != 0
	rcode := flags & 0x000F
	qdCount := binary.BigEndian.Uint16(msg[4:6])
	anCount := binary.BigEndian.Uint16(msg[6:8])

	qname := ""
	qtypeStr := ""
	if qdCount > 0 {
		name, nextOff := readSafeQName(msg, 12)
		qname = name
		if nextOff > 0 && nextOff+2 <= len(msg) {
			qtypeStr = dnsTypeLabel(binary.BigEndian.Uint16(msg[nextOff : nextOff+2]))
		}
	}

	prefix := "DNS"
	if isMDNS {
		prefix = "mDNS"
	}
	if !isResp {
		if qname != "" {
			return fmt.Sprintf("%s Query %s %s", prefix, qtypeStr, qname)
		}
		return fmt.Sprintf("%s Query (qd=%d)", prefix, qdCount)
	}
	if rcode == 3 {
		return fmt.Sprintf("%s Resp NXDOMAIN %s", prefix, qname)
	}
	if qname != "" {
		return fmt.Sprintf("%s Resp %s %s (ans=%d)", prefix, qtypeStr, qname, anCount)
	}
	return fmt.Sprintf("%s Resp (ans=%d)", prefix, anCount)
}

func readSafeQName(msg []byte, off int) (string, int) {
	var labels []string
	visited := 0
	for off < len(msg) && visited < 32 {
		visited++
		l := int(msg[off])
		if l == 0 {
			return strings.Join(labels, "."), off + 1
		}
		if l&0xC0 != 0 {
			if off+1 >= len(msg) {
				return strings.Join(labels, "."), 0
			}
			return strings.Join(labels, "."), off + 2
		}
		off++
		if off+l > len(msg) {
			return "", 0
		}
		labels = append(labels, string(msg[off:off+l]))
		off += l
	}
	return strings.Join(labels, "."), 0
}

func dnsTypeLabel(qtype uint16) string {
	switch qtype {
	case 1:
		return "A"
	case 12:
		return "PTR"
	case 16:
		return "TXT"
	case 28:
		return "AAAA"
	case 33:
		return "SRV"
	case 65:
		return "HTTPS"
	default:
		return fmt.Sprintf("T%d", qtype)
	}
}
