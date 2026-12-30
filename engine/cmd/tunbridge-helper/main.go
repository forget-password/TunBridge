//go:build darwin

package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"net"
	"os"
	"os/signal"
	"runtime/debug"
	"sync"
	"syscall"
	"time"

	"tunbridge-helper/internal/hotspot"
	"tunbridge-helper/internal/launchd"
	"tunbridge-helper/internal/mdnsbridge"
	"tunbridge-helper/internal/pf"
	"tunbridge-helper/internal/tunnel"
)

type requestMsg struct {
	Action       string `json:"action"`
	BridgeIf     string `json:"bridgeIf,omitempty"`
	BridgeSubnet string `json:"bridgeSubnet,omitempty"`
	UpstreamIf   string `json:"upstreamIf,omitempty"`
	UpstreamGw   string `json:"upstreamGw,omitempty"`
	SocksPort    int    `json:"socksPort,omitempty"`
	BlockIPv6    bool   `json:"blockIpv6,omitempty"`
}

type statusPayload struct {
	OK               bool   `json:"ok"`
	Running          bool   `json:"running"`
	Mode             string `json:"mode"`
	KillSwitchLocked bool   `json:"killSwitchLocked"`
	UtunName         string `json:"utunName"`
	PfAnchor         string `json:"pfAnchor"`
	ActiveRules      string `json:"activeRules"`
	SocksPort        int    `json:"socksPort"`
	Message          string `json:"message"`
}

type controller struct {
	mu          sync.Mutex
	mode        string
	engine      *tunnel.Engine
	mdns        *mdnsbridge.Bridge
	pfToken     string
	activeRules string
	socksPort   int
	ownerConn   net.Conn
}

func newController() *controller {
	return &controller{mode: "idle"}
}

func (c *controller) status(ok bool, msg string) statusPayload {
	c.mu.Lock()
	defer c.mu.Unlock()
	running := c.mode != "idle"
	utunName := ""
	locked := false
	if c.engine != nil {
		utunName = c.engine.UtunName()
		locked = c.engine.IsKillSwitchLocked()
	}
	return statusPayload{
		OK:               ok,
		Running:          running,
		Mode:             c.mode,
		KillSwitchLocked: locked,
		UtunName:         utunName,
		PfAnchor:         pf.AnchorName,
		ActiveRules:      c.activeRules,
		SocksPort:        c.socksPort,
		Message:          msg,
	}
}

func (c *controller) startVpn(req requestMsg, conn net.Conn) statusPayload {
	c.mu.Lock()
	defer c.mu.Unlock()

	if c.mode != "idle" {
		c.stopLocked()
	}

	if err := tunnel.ProbeSocks5(req.SocksPort); err != nil {
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("宿主机 SOCKS5 端口 127.0.0.1:%d 不可达: %v", req.SocksPort, err),
		}
	}

	eng, err := tunnel.StartEngine(tunnel.EngineConfig{
		SocksPort: req.SocksPort,
		BlockIPv6: req.BlockIPv6,
	})
	if err != nil {
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("启动专属 utun 隧道失败: %v", err),
		}
	}

	token, rules, err := pf.Apply(pf.RuleConfig{
		UpstreamIf:   req.UpstreamIf,
		BridgeIf:     req.BridgeIf,
		BridgeSubnet: req.BridgeSubnet,
		UtunIf:       eng.UtunName(),
		UtunPeerIP:   "10.255.255.2",
		BlockIPv6:    req.BlockIPv6,
	})
	if err != nil {
		eng.Close()
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("加载内存态 PF 子锚点失败: %v", err),
		}
	}

	mdns, _ := mdnsbridge.Start(mdnsbridge.Config{
		BridgeIf:     req.BridgeIf,
		BridgeSubnet: req.BridgeSubnet,
		UpstreamIf:   req.UpstreamIf,
	})

	c.mode = "vpn"
	c.engine = eng
	c.mdns = mdns
	c.pfToken = token
	c.activeRules = rules
	c.socksPort = req.SocksPort
	c.ownerConn = conn

	return statusPayload{
		OK:               true,
		Running:          true,
		Mode:             "vpn",
		KillSwitchLocked: eng.IsKillSwitchLocked(),
		UtunName:         eng.UtunName(),
		PfAnchor:         pf.AnchorName,
		ActiveRules:      rules,
		SocksPort:        req.SocksPort,
		Message:          fmt.Sprintf("已启动专属隧道 %s、内存态 PF 锚点 %s 与跨网卡互联桥接", eng.UtunName(), pf.AnchorName),
	}
}

