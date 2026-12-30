//go:build darwin

package tunnel

import (
	"context"
	"encoding/binary"
	"fmt"
	"io"
	"net"
	"sync"
	"sync/atomic"
	"time"

	"golang.org/x/sys/unix"
	"gvisor.dev/gvisor/pkg/buffer"
	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/adapters/gonet"
	"gvisor.dev/gvisor/pkg/tcpip/header"
	"gvisor.dev/gvisor/pkg/tcpip/link/channel"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv4"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv6"
	"gvisor.dev/gvisor/pkg/tcpip/stack"
	"gvisor.dev/gvisor/pkg/tcpip/transport/icmp"
	"gvisor.dev/gvisor/pkg/tcpip/transport/tcp"
	"gvisor.dev/gvisor/pkg/tcpip/transport/udp"
	"gvisor.dev/gvisor/pkg/waiter"

	"tunbridge-helper/internal/dnsmap"
)

const (
	nicID         tcpip.NICID = 1
	channelDepth              = 256
	maxInFlight               = 512
	defaultBufLen             = 16384
)

type EngineConfig struct {
	SocksPort      int
	BlockIPv6      bool
	DefaultUseVPN  bool
	UpstreamIf     string
	CustomDNSRules []dnsmap.CustomRule
	ClientPolicies []ClientPolicy
}

type Engine struct {
	cfg      EngineConfig
	utun     *UtunDevice
	stack    *stack.Stack
	linkEP   *channel.Endpoint
	dns      *dnsmap.Mapper
	policies *ClientPolicyTable
	locked   atomic.Bool
	ctx      context.Context
	cancel   context.CancelFunc
	wg       sync.WaitGroup
	stopOnce sync.Once
}

func StartEngine(cfg EngineConfig) (*Engine, error) {
	// Default backwards-compatible behavior: if SocksPort > 0 and neither DefaultUseVPN
	// nor per-client policies were explicitly disabled, honour cfg.DefaultUseVPN.
	utun, err := OpenUtun()
	if err != nil {
		return nil, err
	}

	s := stack.New(stack.Options{
		NetworkProtocols: []stack.NetworkProtocolFactory{
			ipv4.NewProtocol,
			ipv6.NewProtocol,
		},
		TransportProtocols: []stack.TransportProtocolFactory{
			tcp.NewProtocol,
			udp.NewProtocol,
			icmp.NewProtocol4,
		},
	})

	linkEP := channel.New(channelDepth, utunMTU, "")
	if tcpipErr := s.CreateNIC(nicID, linkEP); tcpipErr != nil {
		_ = utun.Close()
		s.Close()
		return nil, fmt.Errorf("netstack CreateNIC failed: %v", tcpipErr)
	}
	if tcpipErr := s.SetPromiscuousMode(nicID, true); tcpipErr != nil {
		_ = utun.Close()
		s.Close()
		return nil, fmt.Errorf("netstack SetPromiscuousMode failed: %v", tcpipErr)
	}
	if tcpipErr := s.SetSpoofing(nicID, true); tcpipErr != nil {
		_ = utun.Close()
		s.Close()
		return nil, fmt.Errorf("netstack SetSpoofing failed: %v", tcpipErr)
	}

	s.SetRouteTable([]tcpip.Route{
		{Destination: header.IPv4EmptySubnet, NIC: nicID},
		{Destination: header.IPv6EmptySubnet, NIC: nicID},
	})

	mapper := dnsmap.NewMapper()
	mapper.SetRules(cfg.CustomDNSRules)
	if cfg.UpstreamIf != "" {
		upIf := cfg.UpstreamIf
		mapper.SetUpstreamForwarder(func(serverAddr string, query []byte) ([]byte, error) {
			return QueryDNSOverInterface(upIf, serverAddr, query)
		})
	}

	ctx, cancel := context.WithCancel(context.Background())
	eng := &Engine{
		cfg:      cfg,
		utun:     utun,
		stack:    s,
		linkEP:   linkEP,
		dns:      mapper,
		policies: NewClientPolicyTable(cfg.ClientPolicies),
		ctx:      ctx,
		cancel:   cancel,
	}

	tcpFwd := tcp.NewForwarder(s, 0, maxInFlight, eng.handleTCPRequest)
	s.SetTransportProtocolHandler(tcp.ProtocolNumber, tcpFwd.HandlePacket)

	udpFwd := udp.NewForwarder(s, eng.handleUDPRequest)
	s.SetTransportProtocolHandler(udp.ProtocolNumber, udpFwd.HandlePacket)

	eng.wg.Add(3)
	go eng.readUtunLoop(ctx)
	go eng.writeUtunLoop(ctx)
	go eng.healthWatchLoop(ctx)

	return eng, nil
}

