//go:build darwin

package orchestrator

import (
	"fmt"
	"net/netip"
	"strings"

	"tunbridge-helper/internal/dnsmap"
	"tunbridge-helper/internal/mdnsbridge"
	"tunbridge-helper/internal/pf"
	"tunbridge-helper/internal/portfwd"
	"tunbridge-helper/internal/tunnel"
)

const defaultUtunPeerIP = "10.255.255.2"

// UtunTunnelCapability manages the dedicated userspace gVisor utun tunnel,
// SOCKS5 upstream health watchdog, mapdns + Custom DNS responder, per-client
// rate-limiting / split-routing, and fail-closed leak guard.
type UtunTunnelCapability struct {
	engine     *tunnel.Engine
	fullSubnet bool
}

func (c *UtunTunnelCapability) Name() string {
	if c.fullSubnet {
		return "utun_socks5_tunnel"
	}
	return "utun_selective_policy_engine"
}

func (c *UtunTunnelCapability) Start(spec DesiredSpec) error {
	if c.fullSubnet {
		if err := tunnel.ProbeSocks5(spec.SocksPort); err != nil {
			return fmt.Errorf("宿主机 SOCKS5 端口 127.0.0.1:%d 不可达: %w", spec.SocksPort, err)
		}
	} else if hasAnyVpnClientOverride(spec) && spec.SocksPort > 0 {
		if err := tunnel.ProbeSocks5(spec.SocksPort); err != nil {
			return fmt.Errorf("单设备分流所需 SOCKS5 端口 127.0.0.1:%d 不可达: %w", spec.SocksPort, err)
		}
	}

	eng, err := tunnel.StartEngine(tunnel.EngineConfig{
		SocksPort:      spec.SocksPort,
		BlockIPv6:      spec.BlockIPv6,
		DefaultUseVPN:  c.fullSubnet,
		UpstreamIf:     spec.UpstreamIf,
		CustomDNSRules: spec.CustomDNSRules,
		ClientPolicies: spec.ClientPolicies,
	})
	if err != nil {
		return fmt.Errorf("启动专属 utun 隧道失败: %w", err)
	}
	c.engine = eng
	return nil
}

func (c *UtunTunnelCapability) ContributePF(spec DesiredSpec, b *pf.RuleBuilder) {
	utunName := "utun0"
	if c.engine != nil {
		utunName = c.engine.UtunName()
	}
	b.SetMacro("utun_h", utunName)

	if c.fullSubnet {
		b.AddScrub(`scrub on $bridge_if all max-mss 1360 fragment reassemble`)
		b.AddTranslation(`no nat on $upstream_if from $hotspot_net to any`)
		b.AddTranslation(`no nat on $upstream_if inet6 from any to any`)
		b.AddTranslation(fmt.Sprintf(`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> %s port 53`, defaultUtunPeerIP))

		b.AddFilter(pf.PriorityDHCP, `pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67`)
		b.AddFilter(pf.PriorityICMP, `pass in quick on $bridge_if inet proto icmp all icmp-type { echoreq, unreach }`)
		b.AddFilter(pf.PriorityInboundRoute, fmt.Sprintf(`pass in quick on $bridge_if route-to ($utun_h %s) inet proto { tcp, udp, icmp } from $hotspot_net to ! $hotspot_net tag HOTSPOT_CLIENT keep state`, defaultUtunPeerIP))
		b.AddFilter(pf.PriorityTunnelPass, `pass on $utun_h all keep state`)
		b.AddFilter(pf.PriorityFailClosedDrop, `block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`)
		return
	}

	// Selective utun mode (global Switch 2 is OFF, but Custom DNS, Rate-Limit, or Per-Device VPN is active)
	if hasEnabledCustomDNS(spec.CustomDNSRules) {
		b.AddTranslation(fmt.Sprintf(`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> %s port 53`, defaultUtunPeerIP))
	}
	b.AddFilter(pf.PriorityTunnelPass, `pass on $utun_h all keep state`)
	if hasAnyVpnClientOverride(spec) && spec.UpstreamIf != "" {
		b.AddFilter(pf.PriorityFailClosedDrop, `block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`)
	}
}

func (c *UtunTunnelCapability) UtunName() string {
	if c.engine == nil {
		return ""
	}
	return c.engine.UtunName()
}

func (c *UtunTunnelCapability) IsKillSwitchLocked() bool {
	if c.engine == nil || !c.fullSubnet {
		return false
	}
	return c.engine.IsKillSwitchLocked()
}

func (c *UtunTunnelCapability) SnapshotClientMetrics() map[string]tunnel.ClientMetric {
	if c.engine == nil {
		return nil
	}
	return c.engine.SnapshotClientMetrics()
}

func (c *UtunTunnelCapability) Close() {
	if c.engine != nil {
		c.engine.Close()
		c.engine = nil
	}
}

// ClientPolicyCapability enforces per-device access blocking (blacklist) and
// per-device selective utun routing when global VPN mode is off.
type ClientPolicyCapability struct {
	selectiveUtun bool
}

func (c *ClientPolicyCapability) Name() string { return "per_client_traffic_policy" }