func (c *controller) startDirectBypass(req requestMsg, conn net.Conn) statusPayload {
	c.mu.Lock()
	defer c.mu.Unlock()

	if c.mode != "idle" {
		c.stopLocked()
	}

	if req.UpstreamIf == "" || req.UpstreamGw == "" || req.BridgeIf == "" || req.BridgeSubnet == "" {
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  "直连跳过 VPN 参数不完整 (需要 upstreamIf / upstreamGw / bridgeIf / bridgeSubnet)",
		}
	}

	token, rules, err := pf.ApplyDirectBypass(pf.DirectRuleConfig{
		UpstreamIf:   req.UpstreamIf,
		UpstreamGw:   req.UpstreamGw,
		BridgeIf:     req.BridgeIf,
		BridgeSubnet: req.BridgeSubnet,
	})
	if err != nil {
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("加载直连跳过 VPN 内存规则失败: %v", err),
		}
	}

	mdns, _ := mdnsbridge.Start(mdnsbridge.Config{
		BridgeIf:     req.BridgeIf,
		BridgeSubnet: req.BridgeSubnet,
		UpstreamIf:   req.UpstreamIf,
	})

	c.mode = "direct_bypass"
	c.mdns = mdns
	c.pfToken = token
	c.activeRules = rules
	c.socksPort = 0
	c.ownerConn = conn

	return statusPayload{
		OK:          true,
		Running:     true,
		Mode:        "direct_bypass",
		PfAnchor:    pf.AnchorName,
		ActiveRules: rules,
		Message:     fmt.Sprintf("已启用热点直连跳过宿主机 VPN 与跨网卡互联桥接 (%s -> %s via %s)", req.BridgeIf, req.UpstreamGw, req.UpstreamIf),
	}
}

func (c *controller) startLanBridge(req requestMsg, conn net.Conn) statusPayload {
	c.mu.Lock()
	defer c.mu.Unlock()

	if c.mode != "idle" {
		c.stopLocked()
	}

	if req.UpstreamIf == "" || req.BridgeIf == "" || req.BridgeSubnet == "" {
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  "跨网卡互联桥接参数不完整 (需要 upstreamIf / bridgeIf / bridgeSubnet)",
		}
	}

	token, rules, err := pf.ApplyLanBridge(pf.LanBridgeRuleConfig{
		UpstreamIf:   req.UpstreamIf,
		BridgeIf:     req.BridgeIf,
		BridgeSubnet: req.BridgeSubnet,
	})
	if err != nil {
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("加载跨网卡互联内存路由规则失败: %v", err),
		}
	}

	mdns, err := mdnsbridge.Start(mdnsbridge.Config{
		BridgeIf:     req.BridgeIf,
		BridgeSubnet: req.BridgeSubnet,
		UpstreamIf:   req.UpstreamIf,
	})
	if err != nil {
		_ = pf.Flush(token)
		return statusPayload{
			OK:       false,
			Mode:     "idle",
			PfAnchor: pf.AnchorName,
			Message:  fmt.Sprintf("启动跨网卡互联桥接失败: %v", err),
		}
	}

	c.mode = "lan_bridge"
	c.mdns = mdns
	c.pfToken = token
	c.activeRules = rules
	c.socksPort = 0
	c.ownerConn = conn

	return statusPayload{
		OK:          true,
		Running:     true,
		Mode:        "lan_bridge",
		PfAnchor:    pf.AnchorName,
		ActiveRules: rules,
		Message:     fmt.Sprintf("已启用热点跨网卡局域网互联桥接 (%s <-> %s)", req.BridgeIf, req.UpstreamIf),
	}
}

func (c *controller) stopLocked() {
	if c.mdns != nil {
		c.mdns.Close()
		c.mdns = nil
	}
	if c.pfToken != "" || c.engine != nil {
		_ = pf.Flush(c.pfToken)
		c.pfToken = ""
	}
	if c.engine != nil {
		c.engine.Close()
		c.engine = nil
	}
	c.mode = "idle"
	c.activeRules = ""
	c.socksPort = 0
	c.ownerConn = nil
}

func (c *controller) stop() statusPayload {
	c.mu.Lock()
	c.stopLocked()
	c.mu.Unlock()
	return c.status(true, "已清空内存态 PF 子锚点并销毁专属 utun 隧道")
}

