//go:build darwin

package portfwd

import (
	"context"
	"fmt"
	"io"
	"net"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"golang.org/x/sys/unix"
)

const (
	ProtoTCP  = "tcp"
	ProtoUDP  = "udp"
	ProtoBoth = "both"

	udpIdleTTL = 60 * time.Second
)

type Rule struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	Protocol   string `json:"protocol"`   // "tcp" | "udp" | "both"
	ListenPort int    `json:"listenPort"` // 1..65535
	TargetIP   string `json:"targetIp"`   // e.g. "192.168.2.2"
	TargetPort int    `json:"targetPort"` // 1..65535
	Enabled    bool   `json:"enabled"`
}

type RuleMetric struct {
	ID          string `json:"id"`
	Listening   bool   `json:"listening"`
	ActiveConns int    `json:"activeConns"`
	TotalBytes  uint64 `json:"totalBytes"`
	Error       string `json:"error,omitempty"`
}

type ruleState struct {
	rule        Rule
	listening   atomic.Bool
	activeConns atomic.Int32
	totalBytes  atomic.Uint64
	errMsg      string
}

type Manager struct {
	bridgeIf     string
	bridgeSubnet *net.IPNet
	states       []*ruleState
	tcpListeners []net.Listener
	udpConns     []*net.UDPConn
	ctx          context.Context
	cancel       context.CancelFunc
	wg           sync.WaitGroup
	stopOnce     sync.Once
}

func Start(bridgeIf string, bridgeSubnetCIDR string, rules []Rule) *Manager {
	var bridgeNet *net.IPNet
	if bridgeSubnetCIDR != "" {
		_, parsed, err := net.ParseCIDR(bridgeSubnetCIDR)
		if err == nil {
			bridgeNet = parsed
		}
	}

	ctx, cancel := context.WithCancel(context.Background())
	m := &Manager{
		bridgeIf:     bridgeIf,
		bridgeSubnet: bridgeNet,
		ctx:          ctx,
		cancel:       cancel,
	}

	for _, r := range rules {
		if !r.Enabled {
			continue
		}
		st := &ruleState{rule: r}
		m.states = append(m.states, st)

		if r.ListenPort <= 0 || r.ListenPort > 65535 || r.TargetPort <= 0 || r.TargetPort > 65535 || net.ParseIP(strings.TrimSpace(r.TargetIP)) == nil {
			st.errMsg = "端口映射参数无效"
			continue
		}

		proto := strings.ToLower(strings.TrimSpace(r.Protocol))
		if proto == "" {
			proto = ProtoTCP
		}
		var errs []string
		startedAny := false

		if proto == ProtoTCP || proto == ProtoBoth {
			ln, err := net.Listen("tcp4", fmt.Sprintf("0.0.0.0:%d", r.ListenPort))
			if err != nil {
				errs = append(errs, fmt.Sprintf("TCP:%d 绑定失败 (%v)", r.ListenPort, err))
			} else {
				startedAny = true
				m.tcpListeners = append(m.tcpListeners, ln)
				m.wg.Add(1)
				go m.serveTCP(ln, st)
			}
		}

		if proto == ProtoUDP || proto == ProtoBoth {
			udpAddr := &net.UDPAddr{IP: net.IPv4zero, Port: r.ListenPort}
			uConn, err := net.ListenUDP("udp4", udpAddr)
			if err != nil {
				errs = append(errs, fmt.Sprintf("UDP:%d 绑定失败 (%v)", r.ListenPort, err))
			} else {
				startedAny = true
				m.udpConns = append(m.udpConns, uConn)
				m.wg.Add(1)
				go m.serveUDP(uConn, st)
			}
		}

		st.listening.Store(startedAny)
		if len(errs) > 0 {
			st.errMsg = strings.Join(errs, "; ")
		}
	}

	return m
}

func (m *Manager) SnapshotMetrics() []RuleMetric {
	out := make([]RuleMetric, 0, len(m.states))
	for _, st := range m.states {
		out = append(out, RuleMetric{
			ID:          st.rule.ID,
			Listening:   st.listening.Load(),
			ActiveConns: int(st.activeConns.Load()),
			TotalBytes:  st.totalBytes.Load(),
			Error:       st.errMsg,
		})
	}
	return out
}

func (m *Manager) Close() {
	m.stopOnce.Do(func() {
		m.cancel()
		for _, ln := range m.tcpListeners {
			_ = ln.Close()
		}
		for _, uc := range m.udpConns {
			_ = uc.Close()
		}
		m.wg.Wait()
	})
}