func (c *ClientPolicyCapability) Start(_ DesiredSpec) error { return nil }

func (c *ClientPolicyCapability) ContributePF(spec DesiredSpec, b *pf.RuleBuilder) {
	for _, p := range spec.ClientPolicies {
		addr, err := netip.ParseAddr(strings.TrimSpace(p.IP))
		if err != nil || !addr.Is4() {
			continue
		}
		ip := addr.String()

		if p.Blocked {
			// Prevent rdr pass (e.g. port 53) from bypassing the filter drop for blacklisted devices
			b.AddTranslationPriority(pf.TranslationClientOverride, fmt.Sprintf(`no rdr on $bridge_if inet from %s to any`, ip))
			b.AddFilter(pf.PriorityClientBlock, fmt.Sprintf(`block drop quick on $bridge_if inet from %s to any`, ip))
			b.AddFilter(pf.PriorityClientBlock, fmt.Sprintf(`block drop quick on $bridge_if inet from any to %s`, ip))
			continue
		}

		// When global VPN is OFF, route devices that need per-device VPN or rate shaping into $utun_h
		if c.selectiveUtun && clientNeedsSelectiveUtun(p, spec.SocksPort) {
			if spec.UpstreamIf != "" {
				b.AddTranslationPriority(pf.TranslationClientOverride, fmt.Sprintf(`no nat on $upstream_if from %s to any`, ip))
			}
			b.AddTranslationPriority(pf.TranslationClientOverride, fmt.Sprintf(`rdr pass on $bridge_if inet proto { tcp, udp } from %s to any port 53 -> %s port 53`, ip, defaultUtunPeerIP))
			tagClause := ""
			if p.RoutingMode == tunnel.ClientRouteVpn {
				tagClause = " tag HOTSPOT_CLIENT"
			}
			b.AddFilter(pf.PriorityClientRoute, fmt.Sprintf(`pass in quick on $bridge_if route-to ($utun_h %s) inet proto { tcp, udp, icmp } from %s to ! $hotspot_net%s keep state`, defaultUtunPeerIP, ip, tagClause))
		}
	}
}

func (c *ClientPolicyCapability) Close() {}

// PortForwardCapability exposes TCP/UDP listeners mapped to hotspot client endpoints
// and opens the corresponding PF filter ports on $upstream_if.
type PortForwardCapability struct {
	mgr *portfwd.Manager
}

func (c *PortForwardCapability) Name() string { return "port_forwarding" }

func (c *PortForwardCapability) Start(spec DesiredSpec) error {
	c.mgr = portfwd.Start(spec.BridgeIf, spec.BridgeSubnet, spec.PortForwards)
	return nil
}

func (c *PortForwardCapability) ContributePF(spec DesiredSpec, b *pf.RuleBuilder) {
	if spec.UpstreamIf == "" {
		return
	}
	for _, r := range spec.PortForwards {
		if !r.Enabled || r.ListenPort <= 0 || r.ListenPort > 65535 {
			continue
		}
		switch strings.ToLower(strings.TrimSpace(r.Protocol)) {
		case portfwd.ProtoUDP:
			b.AddFilter(pf.PriorityPortForward, fmt.Sprintf(`pass in quick on $upstream_if inet proto udp from any to any port = %d keep state`, r.ListenPort))
		case portfwd.ProtoBoth:
			b.AddFilter(pf.PriorityPortForward, fmt.Sprintf(`pass in quick on $upstream_if inet proto { tcp, udp } from any to any port = %d keep state`, r.ListenPort))
		default:
			b.AddFilter(pf.PriorityPortForward, fmt.Sprintf(`pass in quick on $upstream_if inet proto tcp from any to any port = %d keep state`, r.ListenPort))
		}
	}
}

func (c *PortForwardCapability) SnapshotMetrics() []portfwd.RuleMetric {
	if c.mgr == nil {
		return nil
	}
	return c.mgr.SnapshotMetrics()
}

func (c *PortForwardCapability) Close() {
	if c.mgr != nil {
		c.mgr.Close()
		c.mgr = nil
	}
}

// DirectBypassCapability bypasses host Clash/Mihomo TUN split routes via kernel PF
// policy routing directly out the physical upstream interface & gateway.
type DirectBypassCapability struct{}

func (c *DirectBypassCapability) Name() string { return "direct_bypass_tun" }

func (c *DirectBypassCapability) Start(spec DesiredSpec) error {
	if spec.UpstreamIf == "" || spec.UpstreamGw == "" || spec.BridgeIf == "" || spec.BridgeSubnet == "" {
		return fmt.Errorf("直连跳过 VPN 参数不完整 (需要 upstreamIf / upstreamGw / bridgeIf / bridgeSubnet)")
	}
	return nil
}