func (c *controller) cleanupIfOwner(conn net.Conn) bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.ownerConn == conn {
		c.stopLocked()
		return true
	}
	return false
}

func main() {
	// Ultra-low resource footprint caps for Go runtime
	debug.SetMemoryLimit(16 << 20)
	debug.SetGCPercent(50)

	socketPath := flag.String("socket", "", "optional manual unix socket path (overrides launchd socket activation)")
	flag.Parse()

	var (
		ln       net.Listener
		err      error
		onDemand bool
	)

	if *socketPath != "" {
		_ = os.Remove(*socketPath)
		ln, err = net.Listen("unix", *socketPath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "listen %s failed: %v\n", *socketPath, err)
			os.Exit(1)
		}
		_ = os.Chmod(*socketPath, 0666)
	} else {
		ln, err = launchd.ActivateSocket("Listeners")
		if err != nil {
			fmt.Fprintf(os.Stderr, "launchd socket activation failed: %v\n", err)
			os.Exit(1)
		}
		onDemand = true
	}
	defer ln.Close()

	ctrl := newController()

	// Ensure clean teardown on SIGTERM / SIGINT / SIGHUP / SIGQUIT
	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM, syscall.SIGHUP, syscall.SIGQUIT)
	go func() {
		<-sigCh
		ctrl.stop()
		os.Exit(0)
	}()

	var activeConns sync.WaitGroup
	var connCountMu sync.Mutex
	openConns := 0

	// When activated on-demand by launchd, exit automatically if idle to achieve 0 CPU / 0 RAM.
	idleExitCh := make(chan struct{}, 1)
	if onDemand {
		go func() {
			timer := time.NewTimer(15 * time.Second)
			defer timer.Stop()
			for {
				select {
				case <-timer.C:
					connCountMu.Lock()
					st := ctrl.status(true, "")
					idle := openConns == 0 && !st.Running && st.Mode == "idle"
					connCountMu.Unlock()
					if idle {
						ctrl.stop()
						os.Exit(0)
					}
					timer.Reset(5 * time.Second)
				case <-idleExitCh:
					timer.Reset(1500 * time.Millisecond)
				}
			}
		}()
	}

	for {
		conn, err := ln.Accept()
		if err != nil {
			ctrl.stop()
			return
		}
		connCountMu.Lock()
		openConns++
		connCountMu.Unlock()

		activeConns.Add(1)
		go func(c net.Conn) {
			defer activeConns.Done()
			defer func() {
				_ = recover()
				// Kernel-level EOF watchdog: if the main Flutter app exits, crashes,
				// or is SIGKILL'd, immediately flush memory PF anchor & destroy utun.
				wasOwner := ctrl.cleanupIfOwner(c)
				_ = c.Close()

				connCountMu.Lock()
				openConns--
				st := ctrl.status(true, "")
				shouldExit := onDemand && openConns == 0 && (wasOwner || !st.Running)
				connCountMu.Unlock()

				if shouldExit {
					select {
					case idleExitCh <- struct{}{}:
					default:
					}
				}
			}()

			scanner := bufio.NewScanner(c)
			enc := json.NewEncoder(c)
			for scanner.Scan() {
				var req requestMsg
				if err := json.Unmarshal(scanner.Bytes(), &req); err != nil {
					_ = enc.Encode(ctrl.status(false, "invalid json request"))
					continue
				}
				var resp statusPayload
				switch req.Action {
				case "status":
					resp = ctrl.status(true, "ok")
				case "start":
					resp = ctrl.startVpn(req, c)
				case "start_direct":
					resp = ctrl.startDirectBypass(req, c)
				case "start_lan_bridge":
					resp = ctrl.startLanBridge(req, c)
				case "stop":
					resp = ctrl.stop()
				case "try_enable_hotspot":
					if err := hotspot.TryEnableExperimental(req.UpstreamIf); err != nil {
						resp = ctrl.status(false, fmt.Sprintf("实验性自动拉起热点失败，将降级打开系统设置: %v", err))
					} else {
						resp = ctrl.status(true, "已尝试通过 com.apple.nat.plist 拉起系统互联网共享")
					}
				default:
					resp = ctrl.status(false, "unknown action: "+req.Action)
				}
				_ = enc.Encode(resp)
			}
		}(conn)
	}
}
