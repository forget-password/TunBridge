import '../../../core/channel/method_channels.dart';
import '../models/adb_models.dart';

class AdbWirelessClient {
  const AdbWirelessClient();

  Future<AdbRuntimeStatus> inspectAdbStatus({
    required String hotspotSubnet,
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'inspectAdbStatus',
        <String, Object>{'hotspotSubnet': hotspotSubnet},
      ),
      'inspectAdbStatus',
    );
    return AdbRuntimeStatus.fromMap(raw);
  }

  Future<AdbActionResult> adbConnect({
    required String host,
    required int port,
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'adbConnect',
        <String, Object>{
          'host': host,
          'port': port,
        },
      ),
      'adbConnect',
    );
    return AdbActionResult.fromMap(raw);
  }

  Future<AdbActionResult> adbPair({
    required String host,
    required int pairingPort,
    required String pairingCode,
    int connectPort = 0,
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'adbPair',
        <String, Object>{
          'host': host,
          'pairingPort': pairingPort,
          'pairingCode': pairingCode,
          'connectPort': connectPort,
        },
      ),
      'adbPair',
    );
    return AdbActionResult.fromMap(raw);
  }

  Future<AdbActionResult> adbDisconnect({
    required String endpoint,
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'adbDisconnect',
        <String, Object>{'endpoint': endpoint},
      ),
      'adbDisconnect',
    );
    return AdbActionResult.fromMap(raw);
  }

  Future<AdbActionResult> adbRestartServer() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('adbRestartServer'),
      'adbRestartServer',
    );
    return AdbActionResult.fromMap(raw);
  }
}
