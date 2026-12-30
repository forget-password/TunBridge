//go:build darwin

package orchestrator

import (
	"fmt"

	"tunbridge-helper/internal/mdnsbridge"
	"tunbridge-helper/internal/pf"
	"tunbridge-helper/internal/tunnel"
)

const defaultUtunPeerIP = "10.255.255.2"

// UtunTunnelCapability manages the dedicated userspace gVisor utun tunnel,
// SOCKS5 upstream health watchdog, mapdns hijacking, and fail-closed leak guard.
type UtunTunnelCapability struct {
	engine *tunnel.Engine
}

func (c *UtunTunnelCapability) Name() string { return "utun_socks5_tunnel" }

func (c *UtunTunnelCapability) Start(spec DesiredSpec) error {
	if err := tunnel.ProbeSocks5(spec.SocksPort); err != nil {
		return fmt.Errorf("宿主机 SOCKS5 端口 127.0.0.1:%d 不可达: %w", spec.SocksPort, err)
	}
	eng, err := tunnel.StartEngine(tunnel.EngineConfig{
		SocksPort: spec.SocksPort,
		BlockIPv6: spec.BlockIPv6,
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
	b.AddScrub(`scrub on $bridge_if all max-mss 1360 fragment reassemble`)
	b.AddTranslation(`no nat on $upstream_if from $hotspot_net to any`)
	b.AddTranslation(`no nat on $upstream_if inet6 from any to any`)
	b.AddTranslation(fmt.Sprintf(`rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> %s port 53`, defaultUtunPeerIP))

	b.AddFilter(pf.PriorityDHCP, `pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67`)
	b.AddFilter(pf.PriorityICMP, `pass in quick on $bridge_if inet proto icmp all icmp-type { echoreq, unreach }`)
	b.AddFilter(pf.PriorityInboundRoute, fmt.Sprintf(`pass in quick on $bridge_if route-to ($utun_h %s) inet proto { tcp, udp, icmp } from $hotspot_net to ! $hotspot_net tag HOTSPOT_CLIENT keep state`, defaultUtunPeerIP))
	b.AddFilter(pf.PriorityTunnelPass, `pass on $utun_h all keep state`)
	b.AddFilter(pf.PriorityFailClosedDrop, `block drop out quick on $upstream_if tagged HOTSPOT_CLIENT`)
}

func (c *UtunTunnelCapability) UtunName() string {
	if c.engine == nil {
		return ""
	}
	return c.engine.UtunName()
}

func (c *UtunTunnelCapability) IsKillSwitchLocked() bool {
	if c.engine == nil {
		return false
	}
	return c.engine.IsKillSwitchLocked()
}

func (c *UtunTunnelCapability) Close() {
	if c.engine != nil {
		c.engine.Close()
		c.engine = nil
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
	if spec.Mode == ModeVpn && spec.BlockIPv6 {
		b.AddFilter(pf.PriorityIPv6Policy, `block return-icmp6 in quick on $bridge_if inet6 all tag HOTSPOT_CLIENT`)
	}
}

func (c *IPv6PolicyCapability) Close() {}

// LanCollabCapability enables zero-LAN-pollution cross-interface device collaboration
// (Xiaomi HyperConnect / AirPlay / wireless ADB) via loopback raw mDNS reflection
// and stateless PF cross-NIC routing for IP_PKTINFO sockets.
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
