package mdnsbridge

import (
	"encoding/binary"
	"runtime"
)

// BuildRawIPv4UDP constructs a raw IPv4 + UDP packet suitable for IP_HDRINCL.
// Note: On Darwin/BSD (man 4 ip), SOCK_RAW with IP_HDRINCL requires ip_len and
// ip_off in host byte order, whereas Linux expects network byte order.
func BuildRawIPv4UDP(srcIP, dstIP [4]byte, srcPort, dstPort uint16, payload []byte) []byte {
	udpLen := 8 + len(payload)
	totalLen := 20 + udpLen
	pkt := make([]byte, totalLen)

	// IPv4 header (20 bytes)
	pkt[0] = 0x45 // Version 4, IHL 5
	pkt[1] = 0x00 // DSCP / ECN
	if runtime.GOOS == "darwin" {
		binary.NativeEndian.PutUint16(pkt[2:4], uint16(totalLen))
		binary.NativeEndian.PutUint16(pkt[6:8], 0)
	} else {
		binary.BigEndian.PutUint16(pkt[2:4], uint16(totalLen))
		binary.BigEndian.PutUint16(pkt[6:8], 0)
	}
	binary.BigEndian.PutUint16(pkt[4:6], 0) // ip_id = 0 (kernel assigns)
	pkt[8] = 255                             // TTL = 255 (mDNS RFC 6762)
	pkt[9] = 17                              // IPPROTO_UDP
	copy(pkt[12:16], srcIP[:])
	copy(pkt[16:20], dstIP[:])

	// Compute IPv4 header checksum over canonical network-order header bytes
	var hdrForSum [20]byte
	copy(hdrForSum[:], pkt[:20])
	binary.BigEndian.PutUint16(hdrForSum[2:4], uint16(totalLen))
	binary.BigEndian.PutUint16(hdrForSum[6:8], 0)
	binary.BigEndian.PutUint16(pkt[10:12], ipv4Checksum(hdrForSum[:]))

	// UDP header (8 bytes)
	udp := pkt[20:]
	binary.BigEndian.PutUint16(udp[0:2], srcPort)
	binary.BigEndian.PutUint16(udp[2:4], dstPort)
	binary.BigEndian.PutUint16(udp[4:6], uint16(udpLen))
	copy(udp[8:], payload)
	binary.BigEndian.PutUint16(udp[6:8], udpChecksum(srcIP, dstIP, udp))

	return pkt
}

func ipv4Checksum(hdr []byte) uint16 {
	var sum uint32
	for i := 0; i+1 < len(hdr); i += 2 {
		sum += uint32(binary.BigEndian.Uint16(hdr[i : i+2]))
	}
	if len(hdr)%2 == 1 {
		sum += uint32(hdr[len(hdr)-1]) << 8
	}
	for (sum >> 16) != 0 {
		sum = (sum & 0xFFFF) + (sum >> 16)
	}
	return ^uint16(sum)
}

func udpChecksum(srcIP, dstIP [4]byte, udpFrame []byte) uint16 {
	var sum uint32
	sum += uint32(binary.BigEndian.Uint16(srcIP[0:2]))
	sum += uint32(binary.BigEndian.Uint16(srcIP[2:4]))
	sum += uint32(binary.BigEndian.Uint16(dstIP[0:2]))
	sum += uint32(binary.BigEndian.Uint16(dstIP[2:4]))
	sum += uint32(17) // IPPROTO_UDP
	sum += uint32(len(udpFrame))

	for i := 0; i+1 < len(udpFrame); i += 2 {
		sum += uint32(binary.BigEndian.Uint16(udpFrame[i : i+2]))
	}
	if len(udpFrame)%2 == 1 {
		sum += uint32(udpFrame[len(udpFrame)-1]) << 8
	}
	for (sum >> 16) != 0 {
		sum = (sum & 0xFFFF) + (sum >> 16)
	}
	cs := ^uint16(sum)
	if cs == 0 {
		return 0xFFFF
	}
	return cs
}
