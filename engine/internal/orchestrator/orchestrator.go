//go:build darwin

package orchestrator

import (
	"fmt"
	"net"
	"sync"

	"tunbridge-helper/internal/hotspot"
	"tunbridge-helper/internal/pf"
)

// Orchestrator coordinates the lifecycle of active network capabilities and
// reconciles their combined memory-only PF sub-anchor rules atomically.
type Orchestrator struct {
	mu          sync.Mutex
	mode        ForwardingMode
	activeCaps  []Capability
	tunnelCap   *UtunTunnelCapability
	pfToken     string
	activeRules string
	socksPort   int
	ownerConn   net.Conn
}

func New() *Orchestrator {
	return &Orchestrator{mode: ModeIdle}
}

func (o *Orchestrator) HandleRequest(req RequestMsg, conn net.Conn) StatusPayload {
	switch req.Action {
	case "status":
		return o.Status(true, "ok")
	case "apply_spec":
		if req.Spec == nil {
			return o.Status(false, "missing spec payload for apply_spec")
		}
		return o.ApplySpec(*req.Spec, conn)
	case "start":
		return o.ApplySpec(DesiredSpec{
			Mode:            ModeVpn,
			BridgeIf:        req.BridgeIf,
			BridgeSubnet:    req.BridgeSubnet,
			UpstreamIf:      req.UpstreamIf,
			SocksPort:       req.SocksPort,
			BlockIPv6:       req.BlockIPv6,
			EnableLanCollab: boolOrDefault(req.EnableLanCollab, true),
		}, conn)
	case "start_direct":
		return o.ApplySpec(DesiredSpec{
			Mode:            ModeDirectBypass,
			BridgeIf:        req.BridgeIf,
			BridgeSubnet:    req.BridgeSubnet,
			UpstreamIf:      req.UpstreamIf,
			UpstreamGw:      req.UpstreamGw,
			EnableLanCollab: boolOrDefault(req.EnableLanCollab, true),
		}, conn)
	case "start_lan_bridge":
		return o.ApplySpec(DesiredSpec{
			Mode:            ModeLanBridge,
			BridgeIf:        req.BridgeIf,
			BridgeSubnet:    req.BridgeSubnet,
			UpstreamIf:      req.UpstreamIf,
			EnableLanCollab: true,
		}, conn)
	case "stop":
		return o.Stop()
	case "try_enable_hotspot":
		if err := hotspot.TryEnableExperimental(req.UpstreamIf); err != nil {
			return o.Status(false, fmt.Sprintf("实验性自动拉起热点失败，将降级打开系统设置: %v", err))
		}
		return o.Status(true, "已尝试通过 com.apple.nat.plist 拉起系统互联网共享")
	default:
		return o.Status(false, "unknown action: "+req.Action)
	}
}

func (o *Orchestrator) ApplySpec(spec DesiredSpec, conn net.Conn) StatusPayload {
	if spec.Mode == ModeIdle || spec.Mode == "" {
		return o.Stop()
	}

	o.mu.Lock()
	defer o.mu.Unlock()

	if o.mode != ModeIdle {
		o.stopLocked()
	}

	caps, tunCap := buildCapabilitiesForSpec(spec)
	var started []Capability
	for _, capUnit := range caps {
		if err := capUnit.Start(spec); err != nil {
			for i := len(started) - 1; i >= 0; i-- {
				started[i].Close()
			}
			return StatusPayload{
				OK:       false,
				Mode:     string(ModeIdle),
				PfAnchor: pf.AnchorName,
				Message:  err.Error(),
			}
		}
		started = append(started, capUnit)
	}

	rules := ComposePFRules(spec, started)
	token, err := pf.ApplyRules(rules, spec.BridgeSubnet)
	if err != nil {
		for i := len(started) - 1; i >= 0; i-- {
			started[i].Close()
		}
		return StatusPayload{
			OK:       false,
			Mode:     string(ModeIdle),
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("加载内存态 PF 子锚点失败: %v", err),
		}
	}

	o.mode = spec.Mode
	o.activeCaps = started
	o.tunnelCap = tunCap
	o.pfToken = token
	o.activeRules = rules
	if spec.Mode == ModeVpn {
		o.socksPort = spec.SocksPort
	} else {
		o.socksPort = 0
	}
	o.ownerConn = conn

	return o.statusLocked(true, buildSuccessMessage(spec, tunCap))
}

