//go:build darwin

package main

import (
	"flag"
	"fmt"
	"os"
	"runtime/debug"

	"tunbridge-helper/internal/daemon"
	"tunbridge-helper/internal/orchestrator"
)

func main() {
	// Ultra-low resource footprint caps for Go runtime
	debug.SetMemoryLimit(16 << 20)
	debug.SetGCPercent(50)

	socketPath := flag.String("socket", "", "optional manual unix socket path (overrides launchd socket activation)")
	flag.Parse()

	orch := orchestrator.New()
	if err := daemon.Serve(*socketPath, orch); err != nil {
		fmt.Fprintf(os.Stderr, "%v\n", err)
		os.Exit(1)
	}
}
