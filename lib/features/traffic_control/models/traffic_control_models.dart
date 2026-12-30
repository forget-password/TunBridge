enum ClientRoutingMode {
  follow,
  vpn,
  direct;

  String toWire() => name;

  static ClientRoutingMode fromWire(String? raw) {
    return switch (raw) {
      'vpn' => ClientRoutingMode.vpn,
      'direct' => ClientRoutingMode.direct,
      _ => ClientRoutingMode.follow,
    };
  }
}

class ClientPolicyRule {
  const ClientPolicyRule({
    required this.ip,
    this.mac = '',
    this.name = '',
    this.blocked = false,
    this.routingMode = ClientRoutingMode.follow,
    this.rxLimitKbps = 0,
    this.txLimitKbps = 0,
  });

  final String ip;
  final String mac;
  final String name;
  final bool blocked;
  final ClientRoutingMode routingMode;
  final int rxLimitKbps;
  final int txLimitKbps;

  bool get hasRateLimit => rxLimitKbps > 0 || txLimitKbps > 0;
  bool get isDefault =>
      !blocked &&
      routingMode == ClientRoutingMode.follow &&
      rxLimitKbps <= 0 &&
      txLimitKbps <= 0;

  ClientPolicyRule copyWith({
    String? mac,
    String? name,
    bool? blocked,
    ClientRoutingMode? routingMode,
    int? rxLimitKbps,
    int? txLimitKbps,
  }) {
    return ClientPolicyRule(
      ip: ip,
      mac: mac ?? this.mac,
      name: name ?? this.name,
      blocked: blocked ?? this.blocked,
      routingMode: routingMode ?? this.routingMode,
      rxLimitKbps: rxLimitKbps ?? this.rxLimitKbps,
      txLimitKbps: txLimitKbps ?? this.txLimitKbps,
    );
  }

  Map<String, Object> toMap() {
    return <String, Object>{
      'ip': ip,
      'mac': mac,
      'name': name,
      'blocked': blocked,
      'routingMode': routingMode.toWire(),
      'rxLimitKbps': rxLimitKbps,
      'txLimitKbps': txLimitKbps,
    };
  }

  factory ClientPolicyRule.fromMap(Map<Object?, Object?> raw) {
    return ClientPolicyRule(
      ip: raw['ip'] as String,
      mac: (raw['mac'] as String?) ?? '',
      name: (raw['name'] as String?) ?? '',
      blocked: (raw['blocked'] as bool?) ?? false,
      routingMode: ClientRoutingMode.fromWire(raw['routingMode'] as String?),
      rxLimitKbps: (raw['rxLimitKbps'] as num?)?.toInt() ?? 0,
      txLimitKbps: (raw['txLimitKbps'] as num?)?.toInt() ?? 0,
    );
  }
}

class ClientLiveMetric {
  const ClientLiveMetric({
    required this.ip,
    required this.activeSessions,
    required this.rxKbps,
    required this.txKbps,
    required this.totalRxBytes,
    required this.totalTxBytes,
  });

  final String ip;
  final int activeSessions;
  final double rxKbps;
  final double txKbps;
  final int totalRxBytes;
  final int totalTxBytes;

  factory ClientLiveMetric.fromMap(Map<Object?, Object?> raw) {
    return ClientLiveMetric(
      ip: raw['ip'] as String,
      activeSessions: (raw['activeSessions'] as num?)?.toInt() ?? 0,
      rxKbps: (raw['rxKbps'] as num?)?.toDouble() ?? 0.0,
      txKbps: (raw['txKbps'] as num?)?.toDouble() ?? 0.0,
      totalRxBytes: (raw['totalRxBytes'] as num?)?.toInt() ?? 0,
      totalTxBytes: (raw['totalTxBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

class PortForwardRule {
  const PortForwardRule({
    required this.id,
    required this.name,
    required this.protocol,
    required this.listenPort,
    required this.targetIp,
    required this.targetPort,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String protocol; // 'tcp' | 'udp' | 'both'
  final int listenPort;
  final String targetIp;
  final int targetPort;
  final bool enabled;

  PortForwardRule copyWith({bool? enabled}) {
    return PortForwardRule(
      id: id,
      name: name,
      protocol: protocol,
      listenPort: listenPort,
      targetIp: targetIp,
      targetPort: targetPort,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, Object> toMap() {
    return <String, Object>{
      'id': id,
      'name': name,
      'protocol': protocol,
      'listenPort': listenPort,
      'targetIp': targetIp,
      'targetPort': targetPort,
      'enabled': enabled,
    };
  }

  factory PortForwardRule.fromMap(Map<Object?, Object?> raw) {
    return PortForwardRule(
      id: raw['id'] as String,
      name: (raw['name'] as String?) ?? '',
      protocol: (raw['protocol'] as String?) ?? 'tcp',
      listenPort: (raw['listenPort'] as num).toInt(),
      targetIp: raw['targetIp'] as String,
      targetPort: (raw['targetPort'] as num).toInt(),
      enabled: (raw['enabled'] as bool?) ?? true,
    );
  }
}

class PortForwardMetric {
  const PortForwardMetric({
    required this.id,
    required this.listening,
    required this.activeConns,
    required this.totalBytes,
    this.error = '',
  });

  final String id;
  final bool listening;
  final int activeConns;
  final int totalBytes;
  final String error;

  factory PortForwardMetric.fromMap(Map<Object?, Object?> raw) {
    return PortForwardMetric(
      id: raw['id'] as String,
      listening: (raw['listening'] as bool?) ?? false,
      activeConns: (raw['activeConns'] as num?)?.toInt() ?? 0,
      totalBytes: (raw['totalBytes'] as num?)?.toInt() ?? 0,
      error: (raw['error'] as String?) ?? '',
    );
  }
}

enum CustomDnsRuleType {
  hosts,
  block,
  upstream;

  String toWire() => name;

  static CustomDnsRuleType fromWire(String? raw) {
    return switch (raw) {
      'block' => CustomDnsRuleType.block,
      'upstream' => CustomDnsRuleType.upstream,
      _ => CustomDnsRuleType.hosts,
    };
  }
}

class CustomDnsRule {
  const CustomDnsRule({
    required this.id,
    required this.domain,
    required this.type,
    this.target = '',
    this.enabled = true,
  });

  final String id;
  final String domain;
  final CustomDnsRuleType type;
  final String target;
  final bool enabled;

  CustomDnsRule copyWith({bool? enabled}) {
    return CustomDnsRule(
      id: id,
      domain: domain,
      type: type,
      target: target,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, Object> toMap() {
    return <String, Object>{
      'id': id,
      'name': domain,
      'domain': domain,
      'type': type.toWire(),
      'target': target,
      'enabled': enabled,
    };
  }

  factory CustomDnsRule.fromMap(Map<Object?, Object?> raw) {
    return CustomDnsRule(
      id: raw['id'] as String,
      domain: raw['domain'] as String,
      type: CustomDnsRuleType.fromWire(raw['type'] as String?),
      target: (raw['target'] as String?) ?? '',
      enabled: (raw['enabled'] as bool?) ?? true,
    );
  }
}

class TrafficRulesBundle {
  const TrafficRulesBundle({
    this.clientPolicies = const <ClientPolicyRule>[],
    this.portForwards = const <PortForwardRule>[],
    this.customDnsRules = const <CustomDnsRule>[],
  });

  final List<ClientPolicyRule> clientPolicies;
  final List<PortForwardRule> portForwards;
  final List<CustomDnsRule> customDnsRules;
}
