import '../../traffic_control/models/traffic_control_models.dart';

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

enum NodeHealth {
  idle,
  healthy,
  warning,
  blocked,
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

  factory HotspotRuntimeInfo.fromMap(Map<Object?, Object?> raw) {
    return HotspotRuntimeInfo(
      internetSharingRunning: raw['internetSharingRunning'] as bool,
      bootpdRunning: raw['bootpdRunning'] as bool,
      bridgeName: raw['bridgeName'] as String,
      bridgeIp: raw['bridgeIp'] as String,
      bridgeSubnet: raw['bridgeSubnet'] as String,
      bridgeUp: raw['bridgeUp'] as bool,
      apActive: raw['apActive'] as bool,
      upstreamInterface: raw['upstreamInterface'] as String,
      natPrimaryDevice: raw['natPrimaryDevice'] as String,
      hostTunActive: raw['hostTunActive'] as bool,
      accessibilityTrusted: raw['accessibilityTrusted'] as bool,
      canStartWifiHotspot: raw['canStartWifiHotspot'] as bool,
      blockerReason: raw['blockerReason'] as String,
      advisoryNote: raw['advisoryNote'] as String,
    );
  }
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

  factory AutoResumePreferences.fromMap(Map<Object?, Object?> raw) {
    final String modeStr = raw['autoStartMode'] as String;
    return AutoResumePreferences(
      autoResumeEnabled: raw['autoResumeEnabled'] as bool,
      autoStartMode: modeStr == 'experimental'
          ? InternetSharingControlMode.experimentalAutoStart
          : InternetSharingControlMode.deepLinkAssist,
      lastHotspotWanted: raw['lastHotspotWanted'] as bool,
      lastVpnBridgeWanted: raw['lastVpnBridgeWanted'] as bool,
      language: raw['language'] as String? ?? 'zh',
    );
  }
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
    this.clientMetrics = const <String, ClientLiveMetric>{},
    this.portForwardMetrics = const <PortForwardMetric>[],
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
  final Map<String, ClientLiveMetric> clientMetrics;
  final List<PortForwardMetric> portForwardMetrics;
  final String message;

  factory HelperStatusInfo.fromMap(Map<Object?, Object?> raw) {
    return HelperStatusInfo(
      installed: raw['installed'] as bool,
      needsUpdate: (raw['needsUpdate'] as bool?) ?? false,
      running: raw['running'] as bool,
      mode: raw['mode'] as String,
      killSwitchLocked: raw['killSwitchLocked'] as bool,
      utunName: raw['utunName'] as String,
      pfAnchor: raw['pfAnchor'] as String,
      activeRules: raw['activeRules'] as String,
      socksPort: raw['socksPort'] as int,
      clientMetrics: _parseClientMetrics(raw['clientMetrics']),
      portForwardMetrics: _parsePortForwardMetrics(raw['portForwardMetrics']),
      message: raw['message'] as String,
    );
  }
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
    this.clientMetrics = const <String, ClientLiveMetric>{},
    this.portForwardMetrics = const <PortForwardMetric>[],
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
  final Map<String, ClientLiveMetric> clientMetrics;
  final List<PortForwardMetric> portForwardMetrics;

  factory HelperActionResult.fromMap(Map<Object?, Object?> raw) {
    return HelperActionResult(
      succeeded: raw['succeeded'] as bool,
      message: raw['message'] as String,
      installed: raw['installed'] as bool?,
      running: raw['running'] as bool?,
      mode: raw['mode'] as String?,
      killSwitchLocked: raw['killSwitchLocked'] as bool?,
      utunName: raw['utunName'] as String?,
      pfAnchor: raw['pfAnchor'] as String?,
      activeRules: raw['activeRules'] as String?,
      socksPort: raw['socksPort'] as int?,
      clientMetrics: _parseClientMetrics(raw['clientMetrics']),
      portForwardMetrics: _parsePortForwardMetrics(raw['portForwardMetrics']),
    );
  }
}

Map<String, ClientLiveMetric> _parseClientMetrics(Object? raw) {
  if (raw is! Map<Object?, Object?>) {
    return const <String, ClientLiveMetric>{};
  }
  final Map<String, ClientLiveMetric> out = <String, ClientLiveMetric>{};
  for (final MapEntry<Object?, Object?> e in raw.entries) {
    final Object? k = e.key;
    final Object? v = e.value;
    if (k is String && v is Map<Object?, Object?>) {
      out[k] = ClientLiveMetric.fromMap(v);
    }
  }
  return out;
}

List<PortForwardMetric> _parsePortForwardMetrics(Object? raw) {
  if (raw is! List<Object?>) {
    return const <PortForwardMetric>[];
  }
  return raw
      .whereType<Map<Object?, Object?>>()
      .map(PortForwardMetric.fromMap)
      .toList(growable: false);
}
