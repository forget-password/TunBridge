import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/logging/diagnostic_log_store.dart';
import '../../network_inspector/models/network_models.dart';
import '../../traffic_control/state/traffic_control_controller.dart';
import '../models/hotspot_models.dart';
import '../services/hotspot_gateway_client.dart';

class HotspotGatewayController extends ChangeNotifier {
  HotspotGatewayController({
    required this.logStore,
    this.client = const HotspotGatewayClient(),
  });

  final DiagnosticLogStore logStore;
  final HotspotGatewayClient client;

  static const String dedicatedUtunLocalIp = '10.255.255.1';
  static const String dedicatedUtunPeerIp = '10.255.255.2';
  static const String mapDnsSubnet = '198.19.0.0/16';
  static const String pfAnchorName = 'com.apple/050.tunbridge';

  HotspotRuntimeInfo? hotspotRuntime;
  HelperStatusInfo? helperStatus;

  AppLanguage _language = AppLanguage.zh;
  HotspotLifecycleState _vpnBridgeState = HotspotLifecycleState.stopped;
  String _helperMode = 'idle';
  Ipv6PolicyMode _ipv6PolicyMode = Ipv6PolicyMode.failClosedGuard;
  InternetSharingControlMode _sharingControlMode =
      InternetSharingControlMode.deepLinkAssist;
  bool _autoResumeEnabled = true;
  bool _lastHotspotWanted = false;
  bool _lastVpnBridgeWanted = false;
  bool _autoResumeHandled = false;
  bool _busyHelperAction = false;
  String _hotspotResumeBanner = '';

  String hotspotBridgeInterface = 'bridge100';
  String hotspotSubnet = '192.168.2.0/24';
  String hotspotGatewayIp = '192.168.2.1';
  String activeUtunName = '';
  String activePfRules = '';

  AppLanguage get language => _language;
  AppStrings get tr => AppStrings(_language);

  bool get wifiHotspotActive =>
      (hotspotRuntime?.bridgeUp ?? false) ||
      (hotspotRuntime?.internetSharingRunning ?? false);

  HotspotLifecycleState get lifecycleState => _vpnBridgeState;
  bool get vpnBridgeActive => _vpnBridgeState != HotspotLifecycleState.stopped;
  bool get directBypassActive => _helperMode == 'direct_bypass';
  bool get lanBridgeActive => _helperMode == 'lan_bridge';
  String get helperMode => _helperMode;
  bool get helperInstalled => helperStatus?.installed ?? false;
  bool get helperNeedsUpdate => helperStatus?.needsUpdate ?? false;
  bool get isBusyHelperAction => _busyHelperAction;

  Ipv6PolicyMode get ipv6PolicyMode => _ipv6PolicyMode;
  InternetSharingControlMode get sharingControlMode => _sharingControlMode;
  bool get autoResumeEnabled => _autoResumeEnabled;
  String get hotspotResumeBanner => _hotspotResumeBanner;
  String get dedicatedUtunName =>
      activeUtunName.isNotEmpty ? activeUtunName : tr.utunOnDemandLabel;