func (m *Manager) dialControlForTarget(targetIPStr string) func(network, address string, c syscall.RawConn) error {
	if m.bridgeIf == "" || m.bridgeSubnet == nil {
		return nil
	}
	ip := net.ParseIP(strings.TrimSpace(targetIPStr))
	if ip == nil || !m.bridgeSubnet.Contains(ip) {
		return nil
	}
	iface, err := net.InterfaceByName(m.bridgeIf)
	if err != nil || iface.Index <= 0 {
		return nil
	}
	idx := iface.Index
	return func(network, address string, c syscall.RawConn) error {
		var sockErr error
		err := c.Control(func(fd uintptr) {
			sockErr = unix.SetsockoptInt(int(fd), unix.IPPROTO_IP, unix.IP_BOUND_IF, idx)
		})
		if err != nil {
			return err
		}
		return sockErr
	}
}

func (m *Manager) serveTCP(ln net.Listener, st *ruleState) {
	defer m.wg.Done()
	target := net.JoinHostPort(strings.TrimSpace(st.rule.TargetIP), fmt.Sprintf("%d", st.rule.TargetPort))
	ctrl := m.dialControlForTarget(st.rule.TargetIP)

	for {
		srcConn, err := ln.Accept()
		if err != nil {
			return
		}
		go func(client net.Conn) {
			defer client.Close()
			st.activeConns.Add(1)
			defer st.activeConns.Add(-1)

			dialer := net.Dialer{
				Timeout: 4 * time.Second,
				Control: ctrl,
			}
			dstConn, err := dialer.DialContext(m.ctx, "tcp4", target)
			if err != nil {
				return
			}
			defer dstConn.Close()

			var wg sync.WaitGroup
			wg.Add(2)
			go func() {
				defer wg.Done()
				copyCounting(dstConn, client, &st.totalBytes)
				if tc, ok := dstConn.(*net.TCPConn); ok {
					_ = tc.CloseWrite()
				}
				_ = dstConn.SetReadDeadline(time.Now().Add(150 * time.Millisecond))
			}()
			go func() {
				defer wg.Done()
				copyCounting(client, dstConn, &st.totalBytes)
				if tc, ok := client.(*net.TCPConn); ok {
					_ = tc.CloseWrite()
				}
				_ = client.SetReadDeadline(time.Now().Add(150 * time.Millisecond))
			}()
			wg.Wait()
		}(srcConn)
	}
}

func copyCounting(dst io.Writer, src io.Reader, counter *atomic.Uint64) {
	buf := make([]byte, 16*1024)
	for {
		nr, rErr := src.Read(buf)
		if nr > 0 {
			nw, wErr := dst.Write(buf[:nr])
			if nw > 0 {
				counter.Add(uint64(nw))
			}
			if wErr != nil || nw != nr {
				return
			}
		}
		if rErr != nil {
			return
		}
	}
}

type udpSession struct {
	upstream net.Conn
	lastSeen atomic.Int64
}

func (m *Manager) serveUDP(listener *net.UDPConn, st *ruleState) {
	defer m.wg.Done()
	target := net.JoinHostPort(strings.TrimSpace(st.rule.TargetIP), fmt.Sprintf("%d", st.rule.TargetPort))
	ctrl := m.dialControlForTarget(st.rule.TargetIP)

	var sessionsMu sync.Mutex
	sessions := make(map[string]*udpSession)

	defer func() {
		sessionsMu.Lock()
		for _, sess := range sessions {
			_ = sess.upstream.Close()
		}
		sessionsMu.Unlock()
	}()

	buf := make([]byte, 65535)
	for {
		n, clientAddr, err := listener.ReadFromUDP(buf)
		if err != nil {
			return
		}
		if n <= 0 || clientAddr == nil {
			continue
		}
		key := clientAddr.String()
		payload := append([]byte(nil), buf[:n]...)
		st.totalBytes.Add(uint64(n))

		sessionsMu.Lock()
		sess, exists := sessions[key]
		if !exists && len(sessions) < 256 {
			dialer := net.Dialer{
				Timeout: 3 * time.Second,
				Control: ctrl,
			}
			upConn, dialErr := dialer.DialContext(m.ctx, "udp4", target)
			if dialErr == nil {
				sess = &udpSession{upstream: upConn}
				sess.lastSeen.Store(time.Now().UnixNano())
				sessions[key] = sess
				st.activeConns.Add(1)

				cAddrCopy := *clientAddr
				go func(k string, s *udpSession) {
					defer func() {
						_ = s.upstream.Close()
						sessionsMu.Lock()
						delete(sessions, k)
						sessionsMu.Unlock()
						st.activeConns.Add(-1)
					}()
					rBuf := make([]byte, 65535)
					for {
						_ = s.upstream.SetReadDeadline(time.Now().Add(udpIdleTTL))
						rn, rErr := s.upstream.Read(rBuf)
						if rErr != nil {
							return
						}
						s.lastSeen.Store(time.Now().UnixNano())
						if rn > 0 {
							st.totalBytes.Add(uint64(rn))
							_, _ = listener.WriteToUDP(rBuf[:rn], &cAddrCopy)
						}
					}
				}(key, sess)
			}
		}
		sessionsMu.Unlock()

		if sess != nil {
			sess.lastSeen.Store(time.Now().UnixNano())
			_, _ = sess.upstream.Write(payload)
		}
	}
}
