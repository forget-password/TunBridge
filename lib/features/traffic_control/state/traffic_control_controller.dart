import 'package:flutter/foundation.dart';
import '../../../core/logging/diagnostic_log_store.dart';
import '../models/traffic_control_models.dart';
import '../services/traffic_control_client.dart';

class TrafficControlController extends ChangeNotifier {
  TrafficControlController({
    required this.logStore,
    this.client = const TrafficControlClient(),
  });

  final DiagnosticLogStore logStore;
  final TrafficControlClient client;
  Future<void> Function()? onRulesMutated;

  final List<ClientPolicyRule> _clientPolicies = <ClientPolicyRule>[];
  final List<PortForwardRule> _portForwards = <PortForwardRule>[];
  final List<CustomDnsRule> _customDnsRules = <CustomDnsRule>[];

  Map<String, ClientLiveMetric> _clientMetrics =
      const <String, ClientLiveMetric>{};
  Map<String, PortForwardMetric> _portForwardMetrics =
      const <String, PortForwardMetric>{};

  List<ClientPolicyRule> get clientPolicies =>
      List.unmodifiable(_clientPolicies);
  List<PortForwardRule> get portForwards => List.unmodifiable(_portForwards);
  List<CustomDnsRule> get customDnsRules => List.unmodifiable(_customDnsRules);

  ClientPolicyRule? policyForIp(String ip) {
    for (final ClientPolicyRule p in _clientPolicies) {
      if (p.ip == ip) return p;
    }
    return null;
  }

  ClientLiveMetric? metricForClientIp(String ip) => _clientMetrics[ip];
  PortForwardMetric? metricForPortForward(String id) =>
      _portForwardMetrics[id];

  List<Map<String, Object>> get clientPoliciesWire =>
      _clientPolicies.map((e) => e.toMap()).toList(growable: false);
  List<Map<String, Object>> get portForwardsWire =>
      _portForwards.map((e) => e.toMap()).toList(growable: false);
  List<Map<String, Object>> get customDnsRulesWire =>
      _customDnsRules.map((e) => e.toMap()).toList(growable: false);

  Future<void> loadSavedRules() async {
    try {
      final TrafficRulesBundle bundle = await client.loadTrafficRules();
      _clientPolicies
        ..clear()
        ..addAll(bundle.clientPolicies);
      _portForwards
        ..clear()
        ..addAll(bundle.portForwards);
      _customDnsRules
        ..clear()
        ..addAll(bundle.customDnsRules);
      notifyListeners();
    } catch (_) {}
  }

  void updateLiveMetrics({
    required Map<String, ClientLiveMetric> clientMetrics,
    required List<PortForwardMetric> portForwardMetrics,
  }) {
    _clientMetrics = Map.unmodifiable(clientMetrics);
    _portForwardMetrics = Map.unmodifiable(<String, PortForwardMetric>{
      for (final PortForwardMetric m in portForwardMetrics) m.id: m,
    });
    notifyListeners();
  }

  Future<void> setClientAllowed({
    required String ip,
    required bool allowed,
    String name = '',
    String mac = '',
  }) async {
    final ClientPolicyRule existing = policyForIp(ip) ??
        ClientPolicyRule(ip: ip, name: name, mac: mac);
    final ClientPolicyRule updated = existing.copyWith(
      blocked: !allowed,
      name: existing.name.isEmpty ? name : existing.name,
      mac: existing.mac.isEmpty ? mac : existing.mac,
    );
    await upsertClientPolicy(updated);
  }

  Future<void> upsertClientPolicy(ClientPolicyRule rule) async {
    final int idx = _clientPolicies.indexWhere((e) => e.ip == rule.ip);
    if (rule.isDefault) {
      if (idx >= 0) {
        _clientPolicies.removeAt(idx);
      }
    } else if (idx >= 0) {
      _clientPolicies[idx] = rule;
    } else {
      _clientPolicies.add(rule);
    }

    logStore.append(
      subsystem: 'PF',
      severity: rule.blocked ? LogSeverity.warning : LogSeverity.audit,
      message: rule.blocked
          ? '设备 ${rule.ip} 已加入断网黑名单（立即阻断流量并保留 Wi-Fi 租约）'
          : '设备 ${rule.ip} 策略已更新（分流: ${rule.routingMode.name}, 下行限速: ${rule.rxLimitKbps} KB/s, 上行限速: ${rule.txLimitKbps} KB/s）',
    );
    await _persistAndApply();
  }

  Future<void> removeClientPolicy(String ip) async {
    _clientPolicies.removeWhere((e) => e.ip == ip);
    logStore.append(
      subsystem: 'PF',
      severity: LogSeverity.info,
      message: '已移除设备 $ip 的自定义策略（恢复默认允许联网与跟随全局）',
    );
    await _persistAndApply();
  }

  Future<void> upsertPortForward(PortForwardRule rule) async {
    final int idx = _portForwards.indexWhere((e) => e.id == rule.id);
    if (idx >= 0) {
      _portForwards[idx] = rule;
    } else {
      _portForwards.add(rule);
    }
    logStore.append(
      subsystem: 'PF',
      severity: LogSeverity.audit,
      message:
          '端口映射已更新: ${rule.protocol.toUpperCase()} :${rule.listenPort} -> ${rule.targetIp}:${rule.targetPort} (${rule.enabled ? "启用" : "停用"})',
    );
    await _persistAndApply();
  }

  Future<void> togglePortForward(String id, bool enabled) async {
    final int idx = _portForwards.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    await upsertPortForward(_portForwards[idx].copyWith(enabled: enabled));
  }

  Future<void> removePortForward(String id) async {
    _portForwards.removeWhere((e) => e.id == id);
    logStore.append(
      subsystem: 'PF',
      severity: LogSeverity.info,
      message: '已删除端口映射规则 ($id)',
    );
    await _persistAndApply();
  }

  Future<void> upsertCustomDnsRule(CustomDnsRule rule) async {
    final int idx = _customDnsRules.indexWhere((e) => e.id == rule.id);
    if (idx >= 0) {
      _customDnsRules[idx] = rule;
    } else {
      _customDnsRules.add(rule);
    }
    logStore.append(
      subsystem: 'CORE',
      severity: LogSeverity.audit,
      message:
          '自定义 DNS 规则已更新: ${rule.domain} (${rule.type.name}${rule.target.isEmpty ? "" : " -> ${rule.target}"})',
    );
    await _persistAndApply();
  }

  Future<void> toggleCustomDnsRule(String id, bool enabled) async {
    final int idx = _customDnsRules.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    await upsertCustomDnsRule(_customDnsRules[idx].copyWith(enabled: enabled));
  }

  Future<void> removeCustomDnsRule(String id) async {
    _customDnsRules.removeWhere((e) => e.id == id);
    logStore.append(
      subsystem: 'CORE',
      severity: LogSeverity.info,
      message: '已删除自定义 DNS 规则 ($id)',
    );
    await _persistAndApply();
  }

  Future<void> _persistAndApply() async {
    notifyListeners();
    try {
      await client.saveTrafficRules(
        clientPolicies: _clientPolicies,
        portForwards: _portForwards,
        customDnsRules: _customDnsRules,
      );
    } catch (_) {}
    final Future<void> Function()? cb = onRulesMutated;
    if (cb != null) {
      await cb();
    }
  }
}
