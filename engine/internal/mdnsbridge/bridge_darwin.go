//go:build darwin

package mdnsbridge

import (
	"fmt"
	"net"
	"sync"
	"time"

	"golang.org/x/sys/unix"
)

const (
	mdnsMulticastIPv4 = "224.0.0.251"
	mdnsPort          = 5353
	maxCachedRecords  = 16
	cacheTTL          = 20 * time.Second
)

type Config struct {
	BridgeIf     string
	BridgeSubnet string
	UpstreamIf   string
}

type cachedAnnouncement struct {
	srcIP   [4]byte
	srcPort uint16
	key     string
	payload []byte
	seenAt  time.Time
}

// Bridge performs strictly scoped, memory-only mDNS collaboration reflection
// between the hotspot bridge interface (e.g. bridge100) and local desktop
// collaboration apps bound only to the wired upstream interface (e.g. en7).
//
// Zero packets are ever reflected onto the physical upstream wire: hotspot
// responses are delivered unicast over kernel loopback (lo0) directly to the
// local upstreamIP collaboration sockets while preserving original hotspot client
// source IPv4 addresses.
type Bridge struct {
	cfg Config

	rxFD  int
	txFD  int
	rawFD int

	stopCh    chan struct{}
	closeOnce sync.Once
	wg        sync.WaitGroup

	mu               sync.Mutex
	bridgeIP         [4]byte
	upstreamIP       [4]byte
	hasBridgeIP      bool
	hasUpstreamIP    bool
	bridgeNet        *net.IPNet
	unicastPorts     []uint16
	cache            map[string]cachedAnnouncement
	lastReverseQuery map[[4]byte]time.Time
}

func Start(cfg Config) (*Bridge, error) {
	if cfg.BridgeIf == "" || cfg.BridgeSubnet == "" || cfg.UpstreamIf == "" {
		return nil, fmt.Errorf("incomplete mdnsbridge config")
	}
	_, ipNet, err := net.ParseCIDR(cfg.BridgeSubnet)
	if err != nil {
		return nil, fmt.Errorf("parse bridgeSubnet %q: %w", cfg.BridgeSubnet, err)
	}

	bridgeIP, okBridge := interfaceIPv4(cfg.BridgeIf)
	if !okBridge {
		return nil, fmt.Errorf("bridge interface %s has no IPv4 address", cfg.BridgeIf)
	}
	upstreamIP, okUp := interfaceIPv4(cfg.UpstreamIf)

	rxFD, err := openBridgeMulticastReceiver(bridgeIP)
	if err != nil {
		return nil, fmt.Errorf("open bridge mDNS receiver: %w", err)
	}

	txFD, err := openBridgeMulticastSender(bridgeIP)
	if err != nil {
		_ = unix.Close(rxFD)
		return nil, fmt.Errorf("open bridge mDNS sender: %w", err)
	}

	rawFD, err := openLoopbackRawSocket()
	if err != nil {
		_ = unix.Close(txFD)
		_ = unix.Close(rxFD)
		return nil, fmt.Errorf("open loopback raw socket: %w", err)
	}

	b := &Bridge{
		cfg:              cfg,
		rxFD:             rxFD,
		txFD:             txFD,
		rawFD:            rawFD,
		stopCh:           make(chan struct{}),
		bridgeIP:         bridgeIP,
		upstreamIP:       upstreamIP,
		hasBridgeIP:      okBridge,
		hasUpstreamIP:    okUp,
		bridgeNet:        ipNet,
		cache:            make(map[string]cachedAnnouncement),
		lastReverseQuery: make(map[[4]byte]time.Time),
	}
	if okUp {
		b.unicastPorts = DiscoverMdnsAppUnicastPorts(upstreamIP)
	}

	b.wg.Add(2)
	go b.readBridgeLoop()
	go b.coordinatorLoop()

	return b, nil
}

