import '../../baseline_audit/models/audit_models.dart';

enum InterfaceRole {
  upstreamPhysical,
  wifiRadio,
  hotspotBridge,
  systemUtun,
  mihomoUtun,
  dedicatedUtunH,
}

class TrafficSample {
  const TrafficSample({
    required this.rxKbps,
    required this.txKbps,
  });

  final double rxKbps;
  final double txKbps;
}

class HotspotClientLease {
  const HotspotClientLease({
    required this.hostname,
    required this.ipAddress,
    required this.macAddress,
    required this.activeSessions,
    required this.rateLabel,
  });

  final String hostname;
  final String ipAddress;
  final String macAddress;
  final int activeSessions;
  final String rateLabel;
}

class NetworkInterfaceInfo {
  const NetworkInterfaceInfo({
    required this.name,
    required this.displayRole,
    required this.role,
    required this.ipv4,
    required this.ipv6,
    required this.mtu,
    required this.isActive,
    required this.summary,
  });

  final String name;
  final String displayRole;
  final InterfaceRole role;
  final String ipv4;
  final String ipv6;
  final int mtu;
  final bool isActive;
  final String summary;
}

class MihomoInstanceInfo {
  const MihomoInstanceInfo({
    required this.id,
    required this.clientName,
    required this.controlEndpoint,
    required this.mixedPort,
    required this.tunDevice,
    required this.tunStack,
    required this.strictRoute,
    required this.isProcessRunning,
  });

  final String id;
  final String clientName;
  final String controlEndpoint;
  final int mixedPort;
  final String tunDevice;
  final String tunStack;
  final bool strictRoute;
  final bool isProcessRunning;
}

class HostVpnHealthReport {
  const HostVpnHealthReport({
    required this.healthy,
    required this.rttMs,
    required this.summary,
    required this.checks,
  });

  final bool healthy;
  final double rttMs;
  final String summary;
  final List<VerificationCheckItem> checks;

  factory HostVpnHealthReport.fromMap(Map<Object?, Object?> raw) {
    final List<Object?> checks = raw['checks'] as List<Object?>;
    return HostVpnHealthReport(
      healthy: raw['healthy'] as bool,
      rttMs: (raw['rttMs'] as num).toDouble(),
      summary: raw['summary'] as String,
      checks: checks
          .map((e) => VerificationCheckItem.fromMap(e as Map<Object?, Object?>))
          .toList(growable: false),
    );
  }
}

class LiveDiagnosticsSnapshot {
  const LiveDiagnosticsSnapshot({
    required this.capturedAt,
    required this.hostHardware,
    required this.hostOsVersion,
    required this.ipForwardingV4,
    required this.ipForwardingV6,
    required this.upstreamInterface,
    required this.upstreamIp,
    required this.upstreamGateway,
    required this.rateSourceInterface,
    required this.rxKbps,
    required this.txKbps,
    required this.hotspotSsid,
    required this.natPrimaryDevice,
    required this.natType,
    required this.natEnabled,
    required this.scopedDnsSummary,
    required this.interfaces,
    required this.mihomoInstances,
    required this.dhcpLeases,
    required this.riskFindings,
  });

  final String capturedAt;
  final String hostHardware;
  final String hostOsVersion;
  final int ipForwardingV4;
  final int ipForwardingV6;
  final String upstreamInterface;
  final String upstreamIp;
  final String upstreamGateway;
  final String rateSourceInterface;
  final double rxKbps;
  final double txKbps;
  final String hotspotSsid;
  final String natPrimaryDevice;
  final String natType;
  final bool natEnabled;
  final String scopedDnsSummary;
  final List<NetworkInterfaceInfo> interfaces;
  final List<MihomoInstanceInfo> mihomoInstances;
  final List<HotspotClientLease> dhcpLeases;
  final List<DiagnosticRiskItem> riskFindings;

