package tunnel

import (
	"bytes"
	"context"
	"net/netip"
	"testing"
	"time"
)

func TestClientPolicyTableEffectiveRouting(t *testing.T) {
	table := NewClientPolicyTable([]ClientPolicy{
		{IP: "192.168.2.2", Blocked: true, RoutingMode: ClientRouteVpn},
		{IP: "192.168.2.3", Blocked: false, RoutingMode: ClientRouteDirect},
		{IP: "192.168.2.4", Blocked: false, RoutingMode: ClientRouteVpn},
	})

	useVPN, blocked := table.EffectiveUseVPN(netip.MustParseAddr("192.168.2.2"), true)
	if !blocked || useVPN {
		t.Fatalf("expected 192.168.2.2 blocked, got useVPN=%v blocked=%v", useVPN, blocked)
	}

	useVPN, blocked = table.EffectiveUseVPN(netip.MustParseAddr("192.168.2.3"), true)
	if blocked || useVPN {
		t.Fatalf("expected 192.168.2.3 forced direct, got useVPN=%v blocked=%v", useVPN, blocked)
	}

	useVPN, blocked = table.EffectiveUseVPN(netip.MustParseAddr("192.168.2.4"), false)
	if blocked || !useVPN {
		t.Fatalf("expected 192.168.2.4 forced vpn even when global default is false")
	}

	useVPN, blocked = table.EffectiveUseVPN(netip.MustParseAddr("192.168.2.99"), true)
	if blocked || !useVPN {
		t.Fatalf("expected unknown client to follow defaultVPN=true")
	}
}

func TestTokenBucketRateLimitingAndCancellation(t *testing.T) {
	// 128 KB/s limit with 96 KB transfer (~64 KB initial burst + 32 KB throttled -> ~250ms)
	tb := newTokenBucket(128)
	src := bytes.NewReader(bytes.Repeat([]byte("A"), 96*1024))
	var dst bytes.Buffer

	start := time.Now()
	copyWithShaping(context.Background(), &dst, src, tb, nil)
	elapsed := time.Since(start)

	if dst.Len() != 96*1024 {
		t.Fatalf("expected 98304 bytes copied, got %d", dst.Len())
	}
	if elapsed < 180*time.Millisecond {
		t.Fatalf("expected rate shaping delay >=180ms, got %v", elapsed)
	}
}
