//go:build darwin

package tunnel

import (
	"context"
	"fmt"
	"net"
	"net/netip"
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
	return dialer.DialContext(ctx, "tcp", target)
}

// RelayDirectUDP sends one UDP datagram directly out upstreamIf and reads the reply.
func RelayDirectUDP(upstreamIf string, dstIP netip.Addr, dstPort uint16, payload []byte) ([]byte, error) {
	dialer := net.Dialer{
		Timeout: directDialTimeout,
		Control: bindControlForInterface(upstreamIf),
	}
	target := net.JoinHostPort(dstIP.String(), fmt.Sprintf("%d", dstPort))
	conn, err := dialer.Dial("udp", target)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(4 * time.Second))

	if _, err := conn.Write(payload); err != nil {
		return nil, err
	}
	buf := make([]byte, 4096)
	n, err := conn.Read(buf)
	if err != nil {
		return nil, err
	}
	return buf[:n], nil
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
