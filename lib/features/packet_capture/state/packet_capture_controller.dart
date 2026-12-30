import 'package:flutter/foundation.dart';
import '../../../core/logging/diagnostic_log_store.dart';
import '../models/packet_capture_models.dart';
import '../services/packet_capture_client.dart';

class PacketCaptureController extends ChangeNotifier {
  PacketCaptureController({
    required this.logStore,
    this.client = const PacketCaptureClient(),
  });

  final DiagnosticLogStore logStore;
  final PacketCaptureClient client;

  PacketCaptureStatus status = const PacketCaptureStatus();
  bool _busy = false;
  String selectedInterface = 'bridge100';
  String protocolFilter = 'all';
  String clientIpFilter = '';
  int portFilter = 0;

  bool get isBusy => _busy;
  bool get isCapturing => status.capturing;

  void setSelectedInterface(String iface) {
    if (iface.isEmpty || selectedInterface == iface) return;
    selectedInterface = iface;
    notifyListeners();
  }

  void setProtocolFilter(String proto) {
    if (protocolFilter == proto) return;
    protocolFilter = proto;
    notifyListeners();
  }

  void setClientIpFilter(String ip) {
    clientIpFilter = ip.trim();
  }

  void setPortFilter(int port) {
    portFilter = port >= 0 && port <= 65535 ? port : 0;
  }

  Future<void> pollIfCapturingOrHasRecords() async {
    if (!status.capturing && status.capturedPackets == 0) return;
    try {
      status = await client.inspectStatus();
      notifyListeners();
    } catch (_) {}
  }

  Future<String> startCapture() async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final PacketCaptureStatus next = await client.startCapture(
        interfaceName: selectedInterface,
        clientIp: clientIpFilter,
        protocol: protocolFilter,
        port: portFilter,
        maxPackets: 5000,
        durationSec: 120,
      );
      status = next;
      logStore.append(
        subsystem: 'AUDIT',
        severity: next.ok ? LogSeverity.audit : LogSeverity.warning,
        message: next.message,
      );
      return next.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String> stopCapture() async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final PacketCaptureStatus next = await client.stopCapture();
      status = next;
      logStore.append(
        subsystem: 'AUDIT',
        severity: LogSeverity.info,
        message: next.message,
      );
      return next.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String> clearCapture() async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final PacketCaptureStatus next = await client.clearCapture();
      status = next;
      logStore.append(
        subsystem: 'AUDIT',
        severity: LogSeverity.info,
        message: next.message,
      );
      return next.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String> exportPcap() async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final PcapExportResult res = await client.exportPcapFile(
        sourcePath: status.pcapFilePath,
      );
      logStore.append(
        subsystem: 'AUDIT',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      return res.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
