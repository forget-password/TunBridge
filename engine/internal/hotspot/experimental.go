package hotspot

import (
	"fmt"
	"os/exec"
	"strings"
)

const (
	natPlistPath      = "/Library/Preferences/SystemConfiguration/com.apple.nat.plist"
	sharingDaemonPath = "/System/Library/LaunchDaemons/com.apple.InternetSharing.plist"
)

// TryEnableExperimental implements optional Mode 2 (disabled by default):
// updates com.apple.nat.plist Enabled=1 (and PrimaryInterface if provided) and
// asks launchd to start com.apple.InternetSharing.
// On newer macOS versions this may still be rejected by system security policies;
// callers should fall back to opening System Settings -> Internet Sharing.
func TryEnableExperimental(upstreamIf string) error {
	if upstreamIf != "" && upstreamIf != "en0" {
		cmd := exec.Command(
			"/usr/libexec/PlistBuddy",
			"-c", fmt.Sprintf("Set :NAT:PrimaryInterface:Device %s", upstreamIf),
			natPlistPath,
		)
		_, _ = cmd.CombinedOutput()
	}

	enableCmd := exec.Command(
		"/usr/libexec/PlistBuddy",
		"-c", "Set :NAT:Enabled 1",
		natPlistPath,
	)
	if out, err := enableCmd.CombinedOutput(); err != nil {
		return fmt.Errorf("failed to enable NAT in com.apple.nat.plist: %w (%s)", err, strings.TrimSpace(string(out)))
	}

	loadCmd := exec.Command("/bin/launchctl", "load", "-w", sharingDaemonPath)
	if out, err := loadCmd.CombinedOutput(); err != nil {
		return fmt.Errorf("launchctl load InternetSharing failed: %w (%s)", err, strings.TrimSpace(string(out)))
	}
	return nil
}
