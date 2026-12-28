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
	UpstreamIf    string
	BridgeIf      string
	BridgeSubnet  string
	UtunIf        string
	UtunPeerIP    string
	BlockIPv6     bool
}

var tokenRegexp = regexp.MustCompile(`Token\s*:\s*([0-9]+)`)

func GenerateRules(cfg RuleConfig) string {
	ipv6Rules := `pass quick on $bridge_if inet6 proto ipv6-icmp from fe80::/10 to fe80::/10
block return-icmp6 in quick on $bridge_if inet6 from any to ! fe80::/10 tag HOTSPOT_CLIENT`
	if !cfg.BlockIPv6 {
		ipv6Rules = `pass quick on $bridge_if inet6 proto ipv6-icmp from fe80::/10 to fe80::/10`
	}

	return fmt.Sprintf(`# Memory-only PF sub-anchor: %s
upstream_if = "%s"
bridge_if = "%s"
utun_h = "%s"
hotspot_net = "%s"

scrub on $bridge_if all max-mss 1360 fragment reassemble

no nat on $upstream_if from $hotspot_net to any
no nat on $upstream_if inet6 from any to any

rdr pass on $bridge_if inet proto { tcp, udp } from $hotspot_net to any port 53 -> %s port 53

%s

pass in quick on $bridge_if inet proto udp from any port = 68 to any port = 67
pass in quick on $bridge_if inet proto icmp all icmp-type { echoreq, unreach }
pass in quick on $bridge_if route-to ($utun_h %s) inet proto { tcp, udp, icmp } from $hotspot_net to ! $hotspot_net tag HOTSPOT_CLIENT keep state
pass on $utun_h all keep state

block drop out quick on $upstream_if tagged HOTSPOT_CLIENT
`,
		AnchorName,
		cfg.UpstreamIf,
		cfg.BridgeIf,
		cfg.UtunIf,
		cfg.BridgeSubnet,
		cfg.UtunPeerIP,
		ipv6Rules,
		cfg.UtunPeerIP,
	)
}

// Apply loads memory-only rules into AnchorName without touching /etc/pf.conf.
func Apply(cfg RuleConfig) (token string, rules string, err error) {
	rules = GenerateRules(cfg)

	enableCmd := exec.Command("/sbin/pfctl", "-E")
	enableOut, enableErr := enableCmd.CombinedOutput()
	if enableErr != nil {
		return "", rules, fmt.Errorf("pfctl -E failed: %w (%s)", enableErr, strings.TrimSpace(string(enableOut)))
	}
	if m := tokenRegexp.FindStringSubmatch(string(enableOut)); len(m) == 2 {
		token = m[1]
	}

	loadCmd := exec.Command("/sbin/pfctl", "-a", AnchorName, "-f", "-")
	loadCmd.Stdin = bytes.NewBufferString(rules)
	if out, loadErr := loadCmd.CombinedOutput(); loadErr != nil {
		_ = Flush(token)
		return "", rules, fmt.Errorf("pfctl load anchor failed: %w (%s)", loadErr, strings.TrimSpace(string(out)))
	}
	return token, rules, nil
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
