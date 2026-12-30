class CapturedPacketItem {
  const CapturedPacketItem({
    required this.seq,
    required this.timestamp,
    required this.protocol,
    required this.src,
    required this.dst,
    required this.length,
    required this.info,
  });

  final int seq;
  final String timestamp;
  final String protocol;
  final String src;
  final String dst;
  final int length;
  final String info;

  factory CapturedPacketItem.fromMap(Map<Object?, Object?> raw) {
    return CapturedPacketItem(
      seq: (raw['seq'] as num?)?.toInt() ?? 0,
      timestamp: (raw['timestamp'] as String?) ?? '',
      protocol: (raw['protocol'] as String?) ?? 'IP',
      src: (raw['src'] as String?) ?? '',
      dst: (raw['dst'] as String?) ?? '',
      length: (raw['length'] as num?)?.toInt() ?? 0,
      info: (raw['info'] as String?) ?? '',
    );
  }
}

class PacketCaptureStatus {
  const PacketCaptureStatus({
    this.ok = true,
    this.capturing = false,
    this.interfaceName = 'bridge100',
    this.filterSummary = '',
    this.capturedPackets = 0,
    this.capturedBytes = 0,
    this.pcapFilePath = '',
    this.elapsedSec = 0,
    this.packets = const <CapturedPacketItem>[],
    this.message = '',
  });

  final bool ok;
  final bool capturing;
  final String interfaceName;
  final String filterSummary;
  final int capturedPackets;
  final int capturedBytes;
  final String pcapFilePath;
  final int elapsedSec;
  final List<CapturedPacketItem> packets;
  final String message;

  bool get hasExportablePcap => pcapFilePath.isNotEmpty || capturedPackets > 0;

  factory PacketCaptureStatus.fromMap(Map<Object?, Object?> raw) {
    final List<Object?> rawPackets =
        (raw['packets'] as List<Object?>?) ?? const <Object?>[];
    return PacketCaptureStatus(
      ok: (raw['ok'] as bool?) ?? true,
      capturing: (raw['capturing'] as bool?) ?? false,
      interfaceName: (raw['interface'] as String?) ?? 'bridge100',
      filterSummary: (raw['filterSummary'] as String?) ?? '',
      capturedPackets: (raw['capturedPackets'] as num?)?.toInt() ?? 0,
      capturedBytes: (raw['capturedBytes'] as num?)?.toInt() ?? 0,
      pcapFilePath: (raw['pcapFilePath'] as String?) ?? '',
      elapsedSec: (raw['elapsedSec'] as num?)?.toInt() ?? 0,
      packets: rawPackets
          .whereType<Map<Object?, Object?>>()
          .map(CapturedPacketItem.fromMap)
          .toList(growable: false),
      message: (raw['message'] as String?) ?? '',
    );
  }
}

class PcapExportResult {
  const PcapExportResult({
    required this.succeeded,
    required this.exportedPath,
    required this.message,
  });

  final bool succeeded;
  final String exportedPath;
  final String message;

  factory PcapExportResult.fromMap(Map<Object?, Object?> raw) {
    return PcapExportResult(
      succeeded: (raw['succeeded'] as bool?) ?? false,
      exportedPath: (raw['exportedPath'] as String?) ?? '',
      message: (raw['message'] as String?) ?? '',
    );
  }
}
