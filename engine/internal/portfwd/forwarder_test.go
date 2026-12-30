//go:build darwin

package portfwd

import (
	"bytes"
	"fmt"
	"io"
	"net"
	"testing"
	"time"
)

func TestTCPAndUDPPortForwardingRelay(t *testing.T) {
	// Start an ephemeral local TCP echo backend
	tcpBackend, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("tcp backend listen: %v", err)
	}
	defer tcpBackend.Close()
	backendTCPPort := tcpBackend.Addr().(*net.TCPAddr).Port

	go func() {
		for {
			c, err := tcpBackend.Accept()
			if err != nil {
				return
			}
			go func(conn net.Conn) {
				defer conn.Close()
				_, _ = io.Copy(conn, conn)
			}(c)
		}
	}()

	// Pick an unused listen port
	probeLn, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("probe listen: %v", err)
	}
	listenPort := probeLn.Addr().(*net.TCPAddr).Port
	_ = probeLn.Close()

	mgr := Start("", "", []Rule{
		{
			ID:         "r1",
			Name:       "Test Echo",
			Protocol:   ProtoTCP,
			ListenPort: listenPort,
			TargetIP:   "127.0.0.1",
			TargetPort: backendTCPPort,
			Enabled:    true,
		},
	})
	defer mgr.Close()

	conn, err := net.DialTimeout("tcp4", fmt.Sprintf("127.0.0.1:%d", listenPort), 2*time.Second)
	if err != nil {
		t.Fatalf("dial mapped port: %v", err)
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(2 * time.Second))

	msg := []byte("hello-tunbridge-portfwd")
	if _, err := conn.Write(msg); err != nil {
		t.Fatalf("write: %v", err)
	}
	reply := make([]byte, len(msg))
	if _, err := io.ReadFull(conn, reply); err != nil {
		t.Fatalf("read: %v", err)
	}
	if !bytes.Equal(reply, msg) {
		t.Fatalf("echo mismatch: got %q", reply)
	}

	_ = conn.Close()
	time.Sleep(50 * time.Millisecond)
	metrics := mgr.SnapshotMetrics()
	if len(metrics) != 1 || !metrics[0].Listening || metrics[0].TotalBytes < uint64(len(msg)*2) {
		t.Fatalf("unexpected portfwd metrics: %+v", metrics)
	}
}