// ComposePFRules builds the memory-only PF anchor ruleset for a set of capabilities.
func ComposePFRules(spec DesiredSpec, caps []Capability) string {
	b := pf.NewRuleBuilder(fmt.Sprintf("Memory-only PF sub-anchor (%s): %s", spec.Mode, pf.AnchorName))
	b.SetMacro("upstream_if", spec.UpstreamIf).
		SetMacro("bridge_if", spec.BridgeIf).
		SetMacro("hotspot_net", spec.BridgeSubnet)

	for _, capUnit := range caps {
		capUnit.ContributePF(spec, b)
	}
	return b.Build()
}

func (o *Orchestrator) Stop() StatusPayload {
	o.mu.Lock()
	o.stopLocked()
	payload := o.statusLocked(true, "已清空内存态 PF 子锚点并销毁所有活动能力实例")
	o.mu.Unlock()
	return payload
}

func (o *Orchestrator) Status(ok bool, msg string) StatusPayload {
	o.mu.Lock()
	defer o.mu.Unlock()
	return o.statusLocked(ok, msg)
}

func (o *Orchestrator) CleanupIfOwner(conn net.Conn) bool {
	o.mu.Lock()
	defer o.mu.Unlock()
	if o.ownerConn != nil && o.ownerConn == conn {
		o.stopLocked()
		return true
	}
	return false
}

func (o *Orchestrator) stopLocked() {
	for i := len(o.activeCaps) - 1; i >= 0; i-- {
		o.activeCaps[i].Close()
	}
	o.activeCaps = nil
	o.tunnelCap = nil

	if o.pfToken != "" || o.mode != ModeIdle {
		_ = pf.Flush(o.pfToken)
		o.pfToken = ""
	}
	o.mode = ModeIdle
	o.activeRules = ""
	o.socksPort = 0
	o.ownerConn = nil
}

func (o *Orchestrator) statusLocked(ok bool, msg string) StatusPayload {
	running := o.mode != ModeIdle
	utunName := ""
	locked := false
	if o.tunnelCap != nil {
		utunName = o.tunnelCap.UtunName()
		locked = o.tunnelCap.IsKillSwitchLocked()
	}
	capNames := make([]string, 0, len(o.activeCaps))
	for _, c := range o.activeCaps {
		capNames = append(capNames, c.Name())
	}
	return StatusPayload{
		OK:                 ok,
		Running:            running,
		Mode:               string(o.mode),
		ActiveCapabilities: capNames,
		KillSwitchLocked:   locked,
		UtunName:           utunName,
		PfAnchor:           pf.AnchorName,
		ActiveRules:        o.activeRules,
		SocksPort:          o.socksPort,
		Message:            msg,
	}
}

func buildCapabilitiesForSpec(spec DesiredSpec) ([]Capability, *UtunTunnelCapability) {
	var caps []Capability
	var tunCap *UtunTunnelCapability

	switch spec.Mode {
	case ModeVpn:
		tunCap = &UtunTunnelCapability{}
		caps = append(caps, tunCap, &IPv6PolicyCapability{})
		if spec.EnableLanCollab {
			caps = append(caps, &LanCollabCapability{required: false})
		}
	case ModeDirectBypass:
		caps = append(caps, &DirectBypassCapability{}, &IPv6PolicyCapability{})
		if spec.EnableLanCollab {
			caps = append(caps, &LanCollabCapability{required: false})
		}
	case ModeLanBridge:
		caps = append(caps, &LanCollabCapability{required: true})
	}
	return caps, tunCap
}

func buildSuccessMessage(spec DesiredSpec, tunCap *UtunTunnelCapability) string {
	switch spec.Mode {
	case ModeVpn:
		utun := ""
		if tunCap != nil {
			utun = tunCap.UtunName()
		}
		return fmt.Sprintf("已启动专属隧道 %s、内存态 PF 锚点 %s 与跨网卡互联桥接", utun, pf.AnchorName)
	case ModeDirectBypass:
		return fmt.Sprintf("已启用热点直连跳过宿主机 VPN 与跨网卡互联桥接 (%s -> %s via %s)", spec.BridgeIf, spec.UpstreamGw, spec.UpstreamIf)
	case ModeLanBridge:
		return fmt.Sprintf("已启用热点跨网卡局域网互联桥接 (%s <-> %s)", spec.BridgeIf, spec.UpstreamIf)
	default:
		return "ok"
	}
}

func boolOrDefault(ptr *bool, fallback bool) bool {
	if ptr == nil {
		return fallback
	}
	return *ptr
}
