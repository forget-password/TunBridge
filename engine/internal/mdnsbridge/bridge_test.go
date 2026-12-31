package mdnsbridge

import (
	"encoding/binary"
	"runtime"
	"testing"

	"golang.org/x/sys/unix"
)

func TestInspectCollaborationPacketAllowlist(t *testing.T) {
	// 1. Standard _lyra-mdns._udp.local PTR query -> allowed, isResponse=false
	query := BuildLyraPtrQuery(false)
	allowed, isResp, key := InspectCollaborationPacket(query)
	if !allowed || isResp || key != "_lyra-mdns._udp.local" {
		t.Fatalf("expected lyra query allowed=true isResp=false, got allowed=%v isResp=%v key=%q", allowed, isResp, key)
	}

	// 2. Simulated Xiaomi 10S _lyra-mdns._udp.local response with compressed name pointer (0xC0 0x0C)
	resp := []byte{
		0x00, 0x00,
		0x84, 0x00, // QR=1, AA=1
		0x00, 0x00, // QD=0
		0x00, 0x01, // AN=1
		0x00, 0x00,
		0x00, 0x01, // AR=1 (A record)
		// Answer 1: _lyra-mdns._udp.local PTR -> 3358C11B._lyra-mdns._udp.local (compressed)
		0x0a, '_', 'l', 'y', 'r', 'a', '-', 'm', 'd', 'n', 's',
		0x04, '_', 'u', 'd', 'p',
		0x05, 'l', 'o', 'c', 'a', 'l',
		0x00,
		0x00, 0x0c, // TYPE = PTR
		0x00, 0x01, // CLASS = IN
		0x00, 0x00, 0x11, 0x94, // TTL
		0x00, 0x0b, // RDLENGTH = 11 (1+8 + 2-byte pointer)
		0x08, '3', '3', '5', '8', 'C', '1', '1', 'B',
		0xc0, 0x0c, // pointer to offset 12 (_lyra-mdns._udp.local)
		// Additional 1: 3358C11B.local A 192.168.2.2
		0x08, '3', '3', '5', '8', 'C', '1', '1', 'B',
		0xc0, 0x1c, // pointer to offset 28 (.local)
		0x00, 0x01, // TYPE = A
		0x80, 0x01, // CLASS = IN | cache-flush
		0x00, 0x00, 0x00, 0x78,
		0x00, 0x04,
		192, 168, 2, 2,
	}
	allowed, isResp, key = InspectCollaborationPacket(resp)
	if !allowed || !isResp || key != "_lyra-mdns._udp.local" {
		t.Fatalf("expected lyra response allowed=true isResp=true, got allowed=%v isResp=%v key=%q", allowed, isResp, key)
	}

	// 3. Unrelated office SMB / macOS hostname mDNS packet -> MUST be rejected
	smbQuery := []byte{
		0x00, 0x00, 0x00, 0x00,
		0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
		0x04, '_', 's', 'm', 'b',
		0x04, '_', 't', 'c', 'p',
		0x05, 'l', 'o', 'c', 'a', 'l',
		0x00,
		0x00, 0x0c, 0x00, 0x01,
	}
	if ok, _, _ := InspectCollaborationPacket(smbQuery); ok {
		t.Fatalf("expected _smb._tcp.local packet to be rejected by allowlist")
	}

	// 4. Malformed self-referential compression pointer loop -> MUST return false without hanging
	cyclic := []byte{
		0x00, 0x00, 0x00, 0x00,
		0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
		0xc0, 0x0c, // points to itself at offset 12
		0x00, 0x0c, 0x00, 0x01,
	}
	if ok, _, _ := InspectCollaborationPacket(cyclic); ok {
		t.Fatalf("expected cyclic DNS compression pointer to be rejected safely")
	}
}

func TestWithUnicastResponseBit(t *testing.T) {
	q := BuildLyraPtrQuery(false)
	if binary.BigEndian.Uint16(q[len(q)-2:]) != 0x0001 {
		t.Fatalf("expected initial QCLASS=0x0001")
	}
	qu := WithUnicastResponseBit(q)
	if binary.BigEndian.Uint16(qu[len(qu)-2:]) != 0x8001 {
		t.Fatalf("expected QCLASS with QU bit 0x8001, got 0x%04x", binary.BigEndian.Uint16(qu[len(qu)-2:]))
	}
	// Original slice must remain unmodified
	if binary.BigEndian.Uint16(q[len(q)-2:]) != 0x0001 {
		t.Fatalf("WithUnicastResponseBit mutated input slice")
	}
}

