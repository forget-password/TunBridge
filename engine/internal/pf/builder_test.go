package pf

import (
	"strings"
	"testing"
)

func TestRuleBuilderEnforcesGrammarAndPriorityOrder(t *testing.T) {
	// Intentionally insert filter, translation, scrub, and macros out of order
	b := NewRuleBuilder("Custom Capability Test")
	b.AddFilter(PriorityFailClosedDrop, `block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`)
	b.AddTranslation(`no nat on $upstream_if from $hotspot_net to any`)
	b.AddFilter(PriorityDHCP, `pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67`)
	b.AddScrub(`scrub on $bridge_if all max-mss 1360 fragment reassemble`)
	b.SetMacro("upstream_if", "lo0")
	b.SetMacro("bridge_if", "lo0")
	b.SetMacro("hotspot_net", "192.168.2.0/24")

	rules := b.Build()
	assertPfSyntaxValid(t, rules)

	macroIdx := strings.Index(rules, `upstream_if = "lo0"`)
	scrubIdx := strings.Index(rules, `scrub on $bridge_if`)
	natIdx := strings.Index(rules, `no nat on $upstream_if`)
	dhcpIdx := strings.Index(rules, `port = 67`)
	dropIdx := strings.Index(rules, `block drop out quick`)

	if !(macroIdx < scrubIdx && scrubIdx < natIdx && natIdx < dhcpIdx && dhcpIdx < dropIdx) {
		t.Fatalf("section/priority ordering violated:\n%s", rules)
	}
}