func (b *Bridge) Close() {
	b.closeOnce.Do(func() {
		close(b.stopCh)
		_ = unix.Close(b.rxFD)
		_ = unix.Close(b.txFD)
		_ = unix.Close(b.rawFD)
		b.wg.Wait()
	})
}

func (b *Bridge) readBridgeLoop() {
	defer b.wg.Done()
	buf := make([]byte, 2048)

	for {
		n, from, err := unix.Recvfrom(b.rxFD, buf, 0)
		if err != nil {
			select {
			case <-b.stopCh:
				return
			default:
			}
			if err == unix.EINTR || err == unix.EAGAIN {
				continue
			}
			return
		}
		if n < 12 {
			continue
		}
		sa4, ok := from.(*unix.SockaddrInet4)
		if !ok {
			continue
		}
		srcIP := sa4.Addr
		srcPort := uint16(sa4.Port)
		if srcPort == 0 {
			srcPort = mdnsPort
		}

		b.mu.Lock()
		bridgeIP := b.bridgeIP
		hasBridge := b.hasBridgeIP
		inSubnet := b.bridgeNet.Contains(net.IP(srcIP[:]))
		b.mu.Unlock()

		// Only process packets originating from hotspot client devices (never self)
		if !inSubnet || (hasBridge && srcIP == bridgeIP) {
			continue
		}

		pkt := make([]byte, n)
		copy(pkt, buf[:n])

		allowed, isResp, svcKey := InspectCollaborationPacket(pkt)
		if !allowed {
			continue
		}

		now := time.Now()
		b.mu.Lock()
		hasUp := b.hasUpstreamIP
		upIP := b.upstreamIP
		ports := append([]uint16(nil), b.unicastPorts...)
		shouldReverseProbe := false

		if isResp {
			cacheKey := fmt.Sprintf("%d.%d.%d.%d|%s", srcIP[0], srcIP[1], srcIP[2], srcIP[3], svcKey)
			if len(b.cache) >= maxCachedRecords {
				if _, exists := b.cache[cacheKey]; !exists {
					b.pruneExpiredLocked(now)
				}
			}
			if len(b.cache) < maxCachedRecords {
				b.cache[cacheKey] = cachedAnnouncement{
					srcIP:   srcIP,
					srcPort: srcPort,
					key:     svcKey,
					payload: pkt,
					seenAt:  now,
				}
			}
			if now.Sub(b.lastReverseQuery[srcIP]) >= 5*time.Second {
				b.lastReverseQuery[srcIP] = now
				shouldReverseProbe = true
			}
		}
		b.mu.Unlock()

		if !hasUp {
			continue
		}

		if isResp {
			b.injectToUpstreamLocal(srcIP, upIP, srcPort, ports, pkt)
			if shouldReverseProbe && len(ports) > 0 {
				qu := BuildLyraPtrQuery(true)
				for _, p := range ports {
					b.sendLoopbackRaw(srcIP, upIP, mdnsPort, p, qu)
				}
			}
		} else {
			quQuery := WithUnicastResponseBit(pkt)
			b.injectToUpstreamLocal(srcIP, upIP, srcPort, ports, quQuery)
		}
	}
}

func (b *Bridge) coordinatorLoop() {
	defer b.wg.Done()

	// Initial gentle probe on startup if a collaboration app is already listening
	b.mu.Lock()
	initialActive := b.hasUpstreamIP && len(b.unicastPorts) > 0
	b.mu.Unlock()
	if initialActive {
		b.probeBridgeHotspot()
	}

	replayTicker := time.NewTicker(3500 * time.Millisecond)
	portScanTicker := time.NewTicker(6 * time.Second)
	probeTicker := time.NewTicker(45 * time.Second)
	defer replayTicker.Stop()
	defer portScanTicker.Stop()
	defer probeTicker.Stop()

	for {
		select {
		case <-b.stopCh:
			return
		case <-portScanTicker.C:
			newPortDetected := b.refreshEndpointsAndPorts()
			if newPortDetected {
				b.probeBridgeHotspot()
			}
		case <-replayTicker.C:
			b.replayCachedToUpstreamLocal()
		case <-probeTicker.C:
			// Only send a Wi-Fi multicast probe onto bridge100 (ap1) when no hotspot
			// collaboration device is cached yet, avoiding periodic Wi-Fi basic-rate multicast stalls.
			b.mu.Lock()
			needDiscoveryProbe := b.hasUpstreamIP && len(b.unicastPorts) > 0 && len(b.cache) == 0
			b.mu.Unlock()
			if needDiscoveryProbe {
				b.probeBridgeHotspot()
			}
		}
	}
}

