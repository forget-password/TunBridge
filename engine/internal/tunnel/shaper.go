package tunnel

import (
	"context"
	"io"
	"net/netip"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	ClientRouteFollow = "follow"
	ClientRouteVpn    = "vpn"
	ClientRouteDirect = "direct"

	shaperChunkSize = 32 * 1024
)

var (
	streamBufPool = sync.Pool{
		New: func() any {
			b := make([]byte, shaperChunkSize)
			return &b
		},
	}
	packetBufPool = sync.Pool{
		New: func() any {
			b := make([]byte, 4096)
			return &b
		},
	}
)

// ClientPolicy defines per-device access, routing, and bandwidth shaping rules.
// RxLimitKbps and TxLimitKbps are in KiB/s (1024 bytes/sec) to match TunBridge UI metrics.
type ClientPolicy struct {
	IP          string `json:"ip"`
	MAC         string `json:"mac,omitempty"`
	Name        string `json:"name,omitempty"`
	Blocked     bool   `json:"blocked"`
	RoutingMode string `json:"routingMode"` // "follow" | "vpn" | "direct"
	RxLimitKbps int    `json:"rxLimitKbps"` // Download limit in KB/s (0 = unlimited)
	TxLimitKbps int    `json:"txLimitKbps"` // Upload limit in KB/s (0 = unlimited)
}

// ClientMetric reports live per-device active session count and throughput (KB/s).
type ClientMetric struct {
	IP             string  `json:"ip"`
	ActiveSessions int     `json:"activeSessions"`
	RxKbps         float64 `json:"rxKbps"`
	TxKbps         float64 `json:"txKbps"`
	TotalRxBytes   uint64  `json:"totalRxBytes"`
	TotalTxBytes   uint64  `json:"totalTxBytes"`
}

type tokenBucket struct {
	mu         sync.Mutex
	rateBytes  float64
	burstBytes float64
	tokens     float64
	lastRefill time.Time
}

func newTokenBucket(limitKBps int) *tokenBucket {
	if limitKBps <= 0 {
		return nil
	}
	rate := float64(limitKBps) * 1024.0
	burst := rate * 0.5
	if burst < 32768 {
		burst = 32768
	}
	return &tokenBucket{
		rateBytes:  rate,
		burstBytes: burst,
		tokens:     burst,
		lastRefill: time.Now(),
	}
}

func (tb *tokenBucket) WaitN(ctx context.Context, n int) error {
	if tb == nil || n <= 0 {
		return nil
	}
	tb.mu.Lock()
	now := time.Now()
	elapsed := now.Sub(tb.lastRefill).Seconds()
	if elapsed > 0 {
		tb.tokens += elapsed * tb.rateBytes
		if tb.tokens > tb.burstBytes {
			tb.tokens = tb.burstBytes
		}
		tb.lastRefill = now
	}
	tb.tokens -= float64(n)
	var waitDur time.Duration
	if tb.tokens < 0 {
		waitSec := (-tb.tokens) / tb.rateBytes
		waitDur = time.Duration(waitSec * float64(time.Second))
	}
	tb.mu.Unlock()

	if waitDur <= 0 {
		return nil
	}
	timer := time.NewTimer(waitDur)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
}

type clientRuntimeState struct {
	policy         ClientPolicy
	rxBucket       *tokenBucket
	txBucket       *tokenBucket
	activeSessions atomic.Int32
	rxBytes        atomic.Uint64
	txBytes        atomic.Uint64

	rateMu     sync.Mutex
	prevAt     time.Time
	prevRx     uint64
	prevTx     uint64
	lastRxKbps float64
	lastTxKbps float64
}

type ClientPolicyTable struct {
	mu      sync.RWMutex
	clients map[netip.Addr]*clientRuntimeState
}

func NewClientPolicyTable(policies []ClientPolicy) *ClientPolicyTable {
	t := &ClientPolicyTable{
		clients: make(map[netip.Addr]*clientRuntimeState, len(policies)),
	}
	for _, p := range policies {
		addr, err := netip.ParseAddr(strings.TrimSpace(p.IP))
		if err != nil || !addr.Is4() {
			continue
		}
		t.clients[addr] = &clientRuntimeState{
			policy:   p,
			rxBucket: newTokenBucket(p.RxLimitKbps),
			txBucket: newTokenBucket(p.TxLimitKbps),
			prevAt:   time.Now(),
		}
	}
	return t
}

