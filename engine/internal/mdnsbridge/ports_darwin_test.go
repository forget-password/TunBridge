//go:build darwin

package mdnsbridge

import (
	"net"
	"testing"
)

func TestDiscoverMdnsAppUnicastPortsSmoke(t *testing.T) {
	// Smoke-test libproc discovery against loopback/local IPv4 interfaces without error.
	ifaces, err := net.Interfaces()
	if err != nil {
		t.Fatalf("net.Interfaces failed: %v", err)
	}
	for _, ifi := range ifaces {
		ip, ok := interfaceIPv4(ifi.Name)
		if !ok {
			continue
		}
		ports := DiscoverMdnsAppUnicastPorts(ip)
		for _, p := range ports {
			if p == 0 {
				t.Fatalf("unexpected port 0 on %s", ifi.Name)
			}
		}
	}
}
