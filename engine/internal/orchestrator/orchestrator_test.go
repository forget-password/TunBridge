//go:build darwin

package orchestrator

import (
	"bytes"
	"os"
	"os/exec"
	"strings"
	"testing"
)

func assertValidPF(t *testing.T, rules string) {
	t.Helper()
	if _, err := os.Stat("/sbin/pfctl"); err != nil {
		return
	}
	cmd := exec.Command("/sbin/pfctl", "-nf", "-")
	cmd.Stdin = bytes.NewBufferString(rules)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("pfctl -nf rejected composed capability rules: %v\n%s\nRules:\n%s", err, string(out), rules)
	}
}

func TestComposePFRulesAcrossCapabilityModes(t *testing.T) {
	specs := []DesiredSpec{
		{
			Mode:            ModeVpn,
			BridgeIf:        "lo0",
			BridgeSubnet:    "192.168.2.0/24",
			UpstreamIf:      "lo0",
			SocksPort:       7897,
			BlockIPv6:       true,
			EnableLanCollab: true,
		},
		{
			Mode:            ModeDirectBypass,
			BridgeIf:        "lo0",
			BridgeSubnet:    "192.168.2.0/24",
			UpstreamIf:      "lo0",
			UpstreamGw:      "127.0.0.1",
			EnableLanCollab: true,
		},
		{
			Mode:            ModeLanBridge,
			BridgeIf:        "lo0",
			BridgeSubnet:    "192.168.2.0/24",
			UpstreamIf:      "lo0",
			EnableLanCollab: true,
		},
	}

	for _, spec := range specs {
		caps, _ := buildCapabilitiesForSpec(spec)
		rules := ComposePFRules(spec, caps)
		assertValidPF(t, rules)
		if !strings.Contains(rules, `route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`) {
			t.Fatalf("mode %s missing cross-NIC outbound route-to rule:\n%s", spec.Mode, rules)
		}
	}
}