func TestBuildRawIPv4UDPChecksumsAndByteOrder(t *testing.T) {
	src := [4]byte{192, 168, 2, 2}
	dst := [4]byte{192, 168, 99, 138}
	payload := BuildLyraPtrQuery(true)

	pkt := BuildRawIPv4UDP(src, dst, 5353, 51820, payload)
	expectedLen := 20 + 8 + len(payload)
	if len(pkt) != expectedLen {
		t.Fatalf("expected total len %d, got %d", expectedLen, len(pkt))
	}

	if runtime.GOOS == "darwin" {
		if got := binary.NativeEndian.Uint16(pkt[2:4]); int(got) != expectedLen {
			t.Fatalf("expected Darwin host-order ip_len=%d, got %d", expectedLen, got)
		}
	}

	// Verify IPv4 header checksum validates to 0 when ip_len/ip_off are in canonical big-endian
	var canonicalHdr [20]byte
	copy(canonicalHdr[:], pkt[:20])
	binary.BigEndian.PutUint16(canonicalHdr[2:4], uint16(expectedLen))
	binary.BigEndian.PutUint16(canonicalHdr[6:8], 0)
	if rem := ipv4Checksum(canonicalHdr[:]); rem != 0 {
		t.Fatalf("expected IPv4 header checksum validation remainder 0, got 0x%04x", rem)
	}

	// Verify UDP checksum validates to 0xFFFF (one's complement zero before inversion)
	udpFrame := pkt[20:]
	if binary.BigEndian.Uint16(udpFrame[0:2]) != 5353 || binary.BigEndian.Uint16(udpFrame[2:4]) != 51820 {
		t.Fatalf("unexpected UDP ports in header")
	}
	var zeroedUDP = make([]byte, len(udpFrame))
	copy(zeroedUDP, udpFrame)
	binary.BigEndian.PutUint16(zeroedUDP[6:8], 0)
	expectedCS := udpChecksum(src, dst, zeroedUDP)
	gotCS := binary.BigEndian.Uint16(udpFrame[6:8])
	if gotCS != expectedCS || gotCS == 0 {
		t.Fatalf("UDP checksum mismatch: got 0x%04x, want 0x%04x", gotCS, expectedCS)
	}
}

func TestRecvUDPPacketWithDstAndSpecificBindDemux(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("darwin specific socket demux test")
	}

	// Verify IP_RECVDSTADDR extracts exact destination IPv4 address
	rxFD, err := unix.Socket(unix.AF_INET, unix.SOCK_DGRAM, unix.IPPROTO_UDP)
	if err != nil {
		t.Fatalf("open rxFD: %v", err)
	}
	defer unix.Close(rxFD)
	_ = unix.SetsockoptInt(rxFD, unix.SOL_SOCKET, unix.SO_REUSEADDR, 1)
	_ = unix.SetsockoptInt(rxFD, unix.SOL_SOCKET, unix.SO_REUSEPORT, 1)
	if err := unix.SetsockoptInt(rxFD, unix.IPPROTO_IP, unix.IP_RECVDSTADDR, 1); err != nil {
		t.Fatalf("set IP_RECVDSTADDR: %v", err)
	}
	if err := unix.Bind(rxFD, &unix.SockaddrInet4{Port: 0}); err != nil {
		t.Fatalf("bind rxFD: %v", err)
	}
	sa, err := unix.Getsockname(rxFD)
	if err != nil {
		t.Fatalf("getsockname: %v", err)
	}
	port := sa.(*unix.SockaddrInet4).Port

	// Bind a second socket specifically to 127.0.0.1:port (mirroring txFD on 192.168.2.1:5353)
	txFD, err := unix.Socket(unix.AF_INET, unix.SOCK_DGRAM, unix.IPPROTO_UDP)
	if err != nil {
		t.Fatalf("open txFD: %v", err)
	}
	defer unix.Close(txFD)
	_ = unix.SetsockoptInt(txFD, unix.SOL_SOCKET, unix.SO_REUSEADDR, 1)
	_ = unix.SetsockoptInt(txFD, unix.SOL_SOCKET, unix.SO_REUSEPORT, 1)
	if err := unix.SetsockoptInt(txFD, unix.IPPROTO_IP, unix.IP_RECVDSTADDR, 1); err != nil {
		t.Fatalf("set txFD IP_RECVDSTADDR: %v", err)
	}
	lo := [4]byte{127, 0, 0, 1}
	if err := unix.Bind(txFD, &unix.SockaddrInet4{Port: port, Addr: lo}); err != nil {
		t.Fatalf("bind txFD: %v", err)
	}

	// Send unicast query reply to 127.0.0.1:port -> Darwin demuxes to specific-bound txFD
	senderFD, err := unix.Socket(unix.AF_INET, unix.SOCK_DGRAM, unix.IPPROTO_UDP)
	if err != nil {
		t.Fatalf("open senderFD: %v", err)
	}
	defer unix.Close(senderFD)
	payload := BuildLyraPtrQuery(false)
	if err := unix.Sendto(senderFD, payload, 0, &unix.SockaddrInet4{Port: port, Addr: lo}); err != nil {
		t.Fatalf("sendto: %v", err)
	}

	buf := make([]byte, 256)
	oob := make([]byte, 128)
	n, dstIP, hasDst, _, err := recvUDPPacketWithDst(txFD, buf, oob)
	if err != nil {
		t.Fatalf("recvUDPPacketWithDst on txFD: %v", err)
	}
	if n != len(payload) || !hasDst || dstIP != lo {
		t.Fatalf("unexpected recv result: n=%d hasDst=%v dstIP=%v", n, hasDst, dstIP)
	}
}
