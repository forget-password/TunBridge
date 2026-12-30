//go:build darwin

package tunnel

import (
	"context"
	"encoding/binary"
	"io"
	"net"
	"net/netip"
	"testing"
	"time"

	"golang.org/x/sys/unix"
)

func TestUtunReadPacketCancelsWithoutDeadlock(t *testing.T) {
	fds, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_DGRAM, 0)
	if err != nil {
		t.Fatalf("Socketpair failed: %v", err)
	}
	defer unix.Close(fds[1])

	if err := unix.SetNonblock(fds[0], true); err != nil {
		unix.Close(fds[0])
		t.Fatalf("SetNonblock failed: %v", err)
	}

	dev := &UtunDevice{
		Name: "utun-test",
		fd:   fds[0],
	}

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() {
		buf := make([]byte, 2048)
		_, _, readErr := dev.ReadPacket(ctx, buf)
		done <- readErr
	}()

	time.Sleep(50 * time.Millisecond)
	t0 := time.Now()
	cancel()
	_ = dev.Close()

	select {
	case <-done:
		if elapsed := time.Since(t0); elapsed > 400*time.Millisecond {
			t.Fatalf("ReadPacket teardown too slow: %v", elapsed)
		}
	case <-time.After(1 * time.Second):
		t.Fatal("ReadPacket deadlocked after cancel + Close")
	}
}

func TestProbeSocks5SuccessAndFailure(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen failed: %v", err)
	}
	defer ln.Close()

	port := ln.Addr().(*net.TCPAddr).Port
	go func() {
		conn, acceptErr := ln.Accept()
		if acceptErr != nil {
			return
		}
		defer conn.Close()
		var buf [3]byte
		_, _ = conn.Read(buf[:])
		_, _ = conn.Write([]byte{0x05, 0x00})
	}()

	if err := ProbeSocks5(port); err != nil {
		t.Fatalf("expected ProbeSocks5 to succeed on mock server, got: %v", err)
	}

	// Closed port must fail fast
	_ = ln.Close()
	t0 := time.Now()
	if err := ProbeSocks5(port); err == nil {
		t.Fatal("expected ProbeSocks5 to fail on closed port")
	}
	if elapsed := time.Since(t0); elapsed > 500*time.Millisecond {
		t.Fatalf("closed port probe took too long: %v", elapsed)
	}
}


func TestServeSocks5UDPSessionMultiPacketQUICBurst(t *testing.T) {
	// Mock SOCKS5 UDP relay that replies with a 3-packet QUIC ServerHello burst for 1 client packet
	udpRelay, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 0})
	if err != nil {
		t.Fatalf("listen udp relay: %v", err)
	}
	defer udpRelay.Close()
	relayPort := uint16(udpRelay.LocalAddr().(*net.UDPAddr).Port)

	go func() {
		buf := make([]byte, 4096)
		n, clientAddr, rErr := udpRelay.ReadFromUDP(buf)
		if rErr != nil || n < 10 {
			return
		}
		// Reply with 3 distinct UDP packets (simulating QUIC Initial + Handshake + Certs)
		for i := 0; i < 3; i++ {
			var pkt []byte
			pkt = append(pkt, 0x00, 0x00, 0x00, 0x01, 1, 1, 1, 1)
			pkt = binary.BigEndian.AppendUint16(pkt, 443)
			pkt = append(pkt, []byte("quic-burst-pkt")...)
			pkt = append(pkt, byte('1'+i))
			_, _ = udpRelay.WriteToUDP(pkt, clientAddr)
		}
	}()

	tcpLn, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen socks tcp: %v", err)
	}
	defer tcpLn.Close()
	socksPort := tcpLn.Addr().(*net.TCPAddr).Port

	go func() {
		c, aErr := tcpLn.Accept()
		if aErr != nil {
			return
		}
		defer c.Close()
		var greet [3]byte
		_, _ = io.ReadFull(c, greet[:])
		_, _ = c.Write([]byte{0x05, 0x00})
		var req [10]byte
		_, _ = io.ReadFull(c, req[:])
		var resp []byte
		resp = append(resp, 0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1)
		resp = binary.BigEndian.AppendUint16(resp, relayPort)
		_, _ = c.Write(resp)
		time.Sleep(500 * time.Millisecond)
	}()

	clientSide, engineSide := net.Pipe()
	defer clientSide.Close()

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	go func() {
		_ = ServeSocks5UDPSession(
			ctx,
			engineSide,
			[]byte("quic-client-hello"),
			socksPort,
			"www.google.com",
			netip.MustParseAddr("198.19.1.1"),
			443,
			nil,
			nil,
			nil,
			nil,
		)
	}()

	for i := 0; i < 3; i++ {
		_ = clientSide.SetReadDeadline(time.Now().Add(1 * time.Second))
		buf := make([]byte, 128)
		n, rErr := clientSide.Read(buf)
		if rErr != nil {
			t.Fatalf("failed reading burst packet #%d: %v", i+1, rErr)
		}
		want := "quic-burst-pkt" + string(byte('1'+i))
		if string(buf[:n]) != want {
			t.Fatalf("packet #%d mismatch: got %q want %q", i+1, string(buf[:n]), want)
		}
	}
	cancel()
}
