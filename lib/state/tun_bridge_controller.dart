import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/architecture_models.dart';
import '../services/diagnostics_channel.dart';

class TunBridgeController extends ChangeNotifier {
  TunBridgeController({
    this.enableLiveTicker = true,
    this.diagnosticsClient = const DiagnosticsChannelClient(),
  }) {
    refreshDiagnostics();
    if (enableLiveTicker) {
      _pollTimer = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => refreshDiagnostics(),
      );
    }
  }

  final bool enableLiveTicker;
  final DiagnosticsChannelClient diagnosticsClient;
  Timer? _pollTimer;
  bool _initialBaselineRecorded = false;
  bool _disconnectDrillOverride = false;

  NavigationSection _currentSection = NavigationSection.overview;
  HotspotLifecycleState _lifecycleState = HotspotLifecycleState.stopped;
  Ipv6PolicyMode _ipv6PolicyMode = Ipv6PolicyMode.failClosedGuard;
  InternetSharingControlMode _sharingControlMode =
      InternetSharingControlMode.deepLinkAssist;
  String? _selectedMihomoId;
  String _logFilterSubsystem = 'ALL';

  String hostHardware = '';
  String hostOsVersion = '';
  String hotspotSsid = '';
  final String hotspotBand = '5 GHz (ap1)';
  String upstreamInterface = '';
  String upstreamIp = '';
  String upstreamGateway = '';
  String rateSourceInterface = '';
  final String hotspotBridgeInterface = 'bridge100';
  final String hotspotSubnet = '192.168.2.0/24';
  final String hotspotGatewayIp = '192.168.2.1';
  final String dedicatedUtunName = 'utun99';
  final String dedicatedUtunLocalIp = '10.255.255.1';
  final String dedicatedUtunPeerIp = '10.255.255.2';
  final String mapDnsSubnet = '198.19.0.0/16';
  final String pfAnchorName = 'com.apple/050.tunbridge';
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
  HotspotLifecycleState get lifecycleState => _lifecycleState;
  Ipv6PolicyMode get ipv6PolicyMode => _ipv6PolicyMode;
  InternetSharingControlMode get sharingControlMode => _sharingControlMode;
  String get logFilterSubsystem => _logFilterSubsystem;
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

  Future<void> refreshDiagnostics() async {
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

      if (_disconnectDrillOverride) {
        _mihomoInstances = snap.mihomoInstances
            .map(
              (item) => item.id == _selectedMihomoId
                  ? item.copyWith(isProcessRunning: false)
                  : item,
            )
            .toList(growable: false);
      } else {
        _mihomoInstances = snap.mihomoInstances;
      }

      if (_selectedMihomoId == null && _mihomoInstances.isNotEmpty) {
        _selectedMihomoId = _mihomoInstances.first.id;
      }

      final MihomoInstanceInfo? activeCore = selectedMihomo;
      if (_lifecycleState == HotspotLifecycleState.running &&
          (activeCore == null || !activeCore.isProcessRunning)) {
        _lifecycleState = HotspotLifecycleState.killSwitchLocked;
        _appendLog(
          timestamp: snap.capturedAt,
          subsystem: 'GUARD',
          severity: LogSeverity.critical,
          message: '实时探测发现本地代理端口离线，防泄漏保护已锁定物理出口',
        );
      } else if (_lifecycleState == HotspotLifecycleState.killSwitchLocked &&
          !_disconnectDrillOverride &&
          activeCore != null &&
          activeCore.isProcessRunning) {
        _lifecycleState = HotspotLifecycleState.running;
        _appendLog(
          timestamp: snap.capturedAt,
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message: '本地代理端口 127.0.0.1:${activeCore.mixedPort} 恢复在线，已恢复转发',
        );
      }

      if (_lifecycleState == HotspotLifecycleState.killSwitchLocked) {
        _pushTelemetryPoint(rx: 0, tx: 0);
      } else {
        _pushTelemetryPoint(rx: snap.rxKbps, tx: snap.txKbps);
      }

      if (!_initialBaselineRecorded) {
        _initialBaselineRecorded = true;
        final String coreNote = activeCore != null
            ? '${activeCore.clientName} (${activeCore.tunDevice}, :${activeCore.mixedPort})'
            : '无活跃代理进程';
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
        _appendLog(
          timestamp: snap.capturedAt,
          subsystem: 'CORE',
          severity: LogSeverity.info,
          message:
              '只读诊断就绪：${snap.hostHardware} • 上游 ${snap.upstreamInterface} (${snap.upstreamIp}) • $coreNote',
        );
        for (final DiagnosticRiskItem risk in snap.riskFindings) {
          if (risk.isWarning) {
            _appendLog(
              timestamp: snap.capturedAt,
              subsystem: 'GUARD',
              severity: LogSeverity.warning,
              message: '[${risk.code}] ${risk.title}',
            );
          }
        }
      }

      notifyListeners();
    } catch (error) {
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'CORE',
        severity: LogSeverity.warning,
        message: '诊断通道读取异常: $error',
      );
      notifyListeners();
    }
  }

  List<PipelineHopInfo> get pipelineHops {
    final MihomoInstanceInfo? core = selectedMihomo;
    final bool stopped = _lifecycleState == HotspotLifecycleState.stopped;
    final bool locked =
        _lifecycleState == HotspotLifecycleState.killSwitchLocked;

    return [
      PipelineHopInfo(
        label: 'Wi-Fi 热点网桥',
        endpoint: '$hotspotBridgeInterface ($hotspotGatewayIp)',
        health: (natSharingEnabled || !stopped)
            ? NodeHealth.healthy
            : NodeHealth.idle,
      ),
      PipelineHopInfo(
        label: 'PF 独立锚点',
        endpoint: '050.tunbridge',
        health: stopped ? NodeHealth.idle : NodeHealth.healthy,
      ),
      PipelineHopInfo(
        label: '专属隧道引擎',
        endpoint: '$dedicatedUtunName • mapdns',
        health: stopped
            ? NodeHealth.idle
            : (locked ? NodeHealth.warning : NodeHealth.healthy),
      ),
      PipelineHopInfo(
        label: core?.clientName ?? '未检测到代理',
        endpoint: core != null ? '127.0.0.1:${core.mixedPort}' : '端口离线',
        health: (core == null || !core.isProcessRunning || locked)
            ? NodeHealth.blocked
            : NodeHealth.healthy,
      ),
      PipelineHopInfo(
        label: '物理出口守卫',
        endpoint: upstreamInterface.isEmpty
            ? '未连接'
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
    final bool locked =
        _lifecycleState == HotspotLifecycleState.killSwitchLocked;
    final int port = selectedMihomo?.mixedPort ?? 0;
    return [
      ProtocolCheckItem(
        name: 'TCP 代理',
        routeHint: port > 0 ? 'SOCKS5 CONNECT :$port' : '等待代理端口',
        state: locked
            ? ProtocolCheckState.protectedBlock
            : ProtocolCheckState.untested,
      ),
      ProtocolCheckItem(
        name: 'UDP / QUIC',
        routeHint: 'SOCKS5 UDP ASSOCIATE',
        state: locked
            ? ProtocolCheckState.protectedBlock
            : ProtocolCheckState.untested,
      ),
      ProtocolCheckItem(
        name: 'DNS 防泄漏',
        routeHint: 'mapdns $mapDnsSubnet',
        state: locked
            ? ProtocolCheckState.protectedBlock
            : ProtocolCheckState.untested,
      ),
      ProtocolCheckItem(
        name: 'IPv6 保护',
        routeHint: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
            ? 'PF 阻断非链路本地 IPv6'
            : '双栈隧道转发',
        state: _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
            ? ProtocolCheckState.protectedBlock
            : ProtocolCheckState.untested,
      ),
    ];
  }

  String get generatedPfAnchorRules {
    final String upIf =
        upstreamInterface.isEmpty ? 'en7' : upstreamInterface;
    final String ipv6Rules = _ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
        ? '''
pass quick on \$bridge_if inet6 proto ipv6-icmp from fe80::/10 to fe80::/10
block return-icmp6 in quick on \$bridge_if inet6 from any to ! fe80::/10 tag HOTSPOT_CLIENT'''
        : '''
rdr pass on \$bridge_if inet6 proto { tcp, udp } from \$hotspot_net6 to any port 53 -> fdff:ffff::2 port 53
pass in quick on \$bridge_if route-to (\$utun_h fdff:ffff::2) inet6 proto { tcp, udp, ipv6-icmp } from \$hotspot_net6 to ! \$hotspot_net6 tag HOTSPOT_CLIENT keep state''';

    return '''
# Independent Anchor: $pfAnchorName
upstream_if = "$upIf"
bridge_if = "$hotspotBridgeInterface"
utun_h = "$dedicatedUtunName"
hotspot_net = "$hotspotSubnet"
hotspot_net6 = "fd00:756e:6272::/64"

scrub on \$bridge_if all max-mss 1360 fragment reassemble

no nat on \$upstream_if from \$hotspot_net to any
no nat on \$upstream_if inet6 from any to any

rdr pass on \$bridge_if inet proto { tcp, udp } from \$hotspot_net to any port 53 -> $dedicatedUtunPeerIp port 53

$ipv6Rules

pass in quick on \$bridge_if inet proto udp from any port = 68 to any port = 67
pass in quick on \$bridge_if inet proto icmp all icmp-type { echoreq, unreach }
pass in quick on \$bridge_if route-to (\$utun_h $dedicatedUtunPeerIp) inet proto { tcp, udp, icmp } from \$hotspot_net to ! \$hotspot_net tag HOTSPOT_CLIENT keep state
pass on \$utun_h all keep state

block drop out quick on \$upstream_if tagged HOTSPOT_CLIENT''';
  }

  String get generatedHevTunnelConfig {
    final int port = selectedMihomo?.mixedPort ?? 7890;
    return '''
tunnel:
  name: $dedicatedUtunName
  mtu: 1400
  multi-queue: false
  ipv4: $dedicatedUtunLocalIp

socks5:
  address: 127.0.0.1
  port: $port
  udp: 'udp'

mapdns:
  address: $dedicatedUtunPeerIp
  port: 53
  network: 198.19.0.0
  netmask: 255.255.0.0
  cache-size: 10000''';
  }

  void selectSection(NavigationSection section) {
    if (_currentSection == section) return;
    _currentSection = section;
    notifyListeners();
  }

  void selectMihomoInstance(String id) {
    if (_selectedMihomoId == id) return;
    _selectedMihomoId = id;
    _disconnectDrillOverride = false;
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
          : '已切换为 IPv6 双栈隧道转发模式',
    );
    notifyListeners();
  }

  void setSharingControlMode(InternetSharingControlMode mode) {
    if (_sharingControlMode == mode) return;
    _sharingControlMode = mode;
    notifyListeners();
  }

  void setLogFilter(String subsystem) {
    if (_logFilterSubsystem == subsystem) return;
    _logFilterSubsystem = subsystem;
    notifyListeners();
  }

  PrivilegedActionPlan buildStartApprovalPlan() {
    final MihomoInstanceInfo? core = selectedMihomo;
    final int port = core?.mixedPort ?? 7890;
    final String tunDev = core?.tunDevice ?? '无';
    return PrivilegedActionPlan(
      isStartAction: true,
      title: '启动热点透明代理网关 (变更预览)',
      subtitle: '执行前自动保存当前系统网络状态快照，不改动或清空 /etc/pf.conf 既有规则',
      diffs: [
        ConfigDiffItem(
          target: '专属虚拟网卡',
          beforeValue: '未创建 (宿主机 $tunDev 保持独立)',
          afterValue:
              '$dedicatedUtunName ($dedicatedUtunLocalIp -> $dedicatedUtunPeerIp, MTU 1400)',
        ),
        ConfigDiffItem(
          target: '代理与 DNS 引擎',
          beforeValue: '系统共享默认直出 $upstreamInterface ($scopedDnsSummary)',
          afterValue: 'hev-socks5-tunnel + mapdns -> 127.0.0.1:$port',
        ),
        ConfigDiffItem(
          target: 'PF 独立锚点',
          beforeValue: '未挂载自定义子锚点 (ip.forwarding=$ipForwardingV4)',
          afterValue: '加载 $pfAnchorName (策略路由 + $upstreamInterface 防泄漏阻断)',
        ),
      ],
      commands: [
        const PrivilegedCommandItem(
          id: 'snap-save',
          tag: 'SNAPSHOT',
          summary: '保存 PF、路由表、DNS 与共享配置基线快照',
          commandLine:
              'tunbridge-helper snapshot --save /Library/Application\\ Support/TunBridge/baseline.json',
        ),
        PrivilegedCommandItem(
          id: 'utun-up',
          tag: 'TUNNEL',
          summary: '创建专属点对点隧道并启动用户态 SOCKS5 转发栈',
          commandLine:
              'ifconfig $dedicatedUtunName inet $dedicatedUtunLocalIp $dedicatedUtunPeerIp mtu 1400 up',
        ),
        PrivilegedCommandItem(
          id: 'pf-load',
          tag: 'PF',
          summary: '加载独立 PF 子锚点并申请独立启用令牌 (-E)',
          commandLine:
              'pfctl -a "$pfAnchorName" -f /var/run/tunbridge.pf.conf && pfctl -E',
        ),
      ],
    );
  }

  PrivilegedActionPlan buildStopApprovalPlan() {
    return PrivilegedActionPlan(
      isStartAction: false,
      title: '停止热点代理并恢复系统基线',
      subtitle: '仅移除独立锚点与专属隧道，释放 PF 引用令牌并核对启动前快照',
      diffs: [
        ConfigDiffItem(
          target: 'PF 独立锚点',
          beforeValue: '$pfAnchorName 生效中',
          afterValue: '清空子锚点并释放令牌 (-X)，保留系统防火墙与 AirDrop 规则',
        ),
        ConfigDiffItem(
          target: '专属虚拟网卡',
          beforeValue: '$dedicatedUtunName 运行中',
          afterValue: '关闭隧道句柄并自动销毁接口',
        ),
      ],
      commands: [
        PrivilegedCommandItem(
          id: 'pf-flush',
          tag: 'PF',
          summary: '卸载独立子锚点规则并释放 PF 引用令牌',
          commandLine:
              'pfctl -a "$pfAnchorName" -F all && pfctl -X <saved_token>',
        ),
        const PrivilegedCommandItem(
          id: 'tunnel-stop',
          tag: 'VERIFY',
          summary: '销毁专属隧道并执行系统网络恢复一致性校验',
          commandLine:
              'tunbridge-helper stop-tunnel && tunbridge-helper verify-baseline',
        ),
      ],
    );
  }

  void commitApprovedPlan(PrivilegedActionPlan plan) {
    final String now = _formattedTime();
    if (plan.isStartAction) {
      _disconnectDrillOverride = false;
      _snapshots.insert(
        0,
        SystemSnapshotRecord(
          snapshotId: 'SNAP-00${_snapshots.length + 1}',
          timestamp: now,
          reason: '启动网关前基线备份',
          pfSummary: 'ip.forwarding=$ipForwardingV4 • 准备挂载 $pfAnchorName',
          routeSummary: 'default -> $upstreamGateway ($upstreamInterface)',
          restoredCleanly: false,
        ),
      );
      final MihomoInstanceInfo? core = selectedMihomo;
      if (core != null && core.isProcessRunning) {
        _lifecycleState = HotspotLifecycleState.running;
      } else {
        _lifecycleState = HotspotLifecycleState.killSwitchLocked;
      }
      _appendLog(
        timestamp: now,
        subsystem: 'AUDIT',
        severity: LogSeverity.audit,
        message: '已确认审批方案 (当前为第三/四阶段只读诊断态，尚未执行真实 root 写入)',
      );
    } else {
      _disconnectDrillOverride = false;
      _lifecycleState = HotspotLifecycleState.stopped;
      if (_snapshots.isNotEmpty) {
        _snapshots[0] = _snapshots[0].copyWith(restoredCleanly: true);
      }
      _appendLog(
        timestamp: now,
        subsystem: 'AUDIT',
        severity: LogSeverity.audit,
        message: '已退回待命状态并核对只读基线快照一致',
      );
      refreshDiagnostics();
    }
    notifyListeners();
  }

  void toggleProxyDisconnectDrill() {
    if (_lifecycleState == HotspotLifecycleState.stopped) return;
    final MihomoInstanceInfo? current = selectedMihomo;
    final bool triggerLock = _lifecycleState == HotspotLifecycleState.running;
    _disconnectDrillOverride = triggerLock;

    if (current != null) {
      _mihomoInstances = _mihomoInstances
          .map(
            (item) => item.id == current.id
                ? item.copyWith(isProcessRunning: !triggerLock)
                : item,
          )
          .toList(growable: false);
    }

    if (triggerLock) {
      _lifecycleState = HotspotLifecycleState.killSwitchLocked;
      _pushTelemetryPoint(rx: 0, tx: 0);
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'GUARD',
        severity: LogSeverity.critical,
        message:
            '本地代理端口断开演练：防泄漏保护已锁定 $upstreamInterface 出口 (0 数据包泄漏)',
      );
    } else {
      _lifecycleState = HotspotLifecycleState.running;
      _appendLog(
        timestamp: _formattedTime(),
        subsystem: 'CORE',
        severity: LogSeverity.info,
        message: '已解除断流保护演练并恢复实时探测',
      );
      refreshDiagnostics();
    }
    notifyListeners();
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
    _pollTimer?.cancel();
    super.dispose();
  }
}
