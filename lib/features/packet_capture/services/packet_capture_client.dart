import '../../../core/channel/method_channels.dart';
import '../models/packet_capture_models.dart';

class PacketCaptureClient {
  const PacketCaptureClient();

  Future<PacketCaptureStatus> startCapture({
    required String interfaceName,
    String clientIp = '',
    String protocol = 'all',
    int port = 0,
    int maxPackets = 5000,
    int durationSec = 60,
  }) async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>(
          'pcapStart',
          <String, Object>{
            'interface': interfaceName,
            'clientIp': clientIp,
            'protocol': protocol,
            'port': port,
            'maxPackets': maxPackets,
            'durationSec': durationSec,
          },
        );
    if (raw is! Map<Object?, Object?>) {
      return const PacketCaptureStatus(
        ok: false,
        message: '抓包通道返回为空',
      );
    }
    return PacketCaptureStatus.fromMap(raw);
  }

  Future<PacketCaptureStatus> stopCapture() async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>('pcapStop');
    if (raw is! Map<Object?, Object?>) {
      return const PacketCaptureStatus();
    }
    return PacketCaptureStatus.fromMap(raw);
  }

  Future<PacketCaptureStatus> clearCapture() async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>('pcapClear');
    if (raw is! Map<Object?, Object?>) {
      return const PacketCaptureStatus();
    }
    return PacketCaptureStatus.fromMap(raw);
  }

  Future<PacketCaptureStatus> inspectStatus() async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>('pcapStatus');
    if (raw is! Map<Object?, Object?>) {
      return const PacketCaptureStatus();
    }
    return PacketCaptureStatus.fromMap(raw);
  }

  Future<PcapExportResult> exportPcapFile({String sourcePath = ''}) async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>(
          'exportPcapFile',
          <String, Object>{
            if (sourcePath.isNotEmpty) 'sourcePath': sourcePath,
          },
        );
    if (raw is! Map<Object?, Object?>) {
      return const PcapExportResult(
        succeeded: false,
        exportedPath: '',
        message: '导出失败',
      );
    }
    return PcapExportResult.fromMap(raw);
  }
}
