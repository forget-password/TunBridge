import 'package:flutter/foundation.dart';
import '../../../core/logging/diagnostic_log_store.dart';
import '../models/adb_models.dart';
import '../services/adb_wireless_client.dart';

class AdbWirelessController extends ChangeNotifier {
  AdbWirelessController({
    required this.logStore,
    this.client = const AdbWirelessClient(),
  });

  final DiagnosticLogStore logStore;
  final AdbWirelessClient client;

  AdbRuntimeStatus? adbStatus;
  bool _busy = false;
  String _currentHotspotSubnet = '192.168.2.0/24';

  bool get isBusy => _busy;
  bool get adbAvailable => adbStatus?.adbAvailable ?? false;
  String get adbPath => adbStatus?.adbPath ?? '';
  List<AdbWirelessDevice> get devices =>
      List.unmodifiable(adbStatus?.devices ?? const <AdbWirelessDevice>[]);

  Future<void> refreshStatus({required String hotspotSubnet}) async {
    _currentHotspotSubnet = hotspotSubnet;
    try {
      adbStatus = await client.inspectAdbStatus(
        hotspotSubnet: hotspotSubnet,
      );
      notifyListeners();
    } catch (_) {}
  }

  Future<String> connectDevice({
    required String host,
    required int port,
  }) async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final AdbActionResult res = await client.adbConnect(
        host: host,
        port: port,
      );
      logStore.append(
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.info : LogSeverity.warning,
        message: res.message,
      );
      await refreshStatus(hotspotSubnet: _currentHotspotSubnet);
      return res.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<AdbActionResult> pairDevice({
    required String host,
    required int pairingPort,
    required String pairingCode,
    int connectPort = 0,
  }) async {
    if (_busy) {
      return const AdbActionResult(succeeded: false, message: 'ADB 操作执行中，请稍候');
    }
    _busy = true;
    notifyListeners();
    try {
      final AdbActionResult res = await client.adbPair(
        host: host,
        pairingPort: pairingPort,
        pairingCode: pairingCode,
        connectPort: connectPort,
      );
      logStore.append(
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      await refreshStatus(hotspotSubnet: _currentHotspotSubnet);
      return res;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String> disconnectDevice(String endpoint) async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final AdbActionResult res = await client.adbDisconnect(
        endpoint: endpoint,
      );
      logStore.append(
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.info : LogSeverity.warning,
        message: res.message,
      );
      await refreshStatus(hotspotSubnet: _currentHotspotSubnet);
      return res.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<String> restartServer() async {
    if (_busy) return '';
    _busy = true;
    notifyListeners();
    try {
      final AdbActionResult res = await client.adbRestartServer();
      logStore.append(
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      await refreshStatus(hotspotSubnet: _currentHotspotSubnet);
      return res.message;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
