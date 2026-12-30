package tunnel

import (
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"
)

const (
	socksDialTimeout = 4 * time.Second
	udpSessionIdle   = 30 * time.Second
)

// ProbeSocks5 performs an RFC 1928 no-auth greeting check against 127.0.0.1:port.
func ProbeSocks5(port int) error {
	if port <= 0 || port > 65535 {
		return fmt.Errorf("invalid socks5 port: %d", port)
	}
	conn, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", port), 1500*time.Millisecond)
	if err != nil {
		return err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(1500 * time.Millisecond))

	if _, err := conn.Write([]byte{0x05, 0x01, 0x00}); err != nil {
		return err
	}
	var reply [2]byte
	if _, err := io.ReadFull(conn, reply[:]); err != nil {
		return err
	}
	if reply[0] != 0x05 || reply[1] != 0x00 {
		return fmt.Errorf("unexpected socks5 greeting reply: %x", reply)
	}
	return nil
}

// DialSocks5TCP connects to a target host (domain or IPv4) and port via 127.0.0.1:socksPort.
func DialSocks5TCP(socksPort int, domain string, ip netip.Addr, dstPort uint16) (net.Conn, error) {
	conn, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", socksPort), socksDialTimeout)
	if err != nil {
		return nil, err
	}
	if tc, ok := conn.(*net.TCPConn); ok {
		_ = tc.SetNoDelay(true)
		_ = tc.SetKeepAlive(true)
		_ = tc.SetKeepAlivePeriod(30 * time.Second)
	}
	_ = conn.SetDeadline(time.Now().Add(socksDialTimeout))

	if _, err := conn.Write([]byte{0x05, 0x01, 0x00}); err != nil {
		_ = conn.Close()
		return nil, err
	}
	var greetingReply [2]byte
	if _, err := io.ReadFull(conn, greetingReply[:]); err != nil {
		_ = conn.Close()
		return nil, err
	}
	if greetingReply[0] != 0x05 || greetingReply[1] != 0x00 {
		_ = conn.Close()
		return nil, errors.New("socks5 auth negotiation failed")
	}

	req := make([]byte, 0, 6+len(domain)+4)
	req = append(req, 0x05, 0x01, 0x00) // VER, CMD=CONNECT, RSV
	if domain != "" && len(domain) <= 255 {
		req = append(req, 0x03, byte(len(domain)))
		req = append(req, domain...)
	} else if ip.Is4() {
		ip4 := ip.As4()
		req = append(req, 0x01)
		req = append(req, ip4[:]...)
	} else if ip.Is6() {
		ip6 := ip.As16()
		req = append(req, 0x04)
		req = append(req, ip6[:]...)
	} else {
		_ = conn.Close()
		return nil, errors.New("invalid target address")
	}
	req = binary.BigEndian.AppendUint16(req, dstPort)

	if _, err := conn.Write(req); err != nil {
		_ = conn.Close()
		return nil, err
	}

	var respHdr [4]byte
	if _, err := io.ReadFull(conn, respHdr[:]); err != nil {
		_ = conn.Close()
		return nil, err
	}
	if respHdr[0] != 0x05 || respHdr[1] != 0x00 {
		_ = conn.Close()
		return nil, fmt.Errorf("socks5 connect rejected: rep=0x%02x", respHdr[1])
	}
	if err := discardSocksAddr(conn, respHdr[3]); err != nil {
		_ = conn.Close()
		return nil, err
	}

	_ = conn.SetDeadline(time.Time{})
	return conn, nil
}