func (b *Bridge) refreshEndpointsAndPorts() bool {
	upIP, okUp := interfaceIPv4(b.cfg.UpstreamIf)
	brIP, okBr := interfaceIPv4(b.cfg.BridgeIf)
	var ports []uint16
	if okUp {
		ports = DiscoverMdnsAppUnicastPorts(upIP)
	}

	b.mu.Lock()
	defer b.mu.Unlock()

	if okBr {
		b.bridgeIP = brIP
		b.hasBridgeIP = true
	}
	prevSet := make(map[uint16]struct{}, len(b.unicastPorts))
	for _, p := range b.unicastPorts {
		prevSet[p] = struct{}{}
	}
	newDetected := false
	for _, p := range ports {
		if _, seen := prevSet[p]; !seen {
			newDetected = true
			break
		}
	}
	b.upstreamIP = upIP
	b.hasUpstreamIP = okUp
	b.unicastPorts = ports
	b.pruneExpiredLocked(time.Now())
	return newDetected
}

func (b *Bridge) replayCachedToUpstreamLocal() {
	now := time.Now()
	b.mu.Lock()
	if !b.hasUpstreamIP || len(b.unicastPorts) == 0 || len(b.cache) == 0 {
		b.mu.Unlock()
		return
	}
	upIP := b.upstreamIP
	ports := append([]uint16(nil), b.unicastPorts...)
	items := make([]cachedAnnouncement, 0, len(b.cache))
	var reverseTargets [][4]byte
	for k, item := range b.cache {
		if now.Sub(item.seenAt) > cacheTTL {
			delete(b.cache, k)
			continue
		}
		items = append(items, item)
		if now.Sub(b.lastReverseQuery[item.srcIP]) >= 6*time.Second {
			b.lastReverseQuery[item.srcIP] = now
			reverseTargets = append(reverseTargets, item.srcIP)
		}
	}
	b.mu.Unlock()

	for _, item := range items {
		for _, p := range ports {
			b.sendLoopbackRaw(item.srcIP, upIP, item.srcPort, p, item.payload)
		}
	}
	if len(reverseTargets) > 0 {
		qu := BuildLyraPtrQuery(true)
		for _, clientIP := range reverseTargets {
			for _, p := range ports {
				b.sendLoopbackRaw(clientIP, upIP, mdnsPort, p, qu)
			}
		}
	}
}

func (b *Bridge) pruneExpiredLocked(now time.Time) {
	for k, v := range b.cache {
		if now.Sub(v.seenAt) > cacheTTL {
			delete(b.cache, k)
		}
	}
}

func (b *Bridge) probeBridgeHotspot() {
	query := BuildLyraPtrQuery(false)
	dst := &unix.SockaddrInet4{
		Port: mdnsPort,
		Addr: [4]byte{224, 0, 0, 251},
	}
	_ = unix.Sendto(b.txFD, query, 0, dst)
}

func (b *Bridge) injectToUpstreamLocal(srcIP, upIP [4]byte, srcPort uint16, uniPorts []uint16, payload []byte) {
	sent5353 := false
	for _, p := range uniPorts {
		if p == mdnsPort {
			sent5353 = true
		}
		b.sendLoopbackRaw(srcIP, upIP, srcPort, p, payload)
	}
	if !sent5353 {
		b.sendLoopbackRaw(srcIP, upIP, srcPort, mdnsPort, payload)
	}
}