func (e *Engine) UtunName() string {
	return e.utun.Name
}

func (e *Engine) IsKillSwitchLocked() bool {
	return e.locked.Load()
}

func (e *Engine) SnapshotClientMetrics() map[string]ClientMetric {
	return e.policies.SnapshotMetrics()
}

func (e *Engine) Close() {
	e.stopOnce.Do(func() {
		e.cancel()
		_ = e.utun.Close()
		e.linkEP.Close()
		e.stack.Close()
		e.wg.Wait()
	})
}

func (e *Engine) readUtunLoop(ctx context.Context) {
	defer func() {
		_ = recover()
		e.wg.Done()
	}()
	buf := make([]byte, defaultBufLen)
	for {
		pkt, family, err := e.utun.ReadPacket(ctx, buf)
		if err != nil {
			return
		}
		if len(pkt) == 0 {
			continue
		}
		var proto tcpip.NetworkProtocolNumber
		switch family {
		case unix.AF_INET:
			proto = header.IPv4ProtocolNumber
		case unix.AF_INET6:
			proto = header.IPv6ProtocolNumber
		default:
			continue
		}
		pktCopy := append([]byte(nil), pkt...)
		pb := stack.NewPacketBuffer(stack.PacketBufferOptions{
			Payload: buffer.MakeWithData(pktCopy),
		})
		e.linkEP.InjectInbound(proto, pb)
		pb.DecRef()
	}
}

func (e *Engine) writeUtunLoop(ctx context.Context) {
	defer func() {
		_ = recover()
		e.wg.Done()
	}()
	for {
		pb := e.linkEP.ReadContext(ctx)
		if pb == nil {
			return
		}
		var family uint32
		switch pb.NetworkProtocolNumber {
		case header.IPv4ProtocolNumber:
			family = unix.AF_INET
		case header.IPv6ProtocolNumber:
			family = unix.AF_INET6
		default:
			pb.DecRef()
			continue
		}
		view := pb.ToView()
		data := view.AsSlice()
		_ = e.utun.WritePacket(data, family)
		view.Release()
		pb.DecRef()
	}
}

func (e *Engine) healthWatchLoop(ctx context.Context) {
	defer func() {
		_ = recover()
		e.wg.Done()
	}()
	if e.cfg.SocksPort <= 0 {
		e.locked.Store(false)
		<-ctx.Done()
		return
	}
	ticker := time.NewTicker(2 * time.Second)
	defer ticker.Stop()

	check := func() {
		err := ProbeSocks5(e.cfg.SocksPort)
		e.locked.Store(err != nil)
	}
	check()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			check()
		}
	}
}

func (e *Engine) handleTCPRequest(r *tcp.ForwarderRequest) {
	id := r.ID()
	dstIP := id.Local.Addr().Unmap()
	clientIP := id.Remote.Addr().Unmap()
	if !dstIP.IsValid() {
		r.Complete(true)
		return
	}
	dstPort := id.Local.Port()

	useVPN, blocked := e.policies.EffectiveUseVPN(clientIP, e.cfg.DefaultUseVPN)
	if blocked {
		r.Complete(true)
		return
	}
	if useVPN && (e.cfg.SocksPort <= 0 || e.locked.Load()) && dstPort != 53 {
		r.Complete(true)
		return
	}

	var wq waiter.Queue
	ep, tcpipErr := r.CreateEndpoint(&wq)
	if tcpipErr != nil {
		r.Complete(true)
		return
	}
	r.Complete(false)

	clientConn := gonet.NewTCPConn(&wq, ep)
	go func() {
		defer func() {
			_ = recover()
			_ = clientConn.Close()
		}()

		if dstPort == 53 && dstIP.String() == utunPeerIP {
			e.handleDNSOverTCP(clientConn, useVPN)
			return
		}

		st := e.policies.getOrCreate(clientIP)
		st.activeSessions.Add(1)
		defer st.activeSessions.Add(-1)

		var (
			upstreamConn net.Conn
			err          error
		)
		// If destination is a static private/LAN IP returned by a Custom DNS Hosts rule,
		// or client is configured for Direct routing, dial directly over physical upstreamIf.
		if !useVPN || (e.dns.IsStaticHostsIP(dstIP) && dstIP.IsPrivate()) {
			upstreamConn, err = DialDirectTCP(e.ctx, e.cfg.UpstreamIf, dstIP, dstPort)
		} else {
			domain, _ := e.dns.LookupDomain(dstIP)
			upstreamConn, err = DialSocks5TCP(e.cfg.SocksPort, domain, dstIP, dstPort)
		}
		if err != nil {
			return
		}
		defer upstreamConn.Close()

		var wg sync.WaitGroup
		wg.Add(2)
		go func() {
			defer wg.Done()
			// Client upload (clientConn -> upstreamConn) shaped by txBucket
			copyWithShaping(e.ctx, upstreamConn, clientConn, st.txBucket, &st.txBytes)
			_ = upstreamConn.SetReadDeadline(time.Now().Add(200 * time.Millisecond))
		}()
		go func() {
			defer wg.Done()
			// Client download (upstreamConn -> clientConn) shaped by rxBucket
			copyWithShaping(e.ctx, clientConn, upstreamConn, st.rxBucket, &st.rxBytes)
			_ = clientConn.SetReadDeadline(time.Now().Add(200 * time.Millisecond))
		}()
		wg.Wait()
	}()
}

