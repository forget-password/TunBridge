//go:build darwin

package tunnel

import (
	"context"
	"fmt"
	"net"
	"net/netip"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const directDialTimeout = 4 * time.Second

func bindControlForInterface(ifName string) func(network, address string, c syscall.RawConn) error {
	if ifName == "" {
		return nil
	}
	iface, err := net.InterfaceByName(ifName)
	if err != nil || iface.Index <= 0 {
		return nil
	}
	idx := iface.Index
	return func(network, address string, c syscall.RawConn) error {
		var sockErr error
		err := c.Control(func(fd uintptr) {
			switch network {
			case "tcp6", "udp6":
				sockErr = unix.SetsockoptInt(int(fd), unix.IPPROTO_IPV6, unix.IPV6_BOUND_IF, idx)
			default:
				sockErr = unix.SetsockoptInt(int(fd), unix.IPPROTO_IP, unix.IP_BOUND_IF, idx)
			}
		})
		if err != nil {
			return err
		}
		return sockErr
	}
}

// DialDirectTCP dials a target destination directly bound to the physical upstream
// interface (IP_BOUND_IF), bypassing host Clash/Mihomo utun split routes.
func DialDirectTCP(ctx context.Context, upstreamIf string, dstIP netip.Addr, dstPort uint16) (net.Conn, error) {
	dialer := net.Dialer{
		Timeout: directDialTimeout,
		Control: bindControlForInterface(upstreamIf),
	}
	target := net.JoinHostPort(dstIP.String(), fmt.Sprintf("%d", dstPort))
	conn, err := dialer.DialContext(ctx, "tcp", target)
	if err == nil {
		if tc, ok := conn.(*net.TCPConn); ok {
			_ = tc.SetNoDelay(true)
			_ = tc.SetKeepAlive(true)
			_ = tc.SetKeepAlivePeriod(30 * time.Second)
		}
	}
	return conn, err
}

// ServeDirectUDPSession maintains a full-duplex multi-packet direct UDP session
// bound to upstreamIf via IP_BOUND_IF (supporting QUIC/HTTP3 & UDP games).
func ServeDirectUDPSession(
	ctx context.Context,
	clientConn net.Conn,
	firstPayload []byte,
	upstreamIf string,
	dstIP netip.Addr,
	dstPort uint16,
	txBucket *tokenBucket,
	rxBucket *tokenBucket,
	txCounter *atomic.Uint64,
	rxCounter *atomic.Uint64,
) error {
	dialer := net.Dialer{
		Timeout: directDialTimeout,
		Control: bindControlForInterface(upstreamIf),
	}
	target := net.JoinHostPort(dstIP.String(), fmt.Sprintf("%d", dstPort))
	upConn, err := dialer.DialContext(ctx, "udp", target)
	if err != nil {
		return err
	}
	defer upConn.Close()

	sendOut := func(payload []byte) error {
		if txBucket != nil {
			if wErr := txBucket.WaitN(ctx, len(payload)); wErr != nil {
				return wErr
			}
		}
		if txCounter != nil {
			txCounter.Add(uint64(len(payload)))
		}
		_ = upConn.SetWriteDeadline(time.Now().Add(4 * time.Second))
		_, wErr := upConn.Write(payload)
		return wErr
	}

	if len(firstPayload) > 0 {
		if err := sendOut(firstPayload); err != nil {
			return err
		}
	}

	var closeOnce sync.Once
	stopBoth := func() {
		closeOnce.Do(func() {
			_ = upConn.SetDeadline(time.Now())
			_ = clientConn.SetDeadline(time.Now())
		})
	}

	var wg sync.WaitGroup
	wg.Add(2)

	go func() {
		defer wg.Done()
		defer stopBoth()
		bufPtr := packetBufPool.Get().(*[]byte)
		defer packetBufPool.Put(bufPtr)
		buf := *bufPtr
		for {
			_ = upConn.SetReadDeadline(time.Now().Add(udpSessionIdle))
			n, rErr := upConn.Read(buf)
			if rErr != nil {
				return
			}
			if n > 0 {
				if rxBucket != nil {
					if wErr := rxBucket.WaitN(ctx, n); wErr != nil {
						return
					}
				}
				if rxCounter != nil {
					rxCounter.Add(uint64(n))
				}
				_ = clientConn.SetWriteDeadline(time.Now().Add(4 * time.Second))
				if _, wErr := clientConn.Write(buf[:n]); wErr != nil {
					return
				}
			}
		}
	}()

	go func() {
		defer wg.Done()
		defer stopBoth()
		bufPtr := packetBufPool.Get().(*[]byte)
		defer packetBufPool.Put(bufPtr)
		buf := *bufPtr
		for {
			if ctx.Err() != nil {
				return
			}
			_ = clientConn.SetReadDeadline(time.Now().Add(udpSessionIdle))
			n, rErr := clientConn.Read(buf)
			if rErr != nil {
				return
			}
			if n > 0 {
				if wErr := sendOut(buf[:n]); wErr != nil {
					return
				}
			}
		}
	}()

	wg.Wait()
	return nil
}

// QueryDNSOverInterface forwards a raw DNS query packet directly out upstreamIf.
func QueryDNSOverInterface(upstreamIf string, serverAddr string, query []byte) ([]byte, error) {
	dialer := net.Dialer{
		Timeout: 2500 * time.Millisecond,
		Control: bindControlForInterface(upstreamIf),
	}
	conn, err := dialer.Dial("udp", serverAddr)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(2500 * time.Millisecond))

	if _, err := conn.Write(query); err != nil {
		return nil, err
	}
	buf := make([]byte, 4096)
	n, err := conn.Read(buf)
	if err != nil {
		return nil, err
	}
	return buf[:n], nil
}
