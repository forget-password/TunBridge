package pf

import (
	"bytes"
	"fmt"
	"os/exec"
	"regexp"
	"strings"
)

const AnchorName = "com.apple/050.tunbridge"

type RuleConfig struct {
	UpstreamIf   string
	BridgeIf     string
	BridgeSubnet string
	UtunIf       string
	UtunPeerIP   string
	BlockIPv6    bool
}

type DirectRuleConfig struct {
	UpstreamIf   string
	UpstreamGw   string
	BridgeIf     string
	BridgeSubnet string
}

type LanBridgeRuleConfig struct {
	UpstreamIf   string
	BridgeIf     string
	BridgeSubnet string
}

var tokenRegexp = regexp.MustCompile(`Token\s*:\s*([0-9]+)`)

func GenerateRules(cfg RuleConfig) string {
	b := NewRuleBuilder(fmt.Sprintf("Memory-only PF sub-anchor (VPN Tunnel): %s", AnchorName))
	b.SetMacro("upstream_if", cfg.UpstreamIf).
		SetMacro("bridge_if", cfg.BridgeIf).
		SetMacro("utun_h", cfg.UtunIf).
		SetMacro("hotspot_net", cfg.BridgeSubnet)

	b.AddScrub(`scrub on $bridge_if all max-mss 1360 fragment reassemble`)

	b.AddTranslation(`no nat on $upstream_if from $hotspot_net to any`).
		AddTranslation(`no nat on $upstream_if inet6 from any to any`).
		AddTranslation(fmt.Sprintf(`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> %s port 53`, cfg.UtunPeerIP))

	b.AddFilter(PriorityDHCP, `pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67`)
	b.AddFilter(PriorityLanAndCollab, `pass quick on $bridge_if inet from { $hotspot_net, ($upstream_if) } to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 } no state`)
	b.AddFilter(PriorityIPv6Policy, `pass quick on $bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state`)
	if cfg.BlockIPv6 {
		b.AddFilter(PriorityIPv6Policy, `block return-icmp6 in quick on $bridge_if inet6 all tag HOTSPOT_CLIENT`)
	}
	b.AddFilter(PriorityICMP, `pass in quick on $bridge_if inet proto icmp all icmp-type { echoreq, unreach }`)
	b.AddFilter(PriorityInboundRoute, fmt.Sprintf(`pass in quick on $bridge_if route-to ($utun_h %s) inet proto { tcp, udp, icmp } from $hotspot_net to ! $hotspot_net tag HOTSPOT_CLIENT keep state`, cfg.UtunPeerIP))
	b.AddFilter(PriorityTunnelPass, `pass on $utun_h all keep state`)
	b.AddFilter(PriorityCrossNicOut, `pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`)
	b.AddFilter(PriorityFailClosedDrop, `block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`)

	return b.Build()
}

// GenerateDirectBypassRules generates memory-only PF policy-routing rules so hotspot
// traffic exits directly via the physical upstream interface & gateway, bypassing
// host Clash/Mihomo TUN split routes (0 utun, 0 userspace netstack).
func GenerateDirectBypassRules(cfg DirectRuleConfig) string {
	b := NewRuleBuilder(fmt.Sprintf("Memory-only PF sub-anchor (Direct Bypass Host TUN): %s", AnchorName))
	b.SetMacro("upstream_if", cfg.UpstreamIf).
		SetMacro("upstream_gw", cfg.UpstreamGw).
		SetMacro("bridge_if", cfg.BridgeIf).
		SetMacro("hotspot_net", cfg.BridgeSubnet)

	b.AddScrub(`scrub on $bridge_if all max-mss 1360 fragment reassemble`)
	b.AddTranslation(`nat on $upstream_if inet from $hotspot_net to any -> ($upstream_if)`)

	b.AddFilter(PriorityDHCP, `pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67`)
	b.AddFilter(PriorityLanAndCollab, `pass quick on $bridge_if inet from { $hotspot_net, ($upstream_if) } to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 } no state`)
	b.AddFilter(PriorityIPv6Policy, `pass quick on $bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state`)
	b.AddFilter(PriorityICMP, `pass in quick on $bridge_if inet proto icmp all icmp-type { echoreq, unreach }`)
	b.AddFilter(PriorityInboundRoute, `pass in quick on $bridge_if route-to ($upstream_if $upstream_gw) inet from $hotspot_net to ! $hotspot_net keep state`)
	b.AddFilter(PriorityCrossNicOut, `pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`)

	return b.Build()
}