func (e *Engine) handleDNSOverTCP(conn *gonet.TCPConn, useFakeIP bool) {
	_ = conn.SetDeadline(time.Now().Add(3 * time.Second))
	var lenBuf [2]byte
	if _, err := io.ReadFull(conn, lenBuf[:]); err != nil {
		return
	}
	msgLen := int(binary.BigEndian.Uint16(lenBuf[:]))
	if msgLen <= 0 || msgLen > 4096 {
		return
	}
	req := make([]byte, msgLen)
	if _, err := io.ReadFull(conn, req); err != nil {
		return
	}
	resp, err := e.dns.HandleClientQuery(req, e.cfg.BlockIPv6, useFakeIP)
	if err != nil {
		return
	}
	out := make([]byte, 2+len(resp))
	binary.BigEndian.PutUint16(out[:2], uint16(len(resp)))
	copy(out[2:], resp)
	_, _ = conn.Write(out)
}

func (e *Engine) handleUDPRequest(r *udp.ForwarderRequest) bool {
	id := r.ID()
	dstIP := id.Local.Addr().Unmap()
	clientIP := id.Remote.Addr().Unmap()
	if !dstIP.IsValid() {
		return false
	}
	dstPort := id.Local.Port()

	useVPN, blocked := e.policies.EffectiveUseVPN(clientIP, e.cfg.DefaultUseVPN)
	if blocked {
		return true
	}
	if useVPN && (e.cfg.SocksPort <= 0 || e.locked.Load()) && dstPort != 53 {
		return true
	}

	var wq waiter.Queue
	ep, tcpipErr := r.CreateEndpoint(&wq)
	if tcpipErr != nil {
		return false
	}
	conn := gonet.NewUDPConn(&wq, ep)

	go func() {
		defer func() {
			_ = recover()
			_ = conn.Close()
		}()
		_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
		buf := make([]byte, 4096)
		n, err := conn.Read(buf)
		if err != nil || n == 0 {
			return
		}
		payload := buf[:n]

		if dstPort == 53 {
			resp, err := e.dns.HandleClientQuery(payload, e.cfg.BlockIPv6, useVPN)
			if err == nil {
				_, _ = conn.Write(resp)
			}
			return
		}

		st := e.policies.getOrCreate(clientIP)
		if st.txBucket != nil {
			if err := st.txBucket.WaitN(e.ctx, len(payload)); err != nil {
				return
			}
		}
		st.txBytes.Add(uint64(len(payload)))

		var resp []byte
		if !useVPN || (e.dns.IsStaticHostsIP(dstIP) && dstIP.IsPrivate()) {
			resp, err = RelayDirectUDP(e.cfg.UpstreamIf, dstIP, dstPort, payload)
		} else {
			domain, _ := e.dns.LookupDomain(dstIP)
			resp, err = RelaySocks5UDP(e.cfg.SocksPort, domain, dstIP, dstPort, payload)
		}
		if err == nil && len(resp) > 0 {
			if st.rxBucket != nil {
				if err := st.rxBucket.WaitN(e.ctx, len(resp)); err != nil {
					return
				}
			}
			st.rxBytes.Add(uint64(len(resp)))
			_, _ = conn.Write(resp)
		}
	}()
	return true
}