// ServeSocks5UDPSession maintains a full-duplex multi-packet SOCKS5 UDP ASSOCIATE
// session (essential for QUIC / HTTP3, WebRTC, and gaming) until idle timeout or cancellation.
func ServeSocks5UDPSession(
	ctx context.Context,
	clientConn net.Conn,
	firstPayload []byte,
	socksPort int,
	domain string,
	ip netip.Addr,
	dstPort uint16,
	txBucket *tokenBucket,
	rxBucket *tokenBucket,
	txCounter *atomic.Uint64,
	rxCounter *atomic.Uint64,
) error {
	ctrlConn, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", socksPort), socksDialTimeout)
	if err != nil {
		return err
	}
	defer ctrlConn.Close()
	_ = ctrlConn.SetDeadline(time.Now().Add(socksDialTimeout))

	if _, err := ctrlConn.Write([]byte{0x05, 0x01, 0x00}); err != nil {
		return err
	}
	var greet [2]byte
	if _, err := io.ReadFull(ctrlConn, greet[:]); err != nil {
		return err
	}
	if greet[0] != 0x05 || greet[1] != 0x00 {
		return errors.New("socks5 udp auth failed")
	}

	if _, err := ctrlConn.Write([]byte{0x05, 0x03, 0x00, 0x01, 0, 0, 0, 0, 0, 0}); err != nil {
		return err
	}
	var hdr [4]byte
	if _, err := io.ReadFull(ctrlConn, hdr[:]); err != nil {
		return err
	}
	if hdr[0] != 0x05 || hdr[1] != 0x00 {
		return fmt.Errorf("socks5 udp associate rejected: rep=0x%02x", hdr[1])
	}

	relayHost, relayPort, err := readSocksAddr(ctrlConn, hdr[3])
	if err != nil {
		return err
	}
	_ = ctrlConn.SetDeadline(time.Time{})
	if relayHost == "0.0.0.0" || relayHost == "::" || relayHost == "" {
		relayHost = "127.0.0.1"
	}

	udpConn, err := net.DialUDP("udp", nil, &net.UDPAddr{
		IP:   net.ParseIP(relayHost),
		Port: int(relayPort),
	})
	if err != nil {
		return err
	}
	defer udpConn.Close()

	socksHdr, err := buildSocksUDPHeader(domain, ip, dstPort)
	if err != nil {
		return err
	}

	sendToRelay := func(payload []byte) error {
		if txBucket != nil {
			if wErr := txBucket.WaitN(ctx, len(payload)); wErr != nil {
				return wErr
			}
		}
		if txCounter != nil {
			txCounter.Add(uint64(len(payload)))
		}
		pkt := make([]byte, len(socksHdr)+len(payload))
		copy(pkt, socksHdr)
		copy(pkt[len(socksHdr):], payload)
		_ = udpConn.SetWriteDeadline(time.Now().Add(4 * time.Second))
		_, wErr := udpConn.Write(pkt)
		return wErr
	}

	if len(firstPayload) > 0 {
		if err := sendToRelay(firstPayload); err != nil {
			return err
		}
	}

	doneCh := make(chan struct{})
	var closeOnce sync.Once
	stopBoth := func() {
		closeOnce.Do(func() {
			close(doneCh)
			_ = udpConn.SetDeadline(time.Now())
			_ = clientConn.SetDeadline(time.Now())
			_ = ctrlConn.SetDeadline(time.Now())
		})
	}

	var wg sync.WaitGroup
	wg.Add(3)

	// Watch control TCP connection & parent context
	go func() {
		defer wg.Done()
		defer stopBoth()
		var one [1]byte
		_, _ = ctrlConn.Read(one[:])
	}()

	// Upstream UDP relay -> Hotspot client
	go func() {
		defer wg.Done()
		defer stopBoth()
		bufPtr := packetBufPool.Get().(*[]byte)
		defer packetBufPool.Put(bufPtr)
		buf := *bufPtr
		for {
			_ = udpConn.SetReadDeadline(time.Now().Add(udpSessionIdle))
			n, rErr := udpConn.Read(buf)
			if rErr != nil {
				return
			}
			rawPayload, pErr := stripSocksUDPHeader(buf[:n])
			if pErr != nil || len(rawPayload) == 0 {
				continue
			}
			if rxBucket != nil {
				if wErr := rxBucket.WaitN(ctx, len(rawPayload)); wErr != nil {
					return
				}
			}
			if rxCounter != nil {
				rxCounter.Add(uint64(len(rawPayload)))
			}
			_ = clientConn.SetWriteDeadline(time.Now().Add(4 * time.Second))
			if _, wErr := clientConn.Write(rawPayload); wErr != nil {
				return
			}
		}
	}()

	// Hotspot client -> Upstream UDP relay
	go func() {
		defer wg.Done()
		defer stopBoth()
		bufPtr := packetBufPool.Get().(*[]byte)
		defer packetBufPool.Put(bufPtr)
		buf := *bufPtr
		for {
			select {
			case <-ctx.Done():
				return
			case <-doneCh:
				return
			default:
			}
			_ = clientConn.SetReadDeadline(time.Now().Add(udpSessionIdle))
			n, rErr := clientConn.Read(buf)
			if rErr != nil {
				return
			}
			if n > 0 {
				if wErr := sendToRelay(buf[:n]); wErr != nil {
					return
				}
			}
		}
	}()

	wg.Wait()
	return nil
}

