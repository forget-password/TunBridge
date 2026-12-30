//go:build darwin

package daemon

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"

	"tunbridge-helper/internal/launchd"
	"tunbridge-helper/internal/orchestrator"
)

// Serve starts the JSON-lines Unix socket server (via launchd Socket Activation
// or an explicit socketPath), enforces kernel-level EOF owner cleanup, and exits
// automatically to 0 processes when idle in on-demand mode.
func Serve(socketPath string, orch *orchestrator.Orchestrator) error {
	var (
		ln       net.Listener
		err      error
		onDemand bool
	)

	if socketPath != "" {
		_ = os.Remove(socketPath)
		ln, err = net.Listen("unix", socketPath)
		if err != nil {
			return fmt.Errorf("listen %s failed: %w", socketPath, err)
		}
		_ = os.Chmod(socketPath, 0666)
	} else {
		ln, err = launchd.ActivateSocket("Listeners")
		if err != nil {
			return fmt.Errorf("launchd socket activation failed: %w", err)
		}
		onDemand = true
	}
	defer ln.Close()

	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM, syscall.SIGHUP, syscall.SIGQUIT)
	go func() {
		<-sigCh
		orch.Stop()
		os.Exit(0)
	}()

	var connCountMu sync.Mutex
	openConns := 0

	idleExitCh := make(chan struct{}, 1)
	if onDemand {
		go func() {
			timer := time.NewTimer(15 * time.Second)
			defer timer.Stop()
			for {
				select {
				case <-timer.C:
					connCountMu.Lock()
					st := orch.Status(true, "")
					idle := openConns == 0 && !st.Running && st.Mode == string(orchestrator.ModeIdle) && !orch.IsPcapCapturing()
					connCountMu.Unlock()
					if idle {
						orch.Stop()
						os.Exit(0)
					}
					timer.Reset(5 * time.Second)
				case <-idleExitCh:
					timer.Reset(1500 * time.Millisecond)
				}
			}
		}()
	}

	for {
		conn, err := ln.Accept()
		if err != nil {
			orch.Stop()
			return nil
		}
		connCountMu.Lock()
		openConns++
		connCountMu.Unlock()

		go handleConnection(conn, orch, onDemand, &connCountMu, &openConns, idleExitCh)
	}
}

func handleConnection(
	conn net.Conn,
	orch *orchestrator.Orchestrator,
	onDemand bool,
	connCountMu *sync.Mutex,
	openConns *int,
	idleExitCh chan<- struct{},
) {
	defer func() {
		_ = recover()
		// Kernel-level EOF watchdog: if the main Flutter app exits, crashes,
		// or is SIGKILL'd, immediately flush memory PF anchor & destroy capabilities.
		wasOwner := orch.CleanupIfOwner(conn)
		_ = conn.Close()

		connCountMu.Lock()
		*openConns--
		st := orch.Status(true, "")
		shouldExit := onDemand && *openConns == 0 && (wasOwner || (!st.Running && !orch.IsPcapCapturing()))
		connCountMu.Unlock()

		if shouldExit {
			select {
			case idleExitCh <- struct{}{}:
			default:
			}
		}
	}()

	scanner := bufio.NewScanner(conn)
	scanner.Buffer(make([]byte, 64*1024), 512*1024)
	enc := json.NewEncoder(conn)
	for scanner.Scan() {
		var req orchestrator.RequestMsg
		if err := json.Unmarshal(scanner.Bytes(), &req); err != nil {
			_ = enc.Encode(orch.Status(false, "invalid json request"))
			continue
		}
		resp := orch.HandleRequest(req, conn)
		_ = enc.Encode(resp)
	}
}
