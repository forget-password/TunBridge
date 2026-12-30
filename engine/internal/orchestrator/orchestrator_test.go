//go:build darwin

package orchestrator

import (
	"bytes"
	"os/exec"
	"strings"
	"testing"

	"tunbridge-helper/internal/dnsmap"
	"tunbridge-helper/internal/portfwd"
	"tunbridge-helper/internal/tunnel"
)

func validateWithPfctl(t *testing.T, label string, rules string) {
	t.Helper()
	if _, err := exec.LookPath("/sbin/pfctl"); err != nil {
		return
	}
	cmd := exec.Command("/sbin/pfctl", "-nf", "-")
	cmd.Stdin = bytes.NewBufferString(rules)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("[%s] pfctl -nf syntax validation failed: %v\nOutput: %s\nRules:\n%s",
			label, err, string(out), rules)
	}
}

func TestComposePFRulesAcrossCapabilityModes(t *testing.T) {
	vpnSpec := DesiredSpec{
		Mode:            ModeVpn,
		BridgeIf:        "bridge100",
		BridgeSubnet:    "192.168.2.0/24",
		UpstreamIf:      "en7",
		SocksPort:       7897,
		BlockIPv6:       true,
		EnableLanCollab: true,
		ClientPolicies: []tunnel.ClientPolicy{
			{IP: "192.168.2.9", Blocked: true},
			{IP: "192.168.2.3", RoutingMode: tunnel.ClientRouteDirect, RxLimitKbps: 2048},
		},
		PortForwards: []portfwd.Rule{
			{ID: "p1", Protocol: "tcp", ListenPort: 8080, TargetIP: "192.168.2.2", TargetPort: 8080, Enabled: true},
			{ID: "p2", Protocol: "both", ListenPort: 9000, TargetIP: "192.168.2.2", TargetPort: 9000, Enabled: true},
		},
		CustomDNSRules: []dnsmap.CustomRule{
			{ID: "d1", Domain: "api.local", Type: dnsmap.RuleTypeHosts, Target: "192.168.99.10", Enabled: true},
		},
	}
	vpnCaps, _, _ := buildCapabilitiesForSpec(vpnSpec)
	vpnRules := ComposePFRules(vpnSpec, vpnCaps)
	for _, mustContain := range []string{
		`no rdr on $bridge_if inet from 192.168.2.9 to any`,
		`block drop quick on $bridge_if inet from 192.168.2.9 to any`,
		`pass in quick on $upstream_if inet proto tcp from any to any port = 8080 keep state`,
		`pass in quick on $upstream_if inet proto { tcp, udp } from any to any port = 9000 keep state`,
		`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> 10.255.255.2 port 53`,
		`route-to ($utun_h 10.255.255.2)`,
		`block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`,
	} {
		if !strings.Contains(vpnRules, mustContain) {
			t.Fatalf("VPN rules missing %q:\n%s", mustContain, vpnRules)
		}
	}
	// Ensure no rdr override precedes subnet-wide rdr pass
	if strings.Index(vpnRules, "no rdr on $bridge_if inet from 192.168.2.9") >
		strings.Index(vpnRules, "rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net") {
		t.Fatalf("client translation override MUST precede subnet translation:\n%s", vpnRules)
	}
	validateWithPfctl(t, "ModeVpn+Policies+PortFwd", vpnRules)

	// Test DirectBypass mode with selective per-device VPN + rate limit + blacklist + custom DNS
	directSpec := DesiredSpec{
		Mode:            ModeDirectBypass,
		BridgeIf:        "bridge100",
		BridgeSubnet:    "192.168.2.0/24",
		UpstreamIf:      "en7",
		UpstreamGw:      "192.168.99.254",
		SocksPort:       7897,
		EnableLanCollab: true,
		ClientPolicies: []tunnel.ClientPolicy{
			{IP: "192.168.2.8", Blocked: true},
			{IP: "192.168.2.5", RoutingMode: tunnel.ClientRouteVpn},
			{IP: "192.168.2.6", RoutingMode: tunnel.ClientRouteFollow, RxLimitKbps: 1024},
		},
		CustomDNSRules: []dnsmap.CustomRule{
			{ID: "d2", Domain: "*.ads.com", Type: dnsmap.RuleTypeBlock, Enabled: true},
		},
	}
	directCaps, _, _ := buildCapabilitiesForSpec(directSpec)
	directRules := ComposePFRules(directSpec, directCaps)
	for _, mustContain := range []string{
		`no nat on $upstream_if from 192.168.2.5 to any`,
		`pass in quick on $bridge_if route-to ($utun_h 10.255.255.2) inet proto { tcp, udp, icmp } from 192.168.2.5 to ! $hotspot_net tag HOTSPOT_CLIENT keep state`,
		`pass in quick on $bridge_if route-to ($utun_h 10.255.255.2) inet proto { tcp, udp, icmp } from 192.168.2.6 to ! $hotspot_net keep state`,
		`nat on $upstream_if inet from $hotspot_net to any -> ($upstream_if)`,
		`route-to ($upstream_if $upstream_gw)`,
	} {
		if !strings.Contains(directRules, mustContain) {
			t.Fatalf("DirectBypass selective rules missing %q:\n%s", mustContain, directRules)
		}
	}
	// Per-device `no nat` MUST precede subnet `nat on $upstream_if`!
	if strings.Index(directRules, "no nat on $upstream_if from 192.168.2.5") >
		strings.Index(directRules, "nat on $upstream_if inet from $hotspot_net") {
		t.Fatalf("per-device no nat MUST precede subnet nat:\n%s", directRules)
	}
	// Per-device route-to $utun_h MUST precede subnet route-to ($upstream_if $upstream_gw)!
	if strings.Index(directRules, "from 192.168.2.5 to ! $hotspot_net") >
		strings.Index(directRules, "route-to ($upstream_if $upstream_gw)") {
		t.Fatalf("per-device filter route MUST precede subnet filter route:\n%s", directRules)
	}
	validateWithPfctl(t, "ModeDirectBypass+SelectiveUtun", directRules)
}