func (b *Bridge) sendLoopbackRaw(srcIP, dstIP [4]byte, srcPort, dstPort uint16, payload []byte) {
	rawPkt := BuildRawIPv4UDP(srcIP, dstIP, srcPort, dstPort, payload)
	dst := &unix.SockaddrInet4{
		Port: int(dstPort),
		Addr: dstIP,
	}
	_ = unix.Sendto(b.rawFD, rawPkt, 0, dst)
}

func interfaceIPv4(ifName string) ([4]byte, bool) {
	var zero [4]byte
	ifi, err := net.InterfaceByName(ifName)
	if err != nil {
		return zero, false
	}
	addrs, err := ifi.Addrs()
	if err != nil {
		return zero, false
	}
	for _, a := range addrs {
		var ip net.IP
		switch v := a.(type) {
		case *net.IPNet:
			ip = v.IP
		case *net.IPAddr:
			ip = v.IP
		}
		ip4 := ip.To4()
		if ip4 == nil || ip4.IsLoopback() {
			continue
		}
		var out [4]byte
		copy(out[:], ip4)
		return out, true
	}
	return zero, false
}

func openBridgeMulticastReceiver(bridgeIP [4]byte) (int, error) {
	fd, err := unix.Socket(unix.AF_INET, unix.SOCK_DGRAM, unix.IPPROTO_UDP)
	if err != nil {
		return -1, err
	}
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_REUSEADDR, 1)
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_REUSEPORT, 1)
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_NOSIGPIPE, 1)

	if err := unix.Bind(fd, &unix.SockaddrInet4{Port: mdnsPort}); err != nil {
		_ = unix.Close(fd)
		return -1, err
	}

	mreq := &unix.IPMreq{
		Multiaddr: [4]byte{224, 0, 0, 251},
		Interface: bridgeIP,
	}
	if err := unix.SetsockoptIPMreq(fd, unix.IPPROTO_IP, unix.IP_ADD_MEMBERSHIP, mreq); err != nil {
		_ = unix.Close(fd)
		return -1, err
	}
	return fd, nil
}

func openBridgeMulticastSender(bridgeIP [4]byte) (int, error) {
	fd, err := unix.Socket(unix.AF_INET, unix.SOCK_DGRAM, unix.IPPROTO_UDP)
	if err != nil {
		return -1, err
	}
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_REUSEADDR, 1)
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_REUSEPORT, 1)
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_NOSIGPIPE, 1)

	if err := unix.Bind(fd, &unix.SockaddrInet4{Port: mdnsPort, Addr: bridgeIP}); err != nil {
		_ = unix.Close(fd)
		return -1, err
	}
	if err := unix.SetsockoptInet4Addr(fd, unix.IPPROTO_IP, unix.IP_MULTICAST_IF, bridgeIP); err != nil {
		_ = unix.Close(fd)
		return -1, err
	}
	_ = unix.SetsockoptByte(fd, unix.IPPROTO_IP, unix.IP_MULTICAST_TTL, 255)
	_ = unix.SetsockoptByte(fd, unix.IPPROTO_IP, unix.IP_MULTICAST_LOOP, 0)
	return fd, nil
}

func openLoopbackRawSocket() (int, error) {
	fd, err := unix.Socket(unix.AF_INET, unix.SOCK_RAW, unix.IPPROTO_RAW)
	if err != nil {
		return -1, err
	}
	_ = unix.SetsockoptInt(fd, unix.SOL_SOCKET, unix.SO_NOSIGPIPE, 1)
	if err := unix.SetsockoptInt(fd, unix.IPPROTO_IP, unix.IP_HDRINCL, 1); err != nil {
		_ = unix.Close(fd)
		return -1, err
	}
	return fd, nil
}
