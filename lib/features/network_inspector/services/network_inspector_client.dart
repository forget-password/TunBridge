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