  factory LiveDiagnosticsSnapshot.fromMap(Map<Object?, Object?> raw) {
    final List<Object?> rawIfaces = raw['interfaces'] as List<Object?>;
    final List<Object?> rawMihomo = raw['mihomoInstances'] as List<Object?>;
    final List<Object?> rawLeases = raw['dhcpLeases'] as List<Object?>;
    final List<Object?> rawRisks = raw['riskFindings'] as List<Object?>;

    return LiveDiagnosticsSnapshot(
      capturedAt: raw['capturedAt'] as String,
      hostHardware: raw['hostHardware'] as String,
      hostOsVersion: raw['hostOsVersion'] as String,
      ipForwardingV4: raw['ipForwardingV4'] as int,
      ipForwardingV6: raw['ipForwardingV6'] as int,
      upstreamInterface: raw['upstreamInterface'] as String,
      upstreamIp: raw['upstreamIp'] as String,
      upstreamGateway: raw['upstreamGateway'] as String,
      rateSourceInterface: raw['rateSourceInterface'] as String,
      rxKbps: (raw['rxKbps'] as num).toDouble(),
      txKbps: (raw['txKbps'] as num).toDouble(),
      hotspotSsid: raw['hotspotSsid'] as String,
      natPrimaryDevice: raw['natPrimaryDevice'] as String,
      natType: raw['natType'] as String,
      natEnabled: raw['natEnabled'] as bool,
      scopedDnsSummary: raw['scopedDnsSummary'] as String,
      interfaces: rawIfaces.map((entry) {
        final Map<Object?, Object?> m = entry as Map<Object?, Object?>;
        return NetworkInterfaceInfo(
          name: m['name'] as String,
          displayRole: m['displayRole'] as String,
          role: _parseInterfaceRole(m['role'] as String),
          ipv4: m['ipv4'] as String,
          ipv6: m['ipv6'] as String,
          mtu: m['mtu'] as int,
          isActive: m['isActive'] as bool,
          summary: m['summary'] as String,
        );
      }).toList(growable: false),
      mihomoInstances: rawMihomo.map((entry) {
        final Map<Object?, Object?> m = entry as Map<Object?, Object?>;
        return MihomoInstanceInfo(
          id: m['id'] as String,
          clientName: m['clientName'] as String,
          controlEndpoint: m['controlEndpoint'] as String,
          mixedPort: m['mixedPort'] as int,
          tunDevice: m['tunDevice'] as String,
          tunStack: m['tunStack'] as String,
          strictRoute: m['strictRoute'] as bool,
          isProcessRunning: m['isProcessRunning'] as bool,
        );
      }).toList(growable: false),
      dhcpLeases: rawLeases.map((entry) {
        final Map<Object?, Object?> m = entry as Map<Object?, Object?>;
        return HotspotClientLease(
          hostname: m['hostname'] as String,
          ipAddress: m['ipAddress'] as String,
          macAddress: m['macAddress'] as String,
          activeSessions: m['activeSessions'] as int,
          rateLabel: m['rateLabel'] as String,
        );
      }).toList(growable: false),
      riskFindings: rawRisks.map((entry) {
        final Map<Object?, Object?> m = entry as Map<Object?, Object?>;
        return DiagnosticRiskItem(
          code: m['code'] as String,
          title: m['title'] as String,
          currentState: m['currentState'] as String,
          protectionRule: m['protectionRule'] as String,
          isWarning: m['isWarning'] as bool,
        );
      }).toList(growable: false),
    );
  }

  static InterfaceRole _parseInterfaceRole(String role) {
    return switch (role) {
      'upstreamPhysical' => InterfaceRole.upstreamPhysical,
      'wifiRadio' => InterfaceRole.wifiRadio,
      'hotspotBridge' => InterfaceRole.hotspotBridge,
      'dedicatedUtunH' => InterfaceRole.dedicatedUtunH,
      'mihomoUtun' => InterfaceRole.mihomoUtun,
      _ => InterfaceRole.systemUtun,
    };
  }
}
