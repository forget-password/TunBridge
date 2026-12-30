import 'dart:async';
import 'package:flutter/foundation.dart';
import '../l10n/app_strings.dart';
import '../models/architecture_models.dart';
import '../services/diagnostics_channel.dart';
import '../services/management_channel.dart';

class TunBridgeController extends ChangeNotifier {
  TunBridgeController({
    this.enableLiveTicker = true,
    this.diagnosticsClient = const DiagnosticsChannelClient(),
    this.managementClient = const ManagementChannelClient(),
  }) {
    _initialize();
    if (enableLiveTicker) {
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => refreshDiagnostics(skipIfBusy: true),
      );
    }
  }

  static const int _maxLogEntries = 200;

  final bool enableLiveTicker;
  final DiagnosticsChannelClient diagnosticsClient;
  final ManagementChannelClient managementClient;
  Timer? _pollTimer;
  Future<void>? _inFlightRefresh;
  bool _disposed = false;
  bool _initialBaselineRecorded = false;
  bool _autoResumeHandled = false;
  bool _busyHelperAction = false;
  bool _busyAdbAction = false;

  HotspotRuntimeInfo? hotspotRuntime;
  HostVpnHealthReport? hostVpnHealth;
  BaselineVerificationReport? latestVerification;
  HelperStatusInfo? helperStatus;
  AdbRuntimeStatus? adbStatus;

  NavigationSection _currentSection = NavigationSection.overview;
  AppLanguage _language = AppLanguage.zh;
  HotspotLifecycleState _vpnBridgeState = HotspotLifecycleState.stopped;
  String _helperMode = 'idle';
  Ipv6PolicyMode _ipv6PolicyMode = Ipv6PolicyMode.failClosedGuard;
  InternetSharingControlMode _sharingControlMode =
      InternetSharingControlMode.deepLinkAssist;
  bool _autoResumeEnabled = true;
  bool _lastHotspotWanted = false;
  bool _lastVpnBridgeWanted = false;
  String? _selectedMihomoId;
  String _logFilterSubsystem = 'ALL';
  String _hotspotResumeBanner = '';

  String hostHardware = '';
  String hostOsVersion = '';
  String hotspotSsid = '';
  final String hotspotBand = '5 GHz (ap1)';
  String upstreamInterface = '';
  String upstreamIp = '';
  String upstreamGateway = '';
  String rateSourceInterface = '';
  String hotspotBridgeInterface = 'bridge100';
  String hotspotSubnet = '192.168.2.0/24';
  String hotspotGatewayIp = '192.168.2.1';
  String activeUtunName = '';
  final String dedicatedUtunLocalIp = '10.255.255.1';
  final String dedicatedUtunPeerIp = '10.255.255.2';
  final String mapDnsSubnet = '198.19.0.0/16';
  final String pfAnchorName = 'com.apple/050.tunbridge';
  String activePfRules = '';
  String scopedDnsSummary = '';
  int ipForwardingV4 = 0;
  int ipForwardingV6 = 0;
  bool natSharingEnabled = false;

  final List<TrafficSample> _samples = List<TrafficSample>.filled(
    42,
    const TrafficSample(rxKbps: 0, txKbps: 0),
    growable: true,
  );

  List<NetworkInterfaceInfo> _interfaces = const [];
  List<MihomoInstanceInfo> _mihomoInstances = const [];
  List<HotspotClientLease> _connectedClients = const [];
  List<DiagnosticRiskItem> _riskFindings = const [];
  final List<SystemSnapshotRecord> _snapshots = [];
  final List<DiagnosticLogEntry> _logs = [];

  NavigationSection get currentSection => _currentSection;
  AppLanguage get language => _language;
  AppStrings get tr => AppStrings(_language);

  /// Switch 1: Plain Wi-Fi hotspot (macOS Internet Sharing) status.
  bool get wifiHotspotActive =>
      (hotspotRuntime?.bridgeUp ?? false) ||
      (hotspotRuntime?.internetSharingRunning ?? false);

  /// Switch 2: Transparent VPN forwarding via Go helper (`tunbridge-helper`).
  HotspotLifecycleState get lifecycleState => _vpnBridgeState;
  bool get vpnBridgeActive => _vpnBridgeState != HotspotLifecycleState.stopped;
  bool get directBypassActive => _helperMode == 'direct_bypass';
  bool get lanBridgeActive => _helperMode == 'lan_bridge';
  bool get helperInstalled => helperStatus?.installed ?? false;
  bool get helperNeedsUpdate => helperStatus?.needsUpdate ?? false;
  bool get isBusyHelperAction => _busyHelperAction;
  bool get isBusyAdbAction => _busyAdbAction;
  bool get adbAvailable => adbStatus?.adbAvailable ?? false;
  String get adbPath => adbStatus?.adbPath ?? '';
  List<AdbWirelessDevice> get adbDevices =>
      List.unmodifiable(adbStatus?.devices ?? const <AdbWirelessDevice>[]);

  Ipv6PolicyMode get ipv6PolicyMode => _ipv6PolicyMode;
  InternetSharingControlMode get sharingControlMode => _sharingControlMode;
  bool get autoResumeEnabled => _autoResumeEnabled;
  String get hotspotResumeBanner => _hotspotResumeBanner;
  String get logFilterSubsystem => _logFilterSubsystem;
  String get dedicatedUtunName =>
      activeUtunName.isNotEmpty ? activeUtunName : tr.utunOnDemandLabel;
  List<TrafficSample> get samples => List.unmodifiable(_samples);
  List<NetworkInterfaceInfo> get interfaces => List.unmodifiable(_interfaces);
  List<MihomoInstanceInfo> get mihomoInstances =>
      List.unmodifiable(_mihomoInstances);
  List<HotspotClientLease> get connectedClients =>
      List.unmodifiable(_connectedClients);
  List<DiagnosticRiskItem> get riskFindings => List.unmodifiable(_riskFindings);
  List<SystemSnapshotRecord> get snapshots => List.unmodifiable(_snapshots);

  MihomoInstanceInfo? get selectedMihomo {
    if (_mihomoInstances.isEmpty) return null;
    if (_selectedMihomoId != null) {
      for (final MihomoInstanceInfo item in _mihomoInstances) {
        if (item.id == _selectedMihomoId) return item;
      }
    }
    return _mihomoInstances.first;
  }

  double get currentRxKbps => _samples.isEmpty ? 0 : _samples.last.rxKbps;
  double get currentTxKbps => _samples.isEmpty ? 0 : _samples.last.txKbps;

  List<DiagnosticLogEntry> get filteredLogs {
    if (_logFilterSubsystem == 'ALL') {
      return List.unmodifiable(_logs);
    }
    return _logs
        .where((entry) => entry.subsystem == _logFilterSubsystem)
        .toList(growable: false);
  }

  Future<void> _initialize() async {
    await _loadPreferences();
    await refreshDiagnostics();
    await loadPersistedSnapshots();
    await runHostVpnSelfCheck();
    await _handleStartupAutoResume();
  }

  Future<void> _loadPreferences() async {
    try {
      final AutoResumePreferences prefs =
          await managementClient.loadPreferences();
      _autoResumeEnabled = prefs.autoResumeEnabled;
      _sharingControlMode = prefs.autoStartMode;
      _lastHotspotWanted = prefs.lastHotspotWanted;
      _lastVpnBridgeWanted = prefs.lastVpnBridgeWanted;
      _language =
          prefs.language == 'en' ? AppLanguage.en : AppLanguage.zh;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _handleStartupAutoResume() async {
    if (_autoResumeHandled || !_autoResumeEnabled) return;
    _autoResumeHandled = true;

    if (_lastHotspotWanted && !wifiHotspotActive) {
      if (_sharingControlMode ==
              InternetSharingControlMode.experimentalAutoStart &&
          helperInstalled &&
          (hotspotRuntime?.canStartWifiHotspot ?? false)) {
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message: '检测到上次开启过热点，正尝试方式 2 实验性自动拉起系统互联网共享...',
        );
        final HelperActionResult res =
            await managementClient.tryEnableHotspotExperimental(
          upstreamIf: upstreamInterface,
        );
        if (res.succeeded) {
          _appendLog(
            timestamp: _formattedTime(),
            subsystem: 'CORE',
            severity: LogSeverity.info,
            message: res.message,
          );
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          await refreshDiagnostics();
        } else {
          _hotspotResumeBanner = '自动拉起热点未生效，请点击「Wi-Fi 热点」前往系统设置开启';
          _appendLog(
            timestamp: _formattedTime(),
            subsystem: 'GUARD',
            severity: LogSeverity.warning,
            message: res.message,
          );
        }
      } else {
        _hotspotResumeBanner = '上次退出前已开启 Wi-Fi 热点，点击下方按钮一键前往系统设置恢复开启';
      }
      notifyListeners();
    }

    if (_lastVpnBridgeWanted &&
        wifiHotspotActive &&
        helperInstalled &&
        (selectedMihomo?.isProcessRunning ?? false)) {
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'CORE',
        severity: LogSeverity.info,
        message: '热点与本机 VPN 均已在线，正在自动免密恢复「热点走 VPN」转发...',
      );
      await setVpnBridgeEnabled(true);
    }
  }

  // MARK: - Switch 1: Wi-Fi Hotspot (Plain Internet Sharing, 0 plist edits by default)

  Future<String?> toggleWifiHotspot({required bool targetOn}) async {
    await refreshDiagnostics();
    final HotspotRuntimeInfo? rt = hotspotRuntime;

    if (targetOn) {
      if (rt != null && !rt.canStartWifiHotspot) {
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: rt.blockerReason,
        );
        notifyListeners();
        return rt.blockerReason;
      }

      _lastHotspotWanted = true;
      _hotspotResumeBanner = '';
      await _persistPrefs();

      // Optional Mode 2: try experimental auto-enable via helper, fallback to System Settings
      if (_sharingControlMode ==
              InternetSharingControlMode.experimentalAutoStart &&
          helperInstalled) {
        final HelperActionResult res =
            await managementClient.tryEnableHotspotExperimental(
          upstreamIf: upstreamInterface,
        );
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'CORE',
          severity: res.succeeded ? LogSeverity.info : LogSeverity.warning,
          message: res.message,
        );
        if (res.succeeded) {
          await Future<void>.delayed(const Duration(milliseconds: 1000));
          await refreshDiagnostics();
          if (wifiHotspotActive) {
            return null;
          }
        }
      }

      if (rt != null && rt.advisoryNote.isNotEmpty) {
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: rt.advisoryNote,
        );
      }

      await openSystemSharingPane();
      return rt?.advisoryNote.isNotEmpty == true ? rt!.advisoryNote : null;
    } else {
      _lastHotspotWanted = false;
      await _persistPrefs();
      // If VPN bridge, direct bypass, or LAN bridge is running, stop it cleanly first before closing Wi-Fi hotspot
      if (vpnBridgeActive || directBypassActive || lanBridgeActive) {
        await _stopHelperCompletely();
      }
      await openSystemSharingPane();
      return null;
    }
  }

  // MARK: - Switch 2: Hotspot VPN Forwarding (Go On-Demand Helper, Memory-Only PF)

  Future<void> installPrivilegedHelper() async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    notifyListeners();
    try {
      final HelperActionResult res = await managementClient.installHelper();
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'AUDIT',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      await refreshDiagnostics();
    } finally {
      _busyHelperAction = false;
      notifyListeners();
    }
  }

  Future<void> uninstallPrivilegedHelper() async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    notifyListeners();
    try {
      final HelperActionResult res = await managementClient.uninstallHelper();
      _vpnBridgeState = HotspotLifecycleState.stopped;
      activeUtunName = '';
      activePfRules = '';
      _lastVpnBridgeWanted = false;
      await _persistPrefs();
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'AUDIT',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      await refreshDiagnostics();
    } finally {
      _busyHelperAction = false;
      notifyListeners();
    }
  }

  Future<String?> setVpnBridgeEnabled(bool enable) async {
    if (_busyHelperAction) return null;
    _busyHelperAction = true;
    notifyListeners();

    try {
      if (!enable) {
        _lastVpnBridgeWanted = false;
        await _persistPrefs();

        // If Wi-Fi hotspot is still ON and host Clash TUN is active, seamlessly switch
        // to direct-bypass PF mode so hotspot devices stay online without VPN!
        if (wifiHotspotActive &&
            helperInstalled &&
            (hotspotRuntime?.hostTunActive ?? false) &&
            upstreamInterface.isNotEmpty &&
            upstreamInterface != 'en0' &&
            upstreamGateway.isNotEmpty) {
          final HelperActionResult res =
              await managementClient.startDirectBypass(
            bridgeIf: hotspotBridgeInterface,
            bridgeSubnet: hotspotSubnet,
            upstreamIf: upstreamInterface,
            upstreamGw: upstreamGateway,
          );
          _vpnBridgeState = HotspotLifecycleState.stopped;
          activeUtunName = '';
          if (res.succeeded) {
            _helperMode = 'direct_bypass';
            activePfRules = res.activeRules ?? '';
            _appendLog(
              timestamp: _formattedTime(),
              subsystem: 'AUDIT',
              severity: LogSeverity.audit,
              message: '已关闭 VPN 转发并自动切换为「跳过宿主机 VPN 直连」模式（手机保持联网）',
            );
          } else {
            _helperMode = 'idle';
            activePfRules = '';
            _appendLog(
              timestamp: _formattedTime(),
              subsystem: 'GUARD',
              severity: LogSeverity.warning,
              message: res.message,
            );
          }
          await refreshDiagnostics();
          return null;
        }

        if (wifiHotspotActive &&
            helperInstalled &&
            !helperNeedsUpdate &&
            upstreamInterface.isNotEmpty &&
            upstreamInterface != 'en0') {
          final HelperActionResult res = await managementClient.startLanBridge(
            bridgeIf: hotspotBridgeInterface,
            bridgeSubnet: hotspotSubnet,
            upstreamIf: upstreamInterface,
          );
          _vpnBridgeState = HotspotLifecycleState.stopped;
          activeUtunName = '';
          activePfRules = '';
          _helperMode = res.succeeded ? 'lan_bridge' : 'idle';
          _appendLog(
            timestamp: _formattedTime(),
            subsystem: 'AUDIT',
            severity: LogSeverity.audit,
            message: '已关闭 VPN 转发并保留热点跨网卡局域网互联桥接（0 PF 改动）',
          );
          await refreshDiagnostics();
          return null;
        }

        final HelperActionResult res = await managementClient.stopVpnBridge();
        _vpnBridgeState = HotspotLifecycleState.stopped;
        _helperMode = 'idle';
        activeUtunName = '';
        activePfRules = '';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'AUDIT',
          severity: LogSeverity.audit,
          message: '${res.message}（热点已恢复为普通直连模式）',
        );
        await refreshDiagnostics();
        return null;
      }

      if (!helperInstalled) {
        const String msg = '尚未安装按需授权服务，请先点击「安装授权服务」（仅首次需要管理员密码）';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      if (!wifiHotspotActive) {
        const String msg = '请先开启「Wi-Fi 热点」（检测到 bridge100 在线后才能启用 VPN 转发）';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      final MihomoInstanceInfo? core = selectedMihomo;
      if (core == null || !core.isProcessRunning) {
        const String msg = '未检测到活跃的本机 VPN 代理端口，请先启动 Clash Party / Clash-Neo';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      if (upstreamInterface.isEmpty || upstreamInterface == 'en0') {
        const String msg = '当前物理上游不可用或为 Wi-Fi (en0)，无法启用透明代理转发';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      final HelperActionResult res = await managementClient.startVpnBridge(
        bridgeIf: hotspotBridgeInterface,
        bridgeSubnet: hotspotSubnet,
        upstreamIf: upstreamInterface,
        socksPort: core.mixedPort,
        blockIpv6: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
      );

      if (res.succeeded && res.running == true) {
        _helperMode = 'vpn';
        activeUtunName = res.utunName ?? '';
        activePfRules = res.activeRules ?? '';
        _vpnBridgeState = (res.killSwitchLocked == true)
            ? HotspotLifecycleState.killSwitchLocked
            : HotspotLifecycleState.running;
        _lastVpnBridgeWanted = true;
        await _persistPrefs();
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'AUDIT',
          severity: LogSeverity.audit,
          message: res.message,
        );
        await refreshDiagnostics();
        return null;
      } else {
        _vpnBridgeState = HotspotLifecycleState.stopped;
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'GUARD',
          severity: LogSeverity.critical,
          message: res.message,
        );
        return res.message;
      }
    } finally {
      _busyHelperAction = false;
      notifyListeners();
    }
  }

  // MARK: - Snapshots & Verification (Read-Only Analysis)

  Future<void> loadPersistedSnapshots() async {
    try {
      final List<SystemSnapshotRecord> diskList =
          await managementClient.listSnapshots();
      if (diskList.isNotEmpty) {
        _snapshots
          ..clear()
          ..addAll(diskList);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> captureManualSnapshot() async {
    try {
      final SystemSnapshotRecord saved = await managementClient.captureSnapshot(
        '手动保存系统网络基线快照',
      );
      await loadPersistedSnapshots();
      _appendLog(
        timestamp: saved.timestamp,
        subsystem: 'AUDIT',
        severity: LogSeverity.audit,
        message: '基线快照已落盘: ${saved.snapshotId} (${saved.pfSummary})',
      );
      notifyListeners();
    } catch (error) {
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'AUDIT',
        severity: LogSeverity.warning,
        message: '保存基线快照失败: $error',
      );
      notifyListeners();
    }
  }

  Future<void> verifyBaselineRestoration() async {
    try {
      final BaselineVerificationReport report =
          await managementClient.verifyBaseline();
      latestVerification = report;
      await loadPersistedSnapshots();
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: report.passed ? 'AUDIT' : 'GUARD',
        severity: report.passed ? LogSeverity.audit : LogSeverity.critical,
        message: report.summary,
      );
      notifyListeners();
    } catch (error) {
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'GUARD',
        severity: LogSeverity.warning,
        message: '基线恢复核验异常: $error',
      );
      notifyListeners();
    }
  }

  Future<void> runHostVpnSelfCheck() async {
    final MihomoInstanceInfo? core = selectedMihomo;
    if (core == null) return;
    try {
      final HostVpnHealthReport health =
          await managementClient.verifyHostVpnHealth(core.mixedPort);
      hostVpnHealth = health;
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'CORE',
        severity: health.healthy ? LogSeverity.info : LogSeverity.warning,
        message: health.summary,
      );
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openSystemSharingPane() async {
    await managementClient.openSharingSettings();
    _appendLog(
      timestamp: _formattedTime(),
      subsystem: 'CORE',
      severity: LogSeverity.info,
      message: '已打开 macOS 系统设置 -> 互联网共享面板',
    );
    notifyListeners();
  }

  // MARK: - Live Polling

  Future<void> refreshDiagnostics({bool skipIfBusy = false}) async {
    if (_disposed) return;
    if (_inFlightRefresh != null) {
      if (skipIfBusy) return;
      await _inFlightRefresh;
      if (_disposed) return;
    }

    final Future<void> task = _performRefreshDiagnostics();
    _inFlightRefresh = task;
    try {
      await task;
    } finally {
      if (identical(_inFlightRefresh, task)) {
        _inFlightRefresh = null;
      }
    }
  }

  Future<void> _performRefreshDiagnostics() async {
    try {
      final LiveDiagnosticsSnapshot snap =
          await diagnosticsClient.collectSnapshot();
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

      try {
        final HotspotRuntimeInfo rt =
            await managementClient.inspectHotspotRuntime();
        hotspotRuntime = rt;
        if (rt.bridgeName.isNotEmpty) {
          hotspotBridgeInterface = rt.bridgeName;
        }
        if (rt.bridgeIp.isNotEmpty) {
          hotspotGatewayIp = rt.bridgeIp;
        }
        if (rt.bridgeSubnet.isNotEmpty) {
          hotspotSubnet = rt.bridgeSubnet;
        }
        if (rt.bridgeUp) {
          _hotspotResumeBanner = '';
        }
      } catch (_) {}

      try {
        adbStatus = await managementClient.inspectAdbStatus(
          hotspotSubnet: hotspotSubnet,
        );
      } catch (_) {}

      try {
        final HelperStatusInfo hs =
            await managementClient.inspectHelperStatus();
        helperStatus = hs;
        _helperMode = hs.mode;
        if (hs.running && hs.mode == 'vpn') {
          activeUtunName = hs.utunName;
          activePfRules = hs.activeRules;
          final HotspotLifecycleState nextState = hs.killSwitchLocked
              ? HotspotLifecycleState.killSwitchLocked
              : HotspotLifecycleState.running;
          if (_vpnBridgeState != nextState) {
            _vpnBridgeState = nextState;
            _appendLog(
              timestamp: snap.capturedAt,
              subsystem: hs.killSwitchLocked ? 'GUARD' : 'CORE',
              severity:
                  hs.killSwitchLocked ? LogSeverity.critical : LogSeverity.info,
              message: hs.killSwitchLocked
                  ? '检测到本机 VPN 端口离线，防泄漏阻断已锁定（热点流量不会回退直连）'
                  : '本机 VPN 端口已恢复在线，热点透明转发已自动恢复',
            );
          }
        } else if (hs.running && hs.mode == 'direct_bypass') {
          _vpnBridgeState = HotspotLifecycleState.stopped;
          activeUtunName = '';
          activePfRules = hs.activeRules;
        } else if (hs.running && hs.mode == 'lan_bridge') {
          _vpnBridgeState = HotspotLifecycleState.stopped;
          activeUtunName = '';
          activePfRules = '';
        } else {
          if (_vpnBridgeState != HotspotLifecycleState.stopped) {
            _vpnBridgeState = HotspotLifecycleState.stopped;
          }
          activeUtunName = '';
          activePfRules = '';
        }
      } catch (_) {}

      // Auto-manage direct bypass / LAN collaboration bridge when Wi-Fi hotspot is ON and VPN switch is OFF
      if (!_busyHelperAction) {
        if (!wifiHotspotActive &&
            (vpnBridgeActive || directBypassActive || lanBridgeActive)) {
          await _stopHelperCompletely();
        } else if (wifiHotspotActive &&
            !vpnBridgeActive &&
            !directBypassActive &&
            helperInstalled &&
            (hotspotRuntime?.hostTunActive ?? false) &&
            upstreamInterface.isNotEmpty &&
            upstreamInterface != 'en0' &&
            upstreamGateway.isNotEmpty) {
          await _enableDirectBypassSilently();
        } else if (wifiHotspotActive &&
            !vpnBridgeActive &&
            !(hotspotRuntime?.hostTunActive ?? false)) {
          if (helperInstalled &&
              !helperNeedsUpdate &&
              !lanBridgeActive &&
              upstreamInterface.isNotEmpty &&
              upstreamInterface != 'en0') {
            await _enableLanBridgeSilently();
          } else if (directBypassActive) {
            await _stopHelperCompletely();
          }
        }
      }

      if (_vpnBridgeState == HotspotLifecycleState.killSwitchLocked) {
        _pushTelemetryPoint(rx: 0, tx: 0);
      } else {
        _pushTelemetryPoint(rx: snap.rxKbps, tx: snap.txKbps);
      }

      if (!_initialBaselineRecorded) {
        _initialBaselineRecorded = true;
        final MihomoInstanceInfo? activeCore = selectedMihomo;
        final String coreNote = activeCore != null
            ? '${activeCore.clientName} (${activeCore.tunDevice}, :${activeCore.mixedPort})'
            : '无活跃代理进程';
        if (_snapshots.isEmpty) {
          _snapshots.insert(
            0,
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
        }
        _appendLog(
          timestamp: snap.capturedAt,
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message:
              '只读诊断就绪：${snap.hostHardware} • 上游 ${snap.upstreamInterface} (${snap.upstreamIp}) • $coreNote',
        );
      }

      if (!_disposed) {
        notifyListeners();
      }
    } catch (error) {
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'CORE',
        severity: LogSeverity.warning,
        message: '诊断通道读取异常: $error',
      );
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  List<PipelineHopInfo> get pipelineHops {
    final MihomoInstanceInfo? core = selectedMihomo;
    final bool vpnStopped = _vpnBridgeState == HotspotLifecycleState.stopped;
    final bool locked =
        _vpnBridgeState == HotspotLifecycleState.killSwitchLocked;
    final AppStrings s = tr;

    return [
      PipelineHopInfo(
        label: s.hopHotspotBridge,
        endpoint: '$hotspotBridgeInterface ($hotspotGatewayIp)',
        health: wifiHotspotActive ? NodeHealth.healthy : NodeHealth.idle,
      ),
      PipelineHopInfo(
        label: s.hopPfAnchor,
        endpoint: vpnStopped
            ? (directBypassActive ? s.hopPfBypass : s.hopPfIdle)
            : '050.tunbridge',
        health: (vpnStopped && !directBypassActive)
            ? NodeHealth.idle
            : NodeHealth.healthy,
      ),
      PipelineHopInfo(
        label: s.hopGoTunnel,
        endpoint: vpnStopped
            ? (directBypassActive ? s.hopGoBypass : s.hopGoIdle)
            : '$dedicatedUtunName • mapdns',
        health: vpnStopped
            ? NodeHealth.idle
            : (locked ? NodeHealth.warning : NodeHealth.healthy),
      ),
      PipelineHopInfo(
        label: core?.clientName ?? s.hopNoProxy,
        endpoint: core != null ? '127.0.0.1:${core.mixedPort}' : s.hopPortOffline,
        health: (core == null || !core.isProcessRunning || locked)
            ? NodeHealth.blocked
            : NodeHealth.healthy,
      ),
      PipelineHopInfo(
        label: s.hopOutboundGuard,
        endpoint: upstreamInterface.isEmpty
            ? s.hopDisconnected
            : '$upstreamInterface ($upstreamIp)',
        health: locked
            ? NodeHealth.blocked
            : (upstreamInterface.isEmpty
                ? NodeHealth.warning
                : NodeHealth.healthy),
      ),
    ];
  }

  List<ProtocolCheckItem> get protocolChecks {
    final bool running = _vpnBridgeState == HotspotLifecycleState.running;
    final bool locked =
        _vpnBridgeState == HotspotLifecycleState.killSwitchLocked;
    final int port = selectedMihomo?.mixedPort ?? 0;
    final AppStrings s = tr;
    return [
      ProtocolCheckItem(
        name: s.protoTcp,
        routeHint: port > 0 ? 'SOCKS5 CONNECT :$port' : s.protoWaitPort,
        state: locked
            ? ProtocolCheckState.protectedBlock
            : (running ? ProtocolCheckState.passed : ProtocolCheckState.untested),
      ),
      ProtocolCheckItem(
        name: s.protoUdp,
        routeHint: 'SOCKS5 UDP ASSOCIATE',
        state: locked
            ? ProtocolCheckState.protectedBlock
            : (running ? ProtocolCheckState.passed : ProtocolCheckState.untested),
      ),
      ProtocolCheckItem(
        name: s.protoDns,
        routeHint: 'mapdns $mapDnsSubnet',
        state: locked
            ? ProtocolCheckState.protectedBlock
            : (running ? ProtocolCheckState.passed : ProtocolCheckState.untested),
      ),
      ProtocolCheckItem(
        name: s.protoIpv6,
        routeHint: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
            ? s.protoIpv6BlockHint
            : s.protoIpv6PassHint,
        state: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
            ? ProtocolCheckState.protectedBlock
            : ProtocolCheckState.untested,
      ),
    ];
  }

  // MARK: - ADB Wireless Debugging Actions

  Future<String> connectAdbDevice({
    required String host,
    required int port,
  }) async {
    if (_busyAdbAction) return '';
    _busyAdbAction = true;
    notifyListeners();
    try {
      final AdbActionResult res = await managementClient.adbConnect(
        host: host,
        port: port,
      );
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.info : LogSeverity.warning,
        message: res.message,
      );
      try {
        adbStatus = await managementClient.inspectAdbStatus(
          hotspotSubnet: hotspotSubnet,
        );
      } catch (_) {}
      return res.message;
    } finally {
      _busyAdbAction = false;
      notifyListeners();
    }
  }

  Future<AdbActionResult> pairAdbDevice({
    required String host,
    required int pairingPort,
    required String pairingCode,
    int connectPort = 0,
  }) async {
    if (_busyAdbAction) {
      return const AdbActionResult(succeeded: false, message: 'ADB 操作执行中，请稍候');
    }
    _busyAdbAction = true;
    notifyListeners();
    try {
      final AdbActionResult res = await managementClient.adbPair(
        host: host,
        pairingPort: pairingPort,
        pairingCode: pairingCode,
        connectPort: connectPort,
      );
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      try {
        adbStatus = await managementClient.inspectAdbStatus(
          hotspotSubnet: hotspotSubnet,
        );
      } catch (_) {}
      return res;
    } finally {
      _busyAdbAction = false;
      notifyListeners();
    }
  }

  Future<String> disconnectAdbDevice(String endpoint) async {
    if (_busyAdbAction) return '';
    _busyAdbAction = true;
    notifyListeners();
    try {
      final AdbActionResult res = await managementClient.adbDisconnect(
        endpoint: endpoint,
      );
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.info : LogSeverity.warning,
        message: res.message,
      );
      try {
        adbStatus = await managementClient.inspectAdbStatus(
          hotspotSubnet: hotspotSubnet,
        );
      } catch (_) {}
      return res.message;
    } finally {
      _busyAdbAction = false;
      notifyListeners();
    }
  }

  Future<String> restartAdbServer() async {
    if (_busyAdbAction) return '';
    _busyAdbAction = true;
    notifyListeners();
    try {
      final AdbActionResult res = await managementClient.adbRestartServer();
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'ADB',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      try {
        adbStatus = await managementClient.inspectAdbStatus(
          hotspotSubnet: hotspotSubnet,
        );
      } catch (_) {}
      return res.message;
    } finally {
      _busyAdbAction = false;
      notifyListeners();
    }
  }

  String get generatedPfAnchorRules {
    if (activePfRules.isNotEmpty) {
      return activePfRules;
    }
    final String upIf =
        upstreamInterface.isEmpty ? 'en7' : upstreamInterface;
    final String ipv6Rules = _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
        ? '''
pass quick on \$bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state
block return-icmp6 in quick on \$bridge_if inet6 all tag HOTSPOT_CLIENT'''
        : 'pass quick on \$bridge_if inet6 from { ::, fe80::/10 } to { fe80::/10, ff02::/16 } no state';

    return '''
# Memory-only PF sub-anchor: $pfAnchorName (0 edits to /etc/pf.conf)
upstream_if = "$upIf"
bridge_if = "$hotspotBridgeInterface"
utun_h = "$dedicatedUtunName"
hotspot_net = "$hotspotSubnet"

scrub on \$bridge_if all max-mss 1360 fragment reassemble

no nat on \$upstream_if from \$hotspot_net to any
no nat on \$upstream_if inet6 from any to any

rdr pass on \$bridge_if inet proto { tcp, udp } from \$hotspot_net to any port 53 -> $dedicatedUtunPeerIp port 53

$ipv6Rules

pass in quick on \$bridge_if inet proto udp from any port = 68 to any port = 67
pass quick on \$bridge_if inet from { \$hotspot_net, (\$upstream_if) } to { \$hotspot_net, (\$upstream_if), 224.0.0.0/4, 255.255.255.255 } no state
pass in quick on \$bridge_if inet proto icmp all icmp-type { echoreq, unreach }
pass in quick on \$bridge_if route-to (\$utun_h $dedicatedUtunPeerIp) inet proto { tcp, udp, icmp } from \$hotspot_net to ! \$hotspot_net tag HOTSPOT_CLIENT keep state
pass on \$utun_h all keep state

pass out quick on \$upstream_if route-to \$bridge_if inet from (\$upstream_if) to \$hotspot_net no state
block drop out quick on \$upstream_if tagged HOTSPOT_CLIENT''';
  }

  String get generatedGoEngineSummary {
    final int port = selectedMihomo?.mixedPort ?? 7890;
    return '''
helper:
  label: com.tunbridge.helper
  activation: launchd Socket Activation (/var/run/tunbridge-helper.sock)
  idle_footprint: 0 processes / 0 CPU / 0 RAM
  runtime_cap: GOMEMLIMIT=16MiB, GOGC=50
  crash_cleanup: Kernel Pipe/Socket EOF Watchdog -> pfctl -a $pfAnchorName -F all

tunnel:
  engine: Go gVisor netstack (embedded single binary)
  device: $dedicatedUtunName ($dedicatedUtunLocalIp <-> $dedicatedUtunPeerIp, MTU 1400)
  upstream_socks5: 127.0.0.1:$port
  mapdns: $dedicatedUtunPeerIp:53 -> $mapDnsSubnet
  mdns_collab_bridge: loopback-only allowlisted (_lyra-mdns/_miplay/_airplay/_adb)''';
  }

  Future<void> toggleLanguage() async {
    _language =
        _language == AppLanguage.zh ? AppLanguage.en : AppLanguage.zh;
    notifyListeners();
    await _persistPrefs();
  }

  void selectSection(NavigationSection section) {
    if (_currentSection == section) return;
    _currentSection = section;
    notifyListeners();
  }

  void selectMihomoInstance(String id) {
    if (_selectedMihomoId == id) return;
    _selectedMihomoId = id;
    final MihomoInstanceInfo? core = selectedMihomo;
    if (core != null) {
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'CORE',
        severity: LogSeverity.info,
        message: '切换代理核心为 ${core.clientName} (127.0.0.1:${core.mixedPort})',
      );
    }
    notifyListeners();
  }

  void setIpv6PolicyMode(Ipv6PolicyMode mode) {
    if (_ipv6PolicyMode == mode) return;
    _ipv6PolicyMode = mode;
    _appendLog(
      timestamp: _formattedTime(),
      subsystem: 'PF',
      severity: LogSeverity.info,
      message: mode == Ipv6PolicyMode.failClosedGuard
          ? '已启用 IPv6 旁路阻断模式'
          : '已切换为 IPv6 放行模式',
    );
    notifyListeners();
  }

  Future<void> setAutoResumeEnabled(bool enabled) async {
    if (_autoResumeEnabled == enabled) return;
    _autoResumeEnabled = enabled;
    await _persistPrefs();
    notifyListeners();
  }

  Future<void> setSharingControlMode(InternetSharingControlMode mode) async {
    if (_sharingControlMode == mode) return;
    _sharingControlMode = mode;
    await _persistPrefs();
    _appendLog(
      timestamp: _formattedTime(),
      subsystem: 'CORE',
      severity: LogSeverity.info,
      message: mode == InternetSharingControlMode.deepLinkAssist
          ? '热点开启方式已切为：方式 1（零配置改动，跳转系统设置）'
          : '热点开启方式已切为：方式 2（实验性自动拉起，会修改 com.apple.nat.plist，失败自动降级）',
    );
    notifyListeners();
  }

  void setLogFilter(String subsystem) {
    if (_logFilterSubsystem == subsystem) return;
    _logFilterSubsystem = subsystem;
    notifyListeners();
  }

  Future<void> _enableDirectBypassSilently() async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    try {
      final HelperActionResult res = await managementClient.startDirectBypass(
        bridgeIf: hotspotBridgeInterface,
        bridgeSubnet: hotspotSubnet,
        upstreamIf: upstreamInterface,
        upstreamGw: upstreamGateway,
      );
      if (res.succeeded) {
        _helperMode = 'direct_bypass';
        activePfRules = res.activeRules ?? '';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'AUDIT',
          severity: LogSeverity.audit,
          message: res.message,
        );
      }
    } finally {
      _busyHelperAction = false;
    }
  }

  Future<void> _enableLanBridgeSilently() async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    try {
      final HelperActionResult res = await managementClient.startLanBridge(
        bridgeIf: hotspotBridgeInterface,
        bridgeSubnet: hotspotSubnet,
        upstreamIf: upstreamInterface,
      );
      if (res.succeeded) {
        _helperMode = 'lan_bridge';
        activePfRules = '';
        _appendLog(
          timestamp: _formattedTime(),
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message: res.message,
        );
      }
    } finally {
      _busyHelperAction = false;
    }
  }

  Future<void> _stopHelperCompletely() async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    try {
      await managementClient.stopVpnBridge();
      _vpnBridgeState = HotspotLifecycleState.stopped;
      _helperMode = 'idle';
      activeUtunName = '';
      activePfRules = '';
    } finally {
      _busyHelperAction = false;
    }
  }

  Future<void> _persistPrefs() async {
    try {
      await managementClient.savePreferences(
        autoResumeEnabled: _autoResumeEnabled,
        autoStartMode: _sharingControlMode,
        lastHotspotWanted: _lastHotspotWanted,
        lastVpnBridgeWanted: _lastVpnBridgeWanted,
        language: _language == AppLanguage.en ? 'en' : 'zh',
      );
    } catch (_) {}
  }

  void _pushTelemetryPoint({required double rx, required double tx}) {
    if (_samples.length >= 42) {
      _samples.removeAt(0);
    }
    _samples.add(TrafficSample(rxKbps: rx, txKbps: tx));
  }

  void _appendLog({
    required String timestamp,
    required String subsystem,
    required LogSeverity severity,
    required String message,
  }) {
    _logs.insert(
      0,
      DiagnosticLogEntry(
        timestamp: timestamp,
        subsystem: subsystem,
        severity: severity,
        message: message,
      ),
    );
    if (_logs.length > _maxLogEntries) {
      _logs.removeRange(_maxLogEntries, _logs.length);
    }
  }

  String _formattedTime() {
    final DateTime now = DateTime.now();
    final String h = now.hour.toString().padLeft(2, '0');
    final String m = now.minute.toString().padLeft(2, '0');
    final String s = now.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    super.dispose();
  }
}