  Future<void> loadPreferences() async {
    try {
      final AutoResumePreferences prefs = await client.loadPreferences();
      _autoResumeEnabled = prefs.autoResumeEnabled;
      _sharingControlMode = prefs.autoStartMode;
      _lastHotspotWanted = prefs.lastHotspotWanted;
      _lastVpnBridgeWanted = prefs.lastVpnBridgeWanted;
      _language = prefs.language == 'en' ? AppLanguage.en : AppLanguage.zh;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> pollAndReconcile({
    required String capturedAt,
    required String upstreamInterface,
    required String upstreamGateway,
    required MihomoInstanceInfo? selectedMihomo,
    required TrafficControlController traffic,
  }) async {
    try {
      final HotspotRuntimeInfo rt = await client.inspectHotspotRuntime();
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
      final HelperStatusInfo hs = await client.inspectHelperStatus();
      helperStatus = hs;
      _helperMode = hs.mode;
      traffic.updateLiveMetrics(
        clientMetrics: hs.clientMetrics,
        portForwardMetrics: hs.portForwardMetrics,
      );
      if (hs.running && hs.mode == 'vpn') {
        activeUtunName = hs.utunName;
        activePfRules = hs.activeRules;
        final HotspotLifecycleState nextState = hs.killSwitchLocked
            ? HotspotLifecycleState.killSwitchLocked
            : HotspotLifecycleState.running;
        if (_vpnBridgeState != nextState) {
          _vpnBridgeState = nextState;
          logStore.append(
            timestamp: capturedAt,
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
        activeUtunName = hs.utunName;
        activePfRules = hs.activeRules;
      } else if (hs.running && hs.mode == 'lan_bridge') {
        _vpnBridgeState = HotspotLifecycleState.stopped;
        activeUtunName = hs.utunName;
        activePfRules = hs.activeRules;
      } else {
        if (_vpnBridgeState != HotspotLifecycleState.stopped) {
          _vpnBridgeState = HotspotLifecycleState.stopped;
        }
        activeUtunName = '';
        activePfRules = '';
      }
    } catch (_) {}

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
        await _enableDirectBypassSilently(
          upstreamIf: upstreamInterface,
          upstreamGw: upstreamGateway,
          socksPort: selectedMihomo?.mixedPort ?? 0,
          traffic: traffic,
        );
      } else if (wifiHotspotActive &&
          !vpnBridgeActive &&
          !(hotspotRuntime?.hostTunActive ?? false)) {
        if (helperInstalled &&
            !helperNeedsUpdate &&
            !lanBridgeActive &&
            upstreamInterface.isNotEmpty &&
            upstreamInterface != 'en0') {
          await _enableLanBridgeSilently(
            upstreamIf: upstreamInterface,
            upstreamGw: upstreamGateway,
            socksPort: selectedMihomo?.mixedPort ?? 0,
            traffic: traffic,
          );
        } else if (directBypassActive) {
          await _stopHelperCompletely();
        }
      }
    }
    notifyListeners();
  }

  /// Hot-reloads the running gateway specification whenever per-device policies,
  /// port forwards, or custom DNS rules are edited while the hotspot is active.
  Future<void> reapplyActiveGatewayRules({
    required String upstreamInterface,
    required String upstreamGateway,
    required MihomoInstanceInfo? selectedMihomo,
    required TrafficControlController traffic,
  }) async {
    if (_busyHelperAction ||
        !helperInstalled ||
        !wifiHotspotActive ||
        _helperMode == 'idle') {
      return;
    }
    _busyHelperAction = true;
    notifyListeners();
    try {
      final HelperActionResult res = await client.applyGatewaySpec(
        <String, Object>{
          'mode': _helperMode,
          'bridgeIf': hotspotBridgeInterface,
          'bridgeSubnet': hotspotSubnet,
          'upstreamIf': upstreamInterface,
          'upstreamGw': upstreamGateway,
          'socksPort': selectedMihomo?.mixedPort ?? 0,
          'blockIpv6': _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
          'enableLanCollab': true,
          'clientPolicies': traffic.clientPoliciesWire,
          'portForwards': traffic.portForwardsWire,
          'customDnsRules': traffic.customDnsRulesWire,
        },
      );
      if (res.succeeded && res.running == true) {
        activeUtunName = res.utunName ?? activeUtunName;
        activePfRules = res.activeRules ?? activePfRules;
        traffic.updateLiveMetrics(
          clientMetrics: res.clientMetrics,
          portForwardMetrics: res.portForwardMetrics,
        );
      }
    } finally {
      _busyHelperAction = false;
      notifyListeners();
    }
  }

  Future<void> handleStartupAutoResume({
    required String upstreamInterface,
    required String upstreamGateway,
    required MihomoInstanceInfo? selectedMihomo,
    required TrafficControlController traffic,
    required Future<void> Function() onRefreshAll,
  }) async {
    if (_autoResumeHandled || !_autoResumeEnabled) return;
    _autoResumeHandled = true;

    if (_lastHotspotWanted && !wifiHotspotActive) {
      if (_sharingControlMode ==
              InternetSharingControlMode.experimentalAutoStart &&
          helperInstalled &&
          (hotspotRuntime?.canStartWifiHotspot ?? false)) {
        logStore.append(
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message: '检测到上次开启过热点，正尝试方式 2 实验性自动拉起系统互联网共享...',
        );
        final HelperActionResult res = await client.tryEnableHotspotExperimental(
          upstreamIf: upstreamInterface,
        );
        if (res.succeeded) {
          logStore.append(
            subsystem: 'CORE',
            severity: LogSeverity.info,
            message: res.message,
          );
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          await onRefreshAll();
        } else {
          _hotspotResumeBanner = '自动拉起热点未生效，请点击「Wi-Fi 热点」前往系统设置开启';
          logStore.append(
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
      logStore.append(
        subsystem: 'CORE',
        severity: LogSeverity.info,
        message: '热点与本机 VPN 均已在线，正在自动免密恢复「热点走 VPN」转发...',
      );
      await setVpnBridgeEnabled(
        enable: true,
        upstreamInterface: upstreamInterface,
        upstreamGateway: upstreamGateway,
        selectedMihomo: selectedMihomo,
        traffic: traffic,
        onRefreshAll: onRefreshAll,
      );
    }
  }

  Future<String?> toggleWifiHotspot({
    required bool targetOn,
    required String upstreamInterface,
    required Future<void> Function() onRefreshAll,
  }) async {
    await onRefreshAll();
    final HotspotRuntimeInfo? rt = hotspotRuntime;

    if (targetOn) {
      if (rt != null && !rt.canStartWifiHotspot) {
        logStore.append(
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

      if (_sharingControlMode ==
              InternetSharingControlMode.experimentalAutoStart &&
          helperInstalled) {
        final HelperActionResult res = await client.tryEnableHotspotExperimental(
          upstreamIf: upstreamInterface,
        );
        logStore.append(
          subsystem: 'CORE',
          severity: res.succeeded ? LogSeverity.info : LogSeverity.warning,
          message: res.message,
        );
        if (res.succeeded) {
          await Future<void>.delayed(const Duration(milliseconds: 1000));
          await onRefreshAll();
          if (wifiHotspotActive) {
            return null;
          }
        }
      }

      if (rt != null && rt.advisoryNote.isNotEmpty) {
        logStore.append(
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
      if (vpnBridgeActive || directBypassActive || lanBridgeActive) {
        await _stopHelperCompletely();
      }
      await openSystemSharingPane();
      return null;
    }
  }

  Future<void> installPrivilegedHelper({
    required String upstreamInterface,
    required String upstreamGateway,
    required MihomoInstanceInfo? selectedMihomo,
    required TrafficControlController traffic,
    required Future<void> Function() onRefreshAll,
  }) async {
    if (_busyHelperAction) return;
    final bool shouldRestoreVpn = vpnBridgeActive || _lastVpnBridgeWanted;
    _busyHelperAction = true;
    notifyListeners();
    HelperActionResult? res;
    try {
      res = await client.installHelper();
      logStore.append(
        subsystem: 'AUDIT',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      await onRefreshAll();
    } finally {
      _busyHelperAction = false;
      notifyListeners();
    }

    // Automatically restore VPN forwarding if it was active before updating the helper!
    if (res.succeeded &&
        shouldRestoreVpn &&
        wifiHotspotActive &&
        (selectedMihomo?.isProcessRunning ?? false)) {
      await setVpnBridgeEnabled(
        enable: true,
        upstreamInterface: upstreamInterface,
        upstreamGateway: upstreamGateway,
        selectedMihomo: selectedMihomo,
        traffic: traffic,
        onRefreshAll: onRefreshAll,
      );
    }
  }

  Future<void> uninstallPrivilegedHelper({
    required Future<void> Function() onRefreshAll,
  }) async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    notifyListeners();
    try {
      final HelperActionResult res = await client.uninstallHelper();
      _vpnBridgeState = HotspotLifecycleState.stopped;
      activeUtunName = '';
      activePfRules = '';
      _lastVpnBridgeWanted = false;
      await _persistPrefs();
      logStore.append(
        subsystem: 'AUDIT',
        severity: res.succeeded ? LogSeverity.audit : LogSeverity.warning,
        message: res.message,
      );
      await onRefreshAll();
    } finally {
      _busyHelperAction = false;
      notifyListeners();
    }
  }

  Future<String?> setVpnBridgeEnabled({
    required bool enable,
    required String upstreamInterface,
    required String upstreamGateway,
    required MihomoInstanceInfo? selectedMihomo,
    required TrafficControlController traffic,
    required Future<void> Function() onRefreshAll,
  }) async {
    if (_busyHelperAction) return null;
    _busyHelperAction = true;
    notifyListeners();

    try {
      if (!enable) {
        _lastVpnBridgeWanted = false;
        await _persistPrefs();

        if (wifiHotspotActive &&
            helperInstalled &&
            (hotspotRuntime?.hostTunActive ?? false) &&
            upstreamInterface.isNotEmpty &&
            upstreamInterface != 'en0' &&
            upstreamGateway.isNotEmpty) {
          final HelperActionResult res = await client.startDirectBypass(
            bridgeIf: hotspotBridgeInterface,
            bridgeSubnet: hotspotSubnet,
            upstreamIf: upstreamInterface,
            upstreamGw: upstreamGateway,
            socksPort: selectedMihomo?.mixedPort ?? 0,
            blockIpv6: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
            clientPolicies: traffic.clientPoliciesWire,
            portForwards: traffic.portForwardsWire,
            customDnsRules: traffic.customDnsRulesWire,
          );
          _vpnBridgeState = HotspotLifecycleState.stopped;
          activeUtunName = res.utunName ?? '';
          if (res.succeeded) {
            _helperMode = 'direct_bypass';
            activePfRules = res.activeRules ?? '';
            logStore.append(
              subsystem: 'AUDIT',
              severity: LogSeverity.audit,
              message: '已关闭 VPN 转发并自动切换为「跳过宿主机 VPN 直连」模式（手机保持联网）',
            );
          } else {
            _helperMode = 'idle';
            activePfRules = '';
            logStore.append(
              subsystem: 'GUARD',
              severity: LogSeverity.warning,
              message: res.message,
            );
          }
          await onRefreshAll();
          return null;
        }

        if (wifiHotspotActive &&
            helperInstalled &&
            !helperNeedsUpdate &&
            upstreamInterface.isNotEmpty &&
            upstreamInterface != 'en0') {
          final HelperActionResult res = await client.startLanBridge(
            bridgeIf: hotspotBridgeInterface,
            bridgeSubnet: hotspotSubnet,
            upstreamIf: upstreamInterface,
            upstreamGw: upstreamGateway,
            socksPort: selectedMihomo?.mixedPort ?? 0,
            blockIpv6: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
            clientPolicies: traffic.clientPoliciesWire,
            portForwards: traffic.portForwardsWire,
            customDnsRules: traffic.customDnsRulesWire,
          );
          _vpnBridgeState = HotspotLifecycleState.stopped;
          activeUtunName = res.utunName ?? '';
          activePfRules = res.activeRules ?? '';
          _helperMode = res.succeeded ? 'lan_bridge' : 'idle';
          logStore.append(
            subsystem: 'AUDIT',
            severity: LogSeverity.audit,
            message: '已关闭 VPN 转发并保留热点跨网卡局域网互联桥接与设备策略',
          );
          await onRefreshAll();
          return null;
        }

        final HelperActionResult res = await client.stopVpnBridge();
        _vpnBridgeState = HotspotLifecycleState.stopped;
        _helperMode = 'idle';
        activeUtunName = '';
        activePfRules = '';
        logStore.append(
          subsystem: 'AUDIT',
          severity: LogSeverity.audit,
          message: '${res.message}（热点已恢复为普通直连模式）',
        );
        await onRefreshAll();
        return null;
      }

      if (!helperInstalled) {
        const String msg = '尚未安装按需授权服务，请先点击「安装授权服务」（仅首次需要管理员密码）';
        logStore.append(
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      if (!wifiHotspotActive) {
        const String msg = '请先开启「Wi-Fi 热点」（检测到 bridge100 在线后才能启用 VPN 转发）';
        logStore.append(
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      if (selectedMihomo == null || !selectedMihomo.isProcessRunning) {
        const String msg = '未检测到活跃的本机 VPN 代理端口，请先启动 Clash Party / Clash-Neo';
        logStore.append(
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      if (upstreamInterface.isEmpty || upstreamInterface == 'en0') {
        const String msg = '当前物理上游不可用或为 Wi-Fi (en0)，无法启用透明代理转发';
        logStore.append(
          subsystem: 'GUARD',
          severity: LogSeverity.warning,
          message: msg,
        );
        return msg;
      }

      final HelperActionResult res = await client.startVpnBridge(
        bridgeIf: hotspotBridgeInterface,
        bridgeSubnet: hotspotSubnet,
        upstreamIf: upstreamInterface,
        upstreamGw: upstreamGateway,
        socksPort: selectedMihomo.mixedPort,
        blockIpv6: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
        clientPolicies: traffic.clientPoliciesWire,
        portForwards: traffic.portForwardsWire,
        customDnsRules: traffic.customDnsRulesWire,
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
        logStore.append(
          subsystem: 'AUDIT',
          severity: LogSeverity.audit,
          message: res.message,
        );
        await onRefreshAll();
        return null;
      } else {
        _vpnBridgeState = HotspotLifecycleState.stopped;
        logStore.append(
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

  Future<void> openSystemSharingPane() async {
    await client.openSharingSettings();
    logStore.append(
      subsystem: 'CORE',
      severity: LogSeverity.info,
      message: '已打开 macOS 系统设置 -> 互联网共享面板',
    );
    notifyListeners();
  }

  Future<void> toggleLanguage() async {
    _language = _language == AppLanguage.zh ? AppLanguage.en : AppLanguage.zh;
    notifyListeners();
    await _persistPrefs();
  }

  void setIpv6PolicyMode(Ipv6PolicyMode mode) {
    if (_ipv6PolicyMode == mode) return;
    _ipv6PolicyMode = mode;
    logStore.append(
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
    logStore.append(
      subsystem: 'CORE',
      severity: LogSeverity.info,
      message: mode == InternetSharingControlMode.deepLinkAssist
          ? '热点开启方式已切为：方式 1（零配置改动，跳转系统设置）'
          : '热点开启方式已切为：方式 2（实验性自动拉起，会修改 com.apple.nat.plist，失败自动降级）',
    );
    notifyListeners();
  }

  List<PipelineHopInfo> buildPipelineHops({
    required MihomoInstanceInfo? core,
    required String upstreamInterface,
    required String upstreamIp,
  }) {
    final bool vpnStopped = _vpnBridgeState == HotspotLifecycleState.stopped;
    final bool locked =
        _vpnBridgeState == HotspotLifecycleState.killSwitchLocked;
    final AppStrings s = tr;

    return <PipelineHopInfo>[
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

  List<ProtocolCheckItem> buildProtocolChecks({
    required MihomoInstanceInfo? core,
  }) {
    final bool running = _vpnBridgeState == HotspotLifecycleState.running;
    final bool locked =
        _vpnBridgeState == HotspotLifecycleState.killSwitchLocked;
    final int port = core?.mixedPort ?? 0;
    final AppStrings s = tr;
    return <ProtocolCheckItem>[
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

  String buildGeneratedPfAnchorRules({required String upstreamInterface}) {
    if (activePfRules.isNotEmpty) {
      return activePfRules;
    }
    final String upIf = upstreamInterface.isEmpty ? 'en7' : upstreamInterface;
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

  String buildGeneratedGoEngineSummary({required MihomoInstanceInfo? core}) {
    final int port = core?.mixedPort ?? 7890;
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
  mapdns: $dedicatedUtunPeerIp:53 -> $mapDnsSubnet (+ Custom Hosts/Block/Upstream DNS)
  client_shaper: Per-device Blacklist + Split Routing (VPN/Direct) + Token-Bucket Rate Limiter
  port_forwarding: TCP/UDP Port Mapper + BPF Live Packet Capture (<=10MB safety cap)
  mdns_collab_bridge: loopback-only allowlisted (_lyra-mdns/_miplay/_airplay/_adb)''';
  }

  Future<void> _enableDirectBypassSilently({
    required String upstreamIf,
    required String upstreamGw,
    required int socksPort,
    required TrafficControlController traffic,
  }) async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    try {
      final HelperActionResult res = await client.startDirectBypass(
        bridgeIf: hotspotBridgeInterface,
        bridgeSubnet: hotspotSubnet,
        upstreamIf: upstreamIf,
        upstreamGw: upstreamGw,
        socksPort: socksPort,
        blockIpv6: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
        clientPolicies: traffic.clientPoliciesWire,
        portForwards: traffic.portForwardsWire,
        customDnsRules: traffic.customDnsRulesWire,
      );
      if (res.succeeded) {
        _helperMode = 'direct_bypass';
        activeUtunName = res.utunName ?? '';
        activePfRules = res.activeRules ?? '';
        logStore.append(
          subsystem: 'AUDIT',
          severity: LogSeverity.audit,
          message: res.message,
        );
      }
    } finally {
      _busyHelperAction = false;
    }
  }

  Future<void> _enableLanBridgeSilently({
    required String upstreamIf,
    required String upstreamGw,
    required int socksPort,
    required TrafficControlController traffic,
  }) async {
    if (_busyHelperAction) return;
    _busyHelperAction = true;
    try {
      final HelperActionResult res = await client.startLanBridge(
        bridgeIf: hotspotBridgeInterface,
        bridgeSubnet: hotspotSubnet,
        upstreamIf: upstreamIf,
        upstreamGw: upstreamGw,
        socksPort: socksPort,
        blockIpv6: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard,
        clientPolicies: traffic.clientPoliciesWire,
        portForwards: traffic.portForwardsWire,
        customDnsRules: traffic.customDnsRulesWire,
      );
      if (res.succeeded) {
        _helperMode = 'lan_bridge';
        activeUtunName = res.utunName ?? '';
        activePfRules = res.activeRules ?? '';
        logStore.append(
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
      await client.stopVpnBridge();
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
      await client.savePreferences(
        autoResumeEnabled: _autoResumeEnabled,
        autoStartMode: _sharingControlMode,
        lastHotspotWanted: _lastHotspotWanted,
        lastVpnBridgeWanted: _lastVpnBridgeWanted,
        language: _language == AppLanguage.en ? 'en' : 'zh',
      );
    } catch (_) {}
  }
}
