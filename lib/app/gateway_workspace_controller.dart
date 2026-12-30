import 'dart:async';
import 'package:flutter/foundation.dart';
import '../core/l10n/app_strings.dart';
import '../core/logging/diagnostic_log_store.dart';
import '../features/adb_wireless/state/adb_wireless_controller.dart';
import '../features/baseline_audit/models/audit_models.dart';
import '../features/baseline_audit/state/baseline_audit_controller.dart';
import '../features/hotspot_gateway/models/hotspot_models.dart';
import '../features/hotspot_gateway/state/hotspot_gateway_controller.dart';
import '../features/network_inspector/models/network_models.dart';
import '../features/network_inspector/state/network_inspector_controller.dart';
import '../features/packet_capture/state/packet_capture_controller.dart';
import '../features/traffic_control/state/traffic_control_controller.dart';
import 'navigation_section.dart';

class GatewayWorkspaceController extends ChangeNotifier {
  GatewayWorkspaceController({
    this.enableLiveTicker = true,
    DiagnosticLogStore? logStore,
    NetworkInspectorController? network,
    HotspotGatewayController? hotspot,
    AdbWirelessController? adb,
    BaselineAuditController? audit,
    TrafficControlController? traffic,
    PacketCaptureController? pcap,
  }) : logs = logStore ?? DiagnosticLogStore() {
    this.network = network ?? NetworkInspectorController(logStore: logs);
    this.hotspot = hotspot ?? HotspotGatewayController(logStore: logs);
    this.adb = adb ?? AdbWirelessController(logStore: logs);
    this.audit = audit ?? BaselineAuditController(logStore: logs);
    this.traffic = traffic ?? TrafficControlController(logStore: logs);
    this.pcap = pcap ?? PacketCaptureController(logStore: logs);

    this.traffic.onRulesMutated = () => this.hotspot.reapplyActiveGatewayRules(
          upstreamInterface: this.network.upstreamInterface,
          upstreamGateway: this.network.upstreamGateway,
          selectedMihomo: this.network.selectedMihomo,
          traffic: this.traffic,
        );

    for (final ChangeNotifier child in <ChangeNotifier>[
      logs,
      this.network,
      this.hotspot,
      this.adb,
      this.audit,
      this.traffic,
      this.pcap,
    ]) {
      child.addListener(_onChildChanged);
    }

    _initialize();
    if (enableLiveTicker) {
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 2200),
        (_) => refreshAll(skipIfBusy: true),
      );
    }
  }

  final bool enableLiveTicker;
  final DiagnosticLogStore logs;
  late final NetworkInspectorController network;
  late final HotspotGatewayController hotspot;
  late final AdbWirelessController adb;
  late final BaselineAuditController audit;
  late final TrafficControlController traffic;
  late final PacketCaptureController pcap;

  NavigationSection _currentSection = NavigationSection.overview;
  Timer? _pollTimer;
  Future<void>? _inFlightRefresh;
  bool _disposed = false;
  bool _initialBaselineRecorded = false;
  bool _suppressChildNotify = false;
  bool _notifyScheduled = false;

  NavigationSection get currentSection => _currentSection;
  AppStrings get tr => hotspot.tr;

  void selectSection(NavigationSection section) {
    if (_currentSection == section) return;
    _currentSection = section;
    notifyListeners();
  }

  Future<void> _initialize() async {
    await hotspot.loadPreferences();
    await traffic.loadSavedRules();
    await refreshAll();
    await audit.loadPersistedSnapshots();
    await network.runHostVpnSelfCheck();
    await hotspot.handleStartupAutoResume(
      upstreamInterface: network.upstreamInterface,
      upstreamGateway: network.upstreamGateway,
      selectedMihomo: network.selectedMihomo,
      traffic: traffic,
      onRefreshAll: () => refreshAll(),
    );
  }

  Future<void> refreshAll({bool skipIfBusy = false}) async {
    if (_disposed) return;
    if (_inFlightRefresh != null) {
      if (skipIfBusy) return;
      await _inFlightRefresh;
      if (_disposed) return;
    }

    final Future<void> task = _performRefreshAll();
    _inFlightRefresh = task;
    try {
      await task;
    } finally {
      if (identical(_inFlightRefresh, task)) {
        _inFlightRefresh = null;
      }
    }
  }

  Future<void> _performRefreshAll() async {
    _suppressChildNotify = true;
    try {
      final LiveDiagnosticsSnapshot snap = await network.pollSnapshot();

      await hotspot.pollAndReconcile(
        capturedAt: snap.capturedAt,
        upstreamInterface: network.upstreamInterface,
        upstreamGateway: network.upstreamGateway,
        selectedMihomo: network.selectedMihomo,
        traffic: traffic,
      );

      await adb.refreshStatus(hotspotSubnet: hotspot.hotspotSubnet);
      await pcap.pollIfCapturingOrHasRecords();

      if (hotspot.lifecycleState == HotspotLifecycleState.killSwitchLocked) {
        network.pushTelemetrySample(rx: 0, tx: 0);
      } else {
        network.pushTelemetrySample(rx: snap.rxKbps, tx: snap.txKbps);
      }

      if (!_initialBaselineRecorded) {
        _initialBaselineRecorded = true;
        final MihomoInstanceInfo? activeCore = network.selectedMihomo;
        final String coreNote = activeCore != null
            ? '${activeCore.clientName} (${activeCore.tunDevice}, :${activeCore.mixedPort})'
            : '无活跃代理进程';
        audit.ensureSeedBaseline(
          SystemSnapshotRecord(
            snapshotId: 'SNAP-BASE',
            timestamp: snap.capturedAt,
            reason: 'Swift 原生只读基线采集',
            pfSummary:
                'ip.forwarding=${snap.ipForwardingV4} • nat.plist Enabled=${snap.natEnabled}',
            routeSummary:
                'default -> ${snap.upstreamGateway} (${snap.upstreamInterface}) • $coreNote',
            restoredCleanly: true,
          ),
        );
        logs.append(
          timestamp: snap.capturedAt,
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message:
              '只读诊断就绪：${snap.hostHardware} • 上游 ${snap.upstreamInterface} (${snap.upstreamIp}) • $coreNote',
        );
      }

      _suppressChildNotify = false;
      if (!_disposed) {
        notifyListeners();
      }
    } catch (error) {
      _suppressChildNotify = false;
      logs.append(
        subsystem: 'CORE',
        severity: LogSeverity.warning,
        message: '诊断通道读取异常: $error',
      );
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  Future<String?> toggleWifiHotspot({required bool targetOn}) {
    return hotspot.toggleWifiHotspot(
      targetOn: targetOn,
      upstreamInterface: network.upstreamInterface,
      onRefreshAll: () => refreshAll(),
    );
  }

  Future<String?> setVpnBridgeEnabled(bool enable) {
    return hotspot.setVpnBridgeEnabled(
      enable: enable,
      upstreamInterface: network.upstreamInterface,
      upstreamGateway: network.upstreamGateway,
      selectedMihomo: network.selectedMihomo,
      traffic: traffic,
      onRefreshAll: () => refreshAll(),
    );
  }

  Future<void> installPrivilegedHelper() {
    return hotspot.installPrivilegedHelper(
      upstreamInterface: network.upstreamInterface,
      upstreamGateway: network.upstreamGateway,
      selectedMihomo: network.selectedMihomo,
      traffic: traffic,
      onRefreshAll: () => refreshAll(),
    );
  }

  Future<void> uninstallPrivilegedHelper() {
    return hotspot.uninstallPrivilegedHelper(
      onRefreshAll: () => refreshAll(),
    );
  }

  void _onChildChanged() {
    if (_disposed || _suppressChildNotify || _notifyScheduled) {
      return;
    }
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    for (final ChangeNotifier child in <ChangeNotifier>[
      logs,
      network,
      hotspot,
      adb,
      audit,
      traffic,
      pcap,
    ]) {
      child.removeListener(_onChildChanged);
      child.dispose();
    }
    super.dispose();
  }
}
