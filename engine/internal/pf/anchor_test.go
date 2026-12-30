package pf

import (
	"bytes"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"testing"
)

func assertPfSyntaxValid(t *testing.T, rules string) {
	t.Helper()
	if runtime.GOOS != "darwin" {
		return
	}
	if _, err := os.Stat("/sbin/pfctl"); err != nil {
		return
	}
	cmd := exec.Command("/sbin/pfctl", "-nf", "-")
	cmd.Stdin = bytes.NewBufferString(rules)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("pfctl -nf rejected rules: %v\nOutput:\n%s\nRules:\n%s", err, string(out), rules)
	}
}

func TestGenerateRulesFailClosed(t *testing.T) {
	rules := GenerateRules(RuleConfig{
		UpstreamIf:   "lo0",
		BridgeIf:     "lo0",
		BridgeSubnet: "192.168.2.0/24",
		UtunIf:       "lo0",
		UtunPeerIP:   "10.255.255.2",
		BlockIPv6:    true,
	})

	assertPfSyntaxValid(t, rules)

	requiredSnippets := []string{
		`upstream_if = "lo0"`,
		`bridge_if = "lo0"`,
		`utun_h = "lo0"`,
		`no nat on $upstream_if from $hotspot_net to any`,
		`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> 10.255.255.2 port 53`,
		`pass quick on $bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state`,
		`block return-icmp6 in quick on $bridge_if inet6 all tag HOTSPOT_CLIENT`,
		`pass quick on $bridge_if inet from { $hotspot_net, ($upstream_if) } to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 } no state`,
		`route-to ($utun_h 10.255.255.2)`,
		`pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`,
		`block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`,
	}
	for _, s := range requiredSnippets {
		if !strings.Contains(rules, s) {
			t.Errorf("expected generated PF rules to contain %q", s)
		}
	}

	// Ensure LAN multicast/mDNS exemption precedes route-to so mDNS (224.0.0.251:5353) is never hijacked into utun.
	lanPassIdx := strings.Index(rules, `to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 }`)
	routeToIdx := strings.Index(rules, `route-to ($utun_h 10.255.255.2)`)
	if lanPassIdx < 0 || routeToIdx < 0 || lanPassIdx >= routeToIdx {
		t.Fatalf("expected LAN/multicast pass rule (%d) to appear before route-to (%d)", lanPassIdx, routeToIdx)
	}
}

func TestGenerateDirectBypassRules(t *testing.T) {
	rules := GenerateDirectBypassRules(DirectRuleConfig{
		UpstreamIf:   "lo0",
		UpstreamGw:   "127.0.0.1",
		BridgeIf:     "lo0",
		BridgeSubnet: "192.168.2.0/24",
	})

	assertPfSyntaxValid(t, rules)

	requiredSnippets := []string{
		`upstream_if = "lo0"`,
		`upstream_gw = "127.0.0.1"`,
		`bridge_if = "lo0"`,
		`hotspot_net = "192.168.2.0/24"`,
		`nat on $upstream_if inet from $hotspot_net to any -> ($upstream_if)`,
		`pass quick on $bridge_if inet from { $hotspot_net, ($upstream_if) } to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 } no state`,
		`pass quick on $bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state`,
		`route-to ($upstream_if $upstream_gw) inet from $hotspot_net to ! $hotspot_net keep state`,
		`pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`,
	}
	for _, s := range requiredSnippets {
		if !strings.Contains(rules, s) {
			t.Errorf("expected direct bypass PF rules to contain %q", s)
		}
	}
}

func TestGenerateLanBridgeRules(t *testing.T) {
	rules := GenerateLanBridgeRules(LanBridgeRuleConfig{
		UpstreamIf:   "lo0",
		BridgeIf:     "lo0",
		BridgeSubnet: "192.168.2.0/24",
	})

	assertPfSyntaxValid(t, rules)

	want := `pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`
	if !strings.Contains(rules, want) {
		t.Fatalf("expected lan bridge PF rules to contain %q", want)
	}
}
