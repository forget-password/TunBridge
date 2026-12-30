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
	// Balanced memory ceiling for gVisor netstack multi-stream mobile TCP/QUIC buffers
	// without GC assist thrashing (still 0 processes / 0 RAM when idle via launchd).
	debug.SetGCPercent(100)
	debug.SetMemoryLimit(48 * 1024 * 1024)

	var socketPath string
	flag.StringVar(&socketPath, "socket", "", "Unix domain socket path (omit to use launchd Socket Activation)")
	flag.Parse()

	orch := orchestrator.New()
	if err := daemon.Serve(socketPath, orch); err != nil {
		fmt.Fprintf(os.Stderr, "%v\n", err)
		os.Exit(1)
	}
}
