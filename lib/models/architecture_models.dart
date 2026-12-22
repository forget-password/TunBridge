enum NavigationSection {
  overview,
  proxyAndNetwork,
  rulesAndEngine,
  snapshotsAndLogs,
}

enum HotspotLifecycleState {
  stopped,
  running,
  killSwitchLocked,
}

enum ProtocolCheckState {
  untested,
  protectedBlock,
  passed,
  failed,
}

enum Ipv6PolicyMode {
  failClosedGuard,
  dualStackSocks,
}

enum InternetSharingControlMode {
  deepLinkAssist,
  accessibilityOneClick,
}

enum InterfaceRole {
  upstreamPhysical,
  wifiRadio,
  hotspotBridge,
  systemUtun,
  mihomoUtun,
  dedicatedUtunH,
}

enum NodeHealth {
  idle,
  healthy,
  warning,
  blocked,
}

enum LogSeverity {
  info,
  warning,
  critical,
  audit,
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

  MihomoInstanceInfo copyWith({
    bool? isProcessRunning,
  }) {
    return MihomoInstanceInfo(
      id: id,
      clientName: clientName,
      controlEndpoint: controlEndpoint,
      mixedPort: mixedPort,
      tunDevice: tunDevice,
      tunStack: tunStack,
      strictRoute: strictRoute,
      isProcessRunning: isProcessRunning ?? this.isProcessRunning,
    );
  }
}

class PipelineHopInfo {
  const PipelineHopInfo({
    required this.label,
    required this.endpoint,
    required this.health,
  });

  final String label;
  final String endpoint;
  final NodeHealth health;
}

class ProtocolCheckItem {
  const ProtocolCheckItem({
    required this.name,
    required this.routeHint,
    required this.state,
  });

  final String name;
  final String routeHint;
  final ProtocolCheckState state;
}

class ConfigDiffItem {
  const ConfigDiffItem({
    required this.target,
    required this.beforeValue,
    required this.afterValue,
  });

  final String target;
  final String beforeValue;
  final String afterValue;
}

class PrivilegedCommandItem {
  const PrivilegedCommandItem({
    required this.id,
    required this.tag,
    required this.summary,
    required this.commandLine,
  });

  final String id;
  final String tag;
  final String summary;
  final String commandLine;
}

class PrivilegedActionPlan {
  const PrivilegedActionPlan({
    required this.isStartAction,
    required this.title,
    required this.subtitle,
    required this.diffs,
    required this.commands,
  });

  final bool isStartAction;
  final String title;
  final String subtitle;
  final List<ConfigDiffItem> diffs;
  final List<PrivilegedCommandItem> commands;
}

class SystemSnapshotRecord {
  const SystemSnapshotRecord({
    required this.snapshotId,
    required this.timestamp,
    required this.reason,
    required this.pfSummary,
    required this.routeSummary,
    required this.restoredCleanly,
  });

  final String snapshotId;
  final String timestamp;
  final String reason;
  final String pfSummary;
  final String routeSummary;
  final bool restoredCleanly;

  SystemSnapshotRecord copyWith({
    bool? restoredCleanly,
  }) {
    return SystemSnapshotRecord(
      snapshotId: snapshotId,
      timestamp: timestamp,
      reason: reason,
      pfSummary: pfSummary,
      routeSummary: routeSummary,
      restoredCleanly: restoredCleanly ?? this.restoredCleanly,
    );
  }
}

class DiagnosticRiskItem {
  const DiagnosticRiskItem({
    required this.code,
    required this.title,
    required this.currentState,
    required this.protectionRule,
    required this.isWarning,
  });

  final String code;
  final String title;
  final String currentState;
  final String protectionRule;
  final bool isWarning;
}

class DiagnosticLogEntry {
  const DiagnosticLogEntry({
    required this.timestamp,
    required this.subsystem,
    required this.severity,
    required this.message,
  });

  final String timestamp;
  final String subsystem;
  final LogSeverity severity;
  final String message;
}
