//go:build darwin

package orchestrator

import (
	"tunbridge-helper/internal/dnsmap"
	"tunbridge-helper/internal/pcapdiag"
	"tunbridge-helper/internal/pf"
	"tunbridge-helper/internal/portfwd"
	"tunbridge-helper/internal/tunnel"
)

// ForwardingMode defines the primary data-plane forwarding strategy for hotspot traffic.
type ForwardingMode string

const (
	ModeIdle         ForwardingMode = "idle"
	ModeVpn          ForwardingMode = "vpn"
	ModeDirectBypass ForwardingMode = "direct_bypass"
	ModeLanBridge    ForwardingMode = "lan_bridge"
)

// DesiredSpec declaratively describes the target state of the privileged gateway engine.
type DesiredSpec struct {
	Mode            ForwardingMode        `json:"mode"`
	BridgeIf        string                `json:"bridgeIf"`
	BridgeSubnet    string                `json:"bridgeSubnet"`
	UpstreamIf      string                `json:"upstreamIf"`
	UpstreamGw      string                `json:"upstreamGw"`
	SocksPort       int                   `json:"socksPort"`
	BlockIPv6       bool                  `json:"blockIpv6"`
	EnableLanCollab bool                  `json:"enableLanCollab"`
	ClientPolicies  []tunnel.ClientPolicy `json:"clientPolicies,omitempty"`
	PortForwards    []portfwd.Rule        `json:"portForwards,omitempty"`
	CustomDNSRules  []dnsmap.CustomRule   `json:"customDnsRules,omitempty"`
}

// RequestMsg is the JSON-lines IPC request contract accepted over the Unix domain socket.
type RequestMsg struct {
	Action          string                 `json:"action"`
	BridgeIf        string                 `json:"bridgeIf,omitempty"`
	BridgeSubnet    string                 `json:"bridgeSubnet,omitempty"`
	UpstreamIf      string                 `json:"upstreamIf,omitempty"`
	UpstreamGw      string                 `json:"upstreamGw,omitempty"`
	SocksPort       int                    `json:"socksPort,omitempty"`
	BlockIPv6       bool                   `json:"blockIpv6,omitempty"`
	EnableLanCollab *bool                  `json:"enableLanCollab,omitempty"`
	ClientPolicies  []tunnel.ClientPolicy  `json:"clientPolicies,omitempty"`
	PortForwards    []portfwd.Rule         `json:"portForwards,omitempty"`
	CustomDNSRules  []dnsmap.CustomRule    `json:"customDnsRules,omitempty"`
	Spec            *DesiredSpec           `json:"spec,omitempty"`
	PcapConfig      *pcapdiag.CaptureConfig `json:"pcapConfig,omitempty"`
}

// StatusPayload is the JSON-lines IPC response returned to the Swift/Flutter host app.
type StatusPayload struct {
	OK                 bool                           `json:"ok"`
	Running            bool                           `json:"running"`
	Mode               string                         `json:"mode"`
	ActiveCapabilities []string                       `json:"activeCapabilities,omitempty"`
	KillSwitchLocked   bool                           `json:"killSwitchLocked"`
	UtunName           string                         `json:"utunName"`
	PfAnchor           string                         `json:"pfAnchor"`
	ActiveRules        string                         `json:"activeRules"`
	SocksPort          int                            `json:"socksPort"`
	ClientMetrics      map[string]tunnel.ClientMetric `json:"clientMetrics,omitempty"`
	PortForwardMetrics []portfwd.RuleMetric           `json:"portForwardMetrics,omitempty"`
	PcapStatus         *pcapdiag.Status               `json:"pcapStatus,omitempty"`
	Message            string                         `json:"message"`
}

// Capability represents a self-contained, pluggable network feature unit.
type Capability interface {
	Name() string
	Start(spec DesiredSpec) error
	ContributePF(spec DesiredSpec, b *pf.RuleBuilder)
	Close()
}