func (t *ClientPolicyTable) getOrCreate(ip netip.Addr) *clientRuntimeState {
	t.mu.RLock()
	st, ok := t.clients[ip]
	t.mu.RUnlock()
	if ok {
		return st
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	if st, ok = t.clients[ip]; ok {
		return st
	}
	st = &clientRuntimeState{
		policy: ClientPolicy{
			IP:          ip.String(),
			RoutingMode: ClientRouteFollow,
		},
		prevAt: time.Now(),
	}
	t.clients[ip] = st
	return st
}

// EffectiveUseVPN determines whether traffic from clientIP should traverse SOCKS5 VPN
// or exit directly via the physical upstream NIC.
func (t *ClientPolicyTable) EffectiveUseVPN(clientIP netip.Addr, defaultVPN bool) (useVPN bool, blocked bool) {
	t.mu.RLock()
	st, ok := t.clients[clientIP]
	t.mu.RUnlock()
	if !ok {
		return defaultVPN, false
	}
	if st.policy.Blocked {
		return false, true
	}
	switch st.policy.RoutingMode {
	case ClientRouteVpn:
		return true, false
	case ClientRouteDirect:
		return false, false
	default:
		return defaultVPN, false
	}
}

func (t *ClientPolicyTable) SnapshotMetrics() map[string]ClientMetric {
	now := time.Now()
	t.mu.RLock()
	list := make([]*clientRuntimeState, 0, len(t.clients))
	ips := make([]string, 0, len(t.clients))
	for ip, st := range t.clients {
		list = append(list, st)
		ips = append(ips, ip.String())
	}
	t.mu.RUnlock()

	out := make(map[string]ClientMetric, len(list))
	for i, st := range list {
		curRx := st.rxBytes.Load()
		curTx := st.txBytes.Load()
		sessions := int(st.activeSessions.Load())

		st.rateMu.Lock()
		dt := now.Sub(st.prevAt).Seconds()
		if dt >= 0.25 {
			if curRx >= st.prevRx {
				st.lastRxKbps = float64(curRx-st.prevRx) / 1024.0 / dt
			}
			if curTx >= st.prevTx {
				st.lastTxKbps = float64(curTx-st.prevTx) / 1024.0 / dt
			}
			st.prevRx = curRx
			st.prevTx = curTx
			st.prevAt = now
		}
		rxKbps := st.lastRxKbps
		txKbps := st.lastTxKbps
		st.rateMu.Unlock()

		if sessions == 0 && curRx == 0 && curTx == 0 {
			continue
		}
		out[ips[i]] = ClientMetric{
			IP:             ips[i],
			ActiveSessions: sessions,
			RxKbps:         rxKbps,
			TxKbps:         txKbps,
			TotalRxBytes:   curRx,
			TotalTxBytes:   curTx,
		}
	}
	return out
}

func copyWithShaping(
	ctx context.Context,
	dst io.Writer,
	src io.Reader,
	bucket *tokenBucket,
	counter *atomic.Uint64,
) {
	bufPtr := streamBufPool.Get().(*[]byte)
	defer streamBufPool.Put(bufPtr)
	buf := *bufPtr

	// Fast path when unlimited: zero lock / timer overhead, pooled 32 KiB buffer
	if bucket == nil {
		for {
			nr, rErr := src.Read(buf)
			if nr > 0 {
				nw, wErr := dst.Write(buf[:nr])
				if nw > 0 && counter != nil {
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

	// Shaped path: slice reads into <=16 KiB steps for smooth sub-20ms pacing
	stepBuf := buf[:16*1024]
	for {
		nr, rErr := src.Read(stepBuf)
		if nr > 0 {
			if err := bucket.WaitN(ctx, nr); err != nil {
				return
			}
			nw, wErr := dst.Write(stepBuf[:nr])
			if nw > 0 && counter != nil {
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