func (c *DirectBypassCapability) ContributePF(spec DesiredSpec, b *pf.RuleBuilder) {
	b.SetMacro("upstream_gw", spec.UpstreamGw)
	b.AddScrub(`scrub on $bridge_if all max-mss 1360 fragment reassemble`)
	b.AddTranslation(`nat on $upstream_if inet from $hotspot_net to any -> ($upstream_if)`)
	b.AddFilter(pf.PriorityDHCP, `pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67`)
	b.AddFilter(pf.PriorityICMP, `pass in quick on $bridge_if inet proto icmp all icmp-type { echoreq, unreach }`)
	b.AddFilter(pf.PriorityInboundRoute, `pass in quick on $bridge_if route-to ($upstream_if $upstream_gw) inet from $hotspot_net to ! $hotspot_net keep state`)
}

func (c *DirectBypassCapability) Close() {}

// IPv6PolicyCapability permits local IPv6 link-local / Bonjour mDNS discovery
// on $bridge_if while optionally blocking global IPv6 egress to prevent proxy leaks.
type IPv6PolicyCapability struct{}

func (c *IPv6PolicyCapability) Name() string { return "ipv6_policy_guard" }

func (c *IPv6PolicyCapability) Start(_ DesiredSpec) error { return nil }

func (c *IPv6PolicyCapability) ContributePF(spec DesiredSpec, b *pf.RuleBuilder) {
	b.AddFilter(pf.PriorityIPv6Policy, `pass quick on $bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state`)
	if spec.BlockIPv6 {
		// Return instant ICMPv6 Destination Unreachable (0.1ms) in both VPN and DirectBypass modes
		// so dual-stack iOS/Android clients immediately use IPv4 instead of waiting 300ms+ on Happy Eyeballs.
		b.AddFilter(pf.PriorityIPv6Policy, `block return-icmp6 in quick on $bridge_if inet6 all tag HOTSPOT_CLIENT`)
	}
}

func (c *IPv6PolicyCapability) Close() {}

// LanCollabCapability enables zero-LAN-pollution cross-interface device collaboration.
type LanCollabCapability struct {
	bridge   *mdnsbridge.Bridge
	required bool
}

func (c *LanCollabCapability) Name() string { return "lan_collab_mdns_bridge" }

func (c *LanCollabCapability) Start(spec DesiredSpec) error {
	if spec.UpstreamIf == "" || spec.BridgeIf == "" || spec.BridgeSubnet == "" {
		if c.required {
			return fmt.Errorf("跨网卡互联桥接参数不完整 (需要 upstreamIf / bridgeIf / bridgeSubnet)")
		}
		return nil
	}
	br, err := mdnsbridge.Start(mdnsbridge.Config{
		BridgeIf:     spec.BridgeIf,
		BridgeSubnet: spec.BridgeSubnet,
		UpstreamIf:   spec.UpstreamIf,
	})
	if err != nil {
		if c.required {
			return fmt.Errorf("启动跨网卡互联桥接失败: %w", err)
		}
		return nil
	}
	c.bridge = br
	return nil
}

func (c *LanCollabCapability) ContributePF(_ DesiredSpec, b *pf.RuleBuilder) {
	b.AddFilter(pf.PriorityLanAndCollab, `pass quick on $bridge_if inet from { $hotspot_net, ($upstream_if) } to { $hotspot_net, ($upstream_if), 224.0.0.0/4, 255.255.255.255 } no state`)
	b.AddFilter(pf.PriorityCrossNicOut, `pass out quick on $upstream_if route-to $bridge_if inet from ($upstream_if) to $hotspot_net no state`)
}

func (c *LanCollabCapability) Close() {
	if c.bridge != nil {
		c.bridge.Close()
		c.bridge = nil
	}
}

func clientNeedsSelectiveUtun(p tunnel.ClientPolicy, socksPort int) bool {
	if p.Blocked {
		return false
	}
	if p.RxLimitKbps > 0 || p.TxLimitKbps > 0 {
		return true
	}
	return p.RoutingMode == tunnel.ClientRouteVpn && socksPort > 0
}

func hasAnySelectiveUtunNeed(spec DesiredSpec) bool {
	if hasEnabledCustomDNS(spec.CustomDNSRules) {
		return true
	}
	for _, p := range spec.ClientPolicies {
		if clientNeedsSelectiveUtun(p, spec.SocksPort) {
			return true
		}
	}
	return false
}

func hasAnyVpnClientOverride(spec DesiredSpec) bool {
	for _, p := range spec.ClientPolicies {
		if !p.Blocked && p.RoutingMode == tunnel.ClientRouteVpn && spec.SocksPort > 0 {
			return true
		}
	}
	return false
}

func hasActiveClientPolicies(policies []tunnel.ClientPolicy) bool {
	for _, p := range policies {
		if p.Blocked || p.RxLimitKbps > 0 || p.TxLimitKbps > 0 || (p.RoutingMode != "" && p.RoutingMode != tunnel.ClientRouteFollow) {
			return true
		}
	}
	return false
}

func hasEnabledPortForwards(rules []portfwd.Rule) bool {
	for _, r := range rules {
		if r.Enabled {
			return true
		}
	}
	return false
}

func hasEnabledCustomDNS(rules []dnsmap.CustomRule) bool {
	for _, r := range rules {
		if r.Enabled && strings.TrimSpace(r.Domain) != "" {
			return true
		}
	}
	return false
}
