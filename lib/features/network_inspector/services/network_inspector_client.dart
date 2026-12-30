import '../../../core/channel/method_channels.dart';
import '../models/network_models.dart';

class NetworkInspectorClient {
  const NetworkInspectorClient();

  Future<LiveDiagnosticsSnapshot> collectSnapshot() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.diagnostics
          .invokeMethod<Map<Object?, Object?>>('collectSnapshot'),
      'collectSnapshot',
    );
    return LiveDiagnosticsSnapshot.fromMap(raw);
  }

  Future<List<HotspotClientLease>?> refreshConnectedClients() async {
    final Object? raw = await TunBridgeChannels.diagnostics
        .invokeMethod<Object?>('refreshConnectedClients');
    if (raw is! List<Object?>) {
      return null;
    }
    return raw.whereType<Map<Object?, Object?>>().map((m) {
      return HotspotClientLease(
        hostname: m['hostname'] as String,
        ipAddress: m['ipAddress'] as String,
        macAddress: m['macAddress'] as String,
        activeSessions: (m['activeSessions'] as num?)?.toInt() ?? 0,
        rateLabel: m['rateLabel'] as String,
      );
    }).toList(growable: false);
  }

  Future<HostVpnHealthReport> verifyHostVpnHealth(int mixedPort) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'verifyHostVpnHealth',
        <String, Object>{'mixedPort': mixedPort},
      ),
      'verifyHostVpnHealth',
    );
    return HostVpnHealthReport.fromMap(raw);
  }
}
