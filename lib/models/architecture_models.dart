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
  experimentalAutoStart,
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
    required this.planId,
    required this.isStartAction,
    required this.title,
    required this.subtitle,
    required this.blockedReason,
    required this.diffs,
    required this.commands,
  });

  final String planId;
  final bool isStartAction;
  final String title;
  final String subtitle;
  final String blockedReason;
  final List<ConfigDiffItem> diffs;
  final List<PrivilegedCommandItem> commands;
}

class VerificationCheckItem {
  const VerificationCheckItem({
    required this.name,
    required this.passed,
    required this.detail,
  });

  final String name;
  final bool passed;
  final String detail;
}

class BaselineVerificationReport {
  const BaselineVerificationReport({
    required this.passed,
    required this.snapshotId,
    required this.summary,
    required this.checks,
  });

  final bool passed;
  final String snapshotId;
  final String summary;
  final List<VerificationCheckItem> checks;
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
}

class HotspotRuntimeInfo {
  const HotspotRuntimeInfo({
    required this.internetSharingRunning,
    required this.bootpdRunning,
    required this.bridgeName,
    required this.bridgeIp,
    required this.bridgeSubnet,
    required this.bridgeUp,
    required this.apActive,
    required this.upstreamInterface,
    required this.natPrimaryDevice,
    required this.hostTunActive,
    required this.accessibilityTrusted,
    required this.canStartWifiHotspot,
    required this.blockerReason,
    required this.advisoryNote,
  });

  final bool internetSharingRunning;
  final bool bootpdRunning;
  final String bridgeName;
  final String bridgeIp;
  final String bridgeSubnet;
  final bool bridgeUp;
  final bool apActive;
  final String upstreamInterface;
  final String natPrimaryDevice;
  final bool hostTunActive;
  final bool accessibilityTrusted;
  final bool canStartWifiHotspot;
  final String blockerReason;
  final String advisoryNote;
}

class AutoResumePreferences {
  const AutoResumePreferences({
    required this.autoResumeEnabled,
    required this.autoStartMode,
    required this.lastHotspotWanted,
    required this.lastVpnBridgeWanted,
    required this.language,
  });

  final bool autoResumeEnabled;
  final InternetSharingControlMode autoStartMode;
  final bool lastHotspotWanted;
  final bool lastVpnBridgeWanted;
  final String language;
}

class HelperStatusInfo {
  const HelperStatusInfo({
    required this.installed,
    this.needsUpdate = false,
    required this.running,
    required this.mode,
    required this.killSwitchLocked,
    required this.utunName,
    required this.pfAnchor,
    required this.activeRules,
    required this.socksPort,
    required this.message,
  });

  final bool installed;
  final bool needsUpdate;
  final bool running;
  final String mode;
  final bool killSwitchLocked;
  final String utunName;
  final String pfAnchor;
  final String activeRules;
  final int socksPort;
  final String message;
}

class HelperActionResult {
  const HelperActionResult({
    required this.succeeded,
    required this.message,
    this.installed,
    this.running,
    this.mode,
    this.killSwitchLocked,
    this.utunName,
    this.pfAnchor,
    this.activeRules,
    this.socksPort,
  });

  final bool succeeded;
  final String message;
  final bool? installed;
  final bool? running;
  final String? mode;
  final bool? killSwitchLocked;
  final String? utunName;
  final String? pfAnchor;
  final String? activeRules;
  final int? socksPort;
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

class AdbWirelessDevice {
  const AdbWirelessDevice({
    required this.id,
    required this.deviceName,
    required this.ipAddress,
    required this.connectPort,
    required this.pairingPort,
    required this.state,
    required this.serial,
    required this.apiLevel,
    required this.onHotspot,
  });

  final String id;
  final String deviceName;
  final String ipAddress;
  final int connectPort;
  final int pairingPort;
  final String state;
  final String serial;
  final String apiLevel;
  final bool onHotspot;

  bool get isConnected => state == 'connected';
  bool get hasConnectPort => connectPort > 0;
  bool get hasPairingPort => pairingPort > 0;
  String get connectEndpoint =>
      connectPort > 0 ? '$ipAddress:$connectPort' : ipAddress;
  String get disconnectTarget =>
      serial.isNotEmpty ? serial : connectEndpoint;
}

class AdbRuntimeStatus {
  const AdbRuntimeStatus({
    required this.adbAvailable,
    required this.adbPath,
    required this.devices,
  });

  final bool adbAvailable;
  final String adbPath;
  final List<AdbWirelessDevice> devices;
}

class AdbActionResult {
  const AdbActionResult({
    required this.succeeded,
    required this.message,
  });

  final bool succeeded;
  final String message;
}
