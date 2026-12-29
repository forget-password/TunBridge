package pf

import (
	"strings"
	"testing"
)

func TestGenerateRulesFailClosed(t *testing.T) {
	rules := GenerateRules(RuleConfig{
		UpstreamIf:   "en7",
		BridgeIf:     "bridge100",
		BridgeSubnet: "192.168.2.0/24",
		UtunIf:       "utun9",
		UtunPeerIP:   "10.255.255.2",
		BlockIPv6:    true,
	})

	requiredSnippets := []string{
		`upstream_if = "en7"`,
		`bridge_if = "bridge100"`,
		`utun_h = "utun9"`,
		`no nat on $upstream_if from $hotspot_net to any`,
		`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> 10.255.255.2 port 53`,
		`block return-icmp6 in quick on $bridge_if inet6 from any to ! fe80::/10 tag HOTSPOT_CLIENT`,
		`route-to ($utun_h 10.255.255.2)`,
		`block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`,
	}
	for _, s := range requiredSnippets {
		if !strings.Contains(rules, s) {
			t.Errorf("expected generated PF rules to contain %q", s)
		}
	}
}

func TestGenerateDirectBypassRules(t *testing.T) {
	rules := GenerateDirectBypassRules(DirectRuleConfig{
		UpstreamIf:   "en7",
		UpstreamGw:   "192.168.99.254",
		BridgeIf:     "bridge100",
		BridgeSubnet: "192.168.2.0/24",
	})

	requiredSnippets := []string{
		`upstream_if = "en7"`,
		`upstream_gw = "192.168.99.254"`,
		`bridge_if = "bridge100"`,
		`hotspot_net = "192.168.2.0/24"`,
		`nat on $upstream_if inet from $hotspot_net to any -> ($upstream_if)`,
		`route-to ($upstream_if $upstream_gw) inet from $hotspot_net to ! $hotspot_net keep state`,
	}
	for _, s := range requiredSnippets {
		if !strings.Contains(rules, s) {
			t.Errorf("expected direct bypass PF rules to contain %q", s)
		}
	}
}
