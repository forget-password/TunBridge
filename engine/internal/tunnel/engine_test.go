//go:build darwin

package tunnel

import (
	"context"
	"net"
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
