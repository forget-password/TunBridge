import 'package:flutter/foundation.dart';
import '../../../core/logging/diagnostic_log_store.dart';
import '../../baseline_audit/models/audit_models.dart';
import '../models/network_models.dart';
import '../services/network_inspector_client.dart';

class NetworkInspectorController extends ChangeNotifier {
  NetworkInspectorController({
    required this.logStore,
    this.client = const NetworkInspectorClient(),
  });

  final DiagnosticLogStore logStore;
  final NetworkInspectorClient client;

  String hostHardware = '';
  String hostOsVersion = '';
  String hotspotSsid = '';
  String upstreamInterface = '';
  String upstreamIp = '';
  String upstreamGateway = '';
  String rateSourceInterface = '';
  String scopedDnsSummary = '';
  int ipForwardingV4 = 0;
  int ipForwardingV6 = 0;
  bool natSharingEnabled = false;

  HostVpnHealthReport? hostVpnHealth;
  String? _selectedMihomoId;
  bool _refreshingClients = false;

  bool get isRefreshingClients => _refreshingClients;

  final List<TrafficSample> _samples = List<TrafficSample>.filled(
    42,
    const TrafficSample(rxKbps: 0, txKbps: 0),
    growable: true,
  );
  List<NetworkInterfaceInfo> _interfaces = const <NetworkInterfaceInfo>[];
  List<MihomoInstanceInfo> _mihomoInstances = const <MihomoInstanceInfo>[];
  List<HotspotClientLease> _connectedClients = const <HotspotClientLease>[];
  List<DiagnosticRiskItem> _riskFindings = const <DiagnosticRiskItem>[];

  List<TrafficSample> get samples => List.unmodifiable(_samples);
  List<NetworkInterfaceInfo> get interfaces => List.unmodifiable(_interfaces);
  List<MihomoInstanceInfo> get mihomoInstances =>
      List.unmodifiable(_mihomoInstances);
  List<HotspotClientLease> get connectedClients =>
      List.unmodifiable(_connectedClients);
  List<DiagnosticRiskItem> get riskFindings => List.unmodifiable(_riskFindings);

  double get currentRxKbps => _samples.isEmpty ? 0 : _samples.last.rxKbps;
  double get currentTxKbps => _samples.isEmpty ? 0 : _samples.last.txKbps;

  MihomoInstanceInfo? get selectedMihomo {
    if (_mihomoInstances.isEmpty) return null;
    if (_selectedMihomoId != null) {
      for (final MihomoInstanceInfo item in _mihomoInstances) {
        if (item.id == _selectedMihomoId) return item;
      }
    }
    return _mihomoInstances.first;
  }

  Future<LiveDiagnosticsSnapshot> pollSnapshot() async {
    final LiveDiagnosticsSnapshot snap = await client.collectSnapshot();
    hostHardware = snap.hostHardware;
    hostOsVersion = snap.hostOsVersion;
    hotspotSsid = snap.hotspotSsid;
    upstreamInterface = snap.upstreamInterface;
    upstreamIp = snap.upstreamIp;
    upstreamGateway = snap.upstreamGateway;
    rateSourceInterface = snap.rateSourceInterface;
    scopedDnsSummary = snap.scopedDnsSummary;
    ipForwardingV4 = snap.ipForwardingV4;
    ipForwardingV6 = snap.ipForwardingV6;
    natSharingEnabled = snap.natEnabled;

    _interfaces = snap.interfaces;
    _connectedClients = snap.dhcpLeases;
    _riskFindings = snap.riskFindings;
    _mihomoInstances = snap.mihomoInstances;

    if (_selectedMihomoId == null && _mihomoInstances.isNotEmpty) {
      _selectedMihomoId = _mihomoInstances.first.id;
    }
    return snap;
  }

  void pushTelemetrySample({
    required double rx,
    required double tx,
  }) {
    if (_samples.length >= 42) {
      _samples.removeAt(0);
    }
    _samples.add(TrafficSample(rxKbps: rx, txKbps: tx));
    notifyListeners();
  }

  void selectMihomoInstance(String id) {
    if (_selectedMihomoId == id) return;
    _selectedMihomoId = id;
    final MihomoInstanceInfo? core = selectedMihomo;
    if (core != null) {
      logStore.append(
        subsystem: 'CORE',
        severity: LogSeverity.info,
        message: '切换代理核心为 ${core.clientName} (127.0.0.1:${core.mixedPort})',
      );
    }
    notifyListeners();
  }

  Future<void> runHostVpnSelfCheck() async {
    final MihomoInstanceInfo? core = selectedMihomo;
    if (core == null) return;
    try {
      final HostVpnHealthReport health =
          await client.verifyHostVpnHealth(core.mixedPort);
      hostVpnHealth = health;
      logStore.append(
        subsystem: 'CORE',
        severity: health.healthy ? LogSeverity.info : LogSeverity.warning,
        message: health.summary,
      );
      notifyListeners();
    } catch (_) {}
  }

  Future<int> refreshConnectedClients() async {
    if (_refreshingClients) return _connectedClients.length;
    _refreshingClients = true;
    notifyListeners();
    try {
      final List<HotspotClientLease>? probed =
          await client.refreshConnectedClients();
      if (probed != null) {
        _connectedClients = probed;
      } else {
        await pollSnapshot();
      }
      logStore.append(
        subsystem: 'CORE',
        severity: LogSeverity.info,
        message: '已主动刷新热点接入设备存活状态，当前在线 ${_connectedClients.length} 台',
      );
      return _connectedClients.length;
    } finally {
      _refreshingClients = false;
      notifyListeners();
    }
  }
}
