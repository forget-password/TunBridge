import '../../../core/channel/method_channels.dart';
import '../models/audit_models.dart';

class BaselineAuditClient {
  const BaselineAuditClient();

  Future<SystemSnapshotRecord> captureSnapshot(String reason) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'captureSnapshot',
        <String, Object>{'reason': reason},
      ),
      'captureSnapshot',
    );
    return SystemSnapshotRecord.fromMap(raw);
  }

  Future<List<SystemSnapshotRecord>> listSnapshots() async {
    final List<Object?> rawList = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<List<Object?>>('listSnapshots'),
      'listSnapshots',
    );
    return rawList
        .map((e) => SystemSnapshotRecord.fromMap(e as Map<Object?, Object?>))
        .toList(growable: false);
  }

  Future<BaselineVerificationReport> verifyBaseline() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('verifyBaseline'),
      'verifyBaseline',
    );
    return BaselineVerificationReport.fromMap(raw);
  }
}
