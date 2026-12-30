//go:build darwin

package orchestrator

import "tunbridge-helper/internal/pf"

// ForwardingMode defines the primary data-plane forwarding strategy for hotspot traffic.
type ForwardingMode string

const (
	ModeIdle         ForwardingMode = "idle"
	ModeVpn          ForwardingMode = "vpn"
	ModeDirectBypass ForwardingMode = "direct_bypass"
	ModeLanBridge    ForwardingMode = "lan_bridge"
)

// DesiredSpec declaratively describes the target state of the privileged gateway engine.
// New features (e.g. per-client split routing, port forwarding, DLNA SSDP relay) only
// add fields here and register a corresponding Capability implementation.
type DesiredSpec struct {
	Mode            ForwardingMode `json:"mode"`
	BridgeIf        string         `json:"bridgeIf"`
	BridgeSubnet    string         `json:"bridgeSubnet"`
	UpstreamIf      string         `json:"upstreamIf"`
	UpstreamGw      string         `json:"upstreamGw"`
	SocksPort       int            `json:"socksPort"`
	BlockIPv6       bool           `json:"blockIpv6"`
	EnableLanCollab bool           `json:"enableLanCollab"`
}

// RequestMsg is the JSON-lines IPC request contract accepted over the Unix domain socket.
type RequestMsg struct {
	Action          string       `json:"action"`
	BridgeIf        string       `json:"bridgeIf,omitempty"`
	BridgeSubnet    string       `json:"bridgeSubnet,omitempty"`
	UpstreamIf      string       `json:"upstreamIf,omitempty"`
	UpstreamGw      string       `json:"upstreamGw,omitempty"`
	SocksPort       int          `json:"socksPort,omitempty"`
	BlockIPv6       bool         `json:"blockIpv6,omitempty"`
	EnableLanCollab *bool        `json:"enableLanCollab,omitempty"`
	Spec            *DesiredSpec `json:"spec,omitempty"`
}

// StatusPayload is the JSON-lines IPC response returned to the Swift/Flutter host app.
type StatusPayload struct {
	OK                 bool     `json:"ok"`
	Running            bool     `json:"running"`
	Mode               string   `json:"mode"`
	ActiveCapabilities []string `json:"activeCapabilities,omitempty"`
	KillSwitchLocked   bool     `json:"killSwitchLocked"`
	UtunName           string   `json:"utunName"`
	PfAnchor           string   `json:"pfAnchor"`
	ActiveRules        string   `json:"activeRules"`
	SocksPort          int      `json:"socksPort"`
	Message            string   `json:"message"`
}

// Capability represents a self-contained, pluggable network feature unit that may:
//  1. Provision runtime resources in Start() (e.g., utun netstack, mDNS raw sockets),
//  2. Contribute PF macros/scrub/translation/filter rules into a shared RuleBuilder,
//  3. Cleanly tear down all resources in Close() with zero system residue.
type Capability interface {
	Name() string
	Start(spec DesiredSpec) error
	ContributePF(spec DesiredSpec, b *pf.RuleBuilder)
	Close()
}