// GenerateLanBridgeRules generates a minimal memory-only PF rule so local collaboration
// apps (e.g. Xiaomi HyperConnect KCP) that force outbound packets onto $upstream_if via
// IP_PKTINFO are transparently redirected onto $bridge_if to reach hotspot devices.
func GenerateLanBridgeRules(cfg LanBridgeRuleConfig) string {
	b := NewRuleBuilder(fmt.Sprintf("Memory-only PF sub-anchor (Cross-NIC LAN Collaboration): %s", AnchorName))
	b.SetMacro("upstream_if", cfg.UpstreamIf).
		SetMacro("bridge_if", cfg.BridgeIf).
		SetMacro("hotspot_net", cfg.BridgeSubnet)

	b.AddFilter(PriorityLanAndCollab, `pass quick on $bridge_if inet from { $hotspot_net, ($upstream_if) } to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 } no state`)
	b.AddFilter(PriorityCrossNicOut, `pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`)

	return b.Build()
}

// ApplyRules loads an arbitrary pre-built ruleset string into AnchorName and clears
// any pre-existing floating states targeting bridgeSubnet without touching /etc/pf.conf.
func ApplyRules(rules string, bridgeSubnet string) (token string, err error) {
	enableCmd := exec.Command("/sbin/pfctl", "-E")
	enableOut, enableErr := enableCmd.CombinedOutput()
	if enableErr != nil {
		return "", fmt.Errorf("pfctl -E failed: %w (%s)", enableErr, strings.TrimSpace(string(enableOut)))
	}
	if m := tokenRegexp.FindStringSubmatch(string(enableOut)); len(m) == 2 {
		token = m[1]
	}

	loadCmd := exec.Command("/sbin/pfctl", "-a", AnchorName, "-f", "-")
	loadCmd.Stdin = bytes.NewBufferString(rules)
	if out, loadErr := loadCmd.CombinedOutput(); loadErr != nil {
		_ = Flush(token)
		return "", fmt.Errorf("pfctl load anchor failed: %w (%s)", loadErr, strings.TrimSpace(string(out)))
	}
	if bridgeSubnet != "" {
		_ = exec.Command("/sbin/pfctl", "-k", "0.0.0.0/0", "-k", bridgeSubnet).Run()
	}
	return token, nil
}

// Apply loads memory-only VPN tunnel rules into AnchorName without touching /etc/pf.conf.
func Apply(cfg RuleConfig) (token string, rules string, err error) {
	rules = GenerateRules(cfg)
	token, err = ApplyRules(rules, cfg.BridgeSubnet)
	return token, rules, err
}

// ApplyDirectBypass loads memory-only direct bypass rules into AnchorName without touching /etc/pf.conf.
func ApplyDirectBypass(cfg DirectRuleConfig) (token string, rules string, err error) {
	rules = GenerateDirectBypassRules(cfg)
	token, err = ApplyRules(rules, cfg.BridgeSubnet)
	return token, rules, err
}

// ApplyLanBridge loads minimal memory-only cross-NIC LAN collaboration routing rules into AnchorName.
func ApplyLanBridge(cfg LanBridgeRuleConfig) (token string, rules string, err error) {
	rules = GenerateLanBridgeRules(cfg)
	token, err = ApplyRules(rules, cfg.BridgeSubnet)
	return token, rules, err
}

// Flush removes ONLY AnchorName rules from kernel memory and releases our pfctl -E reference token.
func Flush(token string) error {
	var errs []string
	flushCmd := exec.Command("/sbin/pfctl", "-a", AnchorName, "-F", "all")
	if out, err := flushCmd.CombinedOutput(); err != nil {
		errs = append(errs, fmt.Sprintf("flush anchor: %v (%s)", err, strings.TrimSpace(string(out))))
	}
	if token != "" {
		relCmd := exec.Command("/sbin/pfctl", "-X", token)
		if out, err := relCmd.CombinedOutput(); err != nil {
			errs = append(errs, fmt.Sprintf("release token %s: %v (%s)", token, err, strings.TrimSpace(string(out))))
		}
	}
	if len(errs) > 0 {
		return fmt.Errorf("%s", strings.Join(errs, "; "))
	}
	return nil
}