func buildSocksUDPHeader(domain string, ip netip.Addr, dstPort uint16) ([]byte, error) {
	hdr := make([]byte, 0, 10+len(domain))
	hdr = append(hdr, 0x00, 0x00, 0x00) // RSV, FRAG=0
	if domain != "" && len(domain) <= 255 {
		hdr = append(hdr, 0x03, byte(len(domain)))
		hdr = append(hdr, domain...)
	} else if ip.Is4() {
		ip4 := ip.As4()
		hdr = append(hdr, 0x01)
		hdr = append(hdr, ip4[:]...)
	} else if ip.Is6() {
		ip6 := ip.As16()
		hdr = append(hdr, 0x04)
		hdr = append(hdr, ip6[:]...)
	} else {
		return nil, errors.New("unsupported udp target addr")
	}
	hdr = binary.BigEndian.AppendUint16(hdr, dstPort)
	return hdr, nil
}

func discardSocksAddr(r io.Reader, atyp byte) error {
	_, _, err := readSocksAddr(r, atyp)
	return err
}

func readSocksAddr(r io.Reader, atyp byte) (string, uint16, error) {
	var host string
	switch atyp {
	case 0x01:
		var b [4]byte
		if _, err := io.ReadFull(r, b[:]); err != nil {
			return "", 0, err
		}
		host = net.IP(b[:]).String()
	case 0x03:
		var lenBuf [1]byte
		if _, err := io.ReadFull(r, lenBuf[:]); err != nil {
			return "", 0, err
		}
		dom := make([]byte, int(lenBuf[0]))
		if _, err := io.ReadFull(r, dom); err != nil {
			return "", 0, err
		}
		host = string(dom)
	case 0x04:
		var b [16]byte
		if _, err := io.ReadFull(r, b[:]); err != nil {
			return "", 0, err
		}
		host = net.IP(b[:]).String()
	default:
		return "", 0, fmt.Errorf("unknown socks5 atyp: 0x%02x", atyp)
	}
	var portBuf [2]byte
	if _, err := io.ReadFull(r, portBuf[:]); err != nil {
		return "", 0, err
	}
	return host, binary.BigEndian.Uint16(portBuf[:]), nil
}

func stripSocksUDPHeader(pkt []byte) ([]byte, error) {
	if len(pkt) < 10 {
		return nil, errors.New("socks5 udp reply too short")
	}
	offset := 4
	switch pkt[3] {
	case 0x01:
		offset += 4
	case 0x03:
		if len(pkt) < 5 {
			return nil, errors.New("socks5 udp domain truncated")
		}
		offset += 1 + int(pkt[4])
	case 0x04:
		offset += 16
	default:
		return nil, errors.New("unknown socks5 udp atyp")
	}
	offset += 2
	if offset > len(pkt) {
		return nil, errors.New("socks5 udp header out of bounds")
	}
	return pkt[offset:], nil
}
