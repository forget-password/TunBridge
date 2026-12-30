import 'package:flutter/services.dart';
import '../models/architecture_models.dart';

class ManagementChannelClient {
  const ManagementChannelClient();

  static const MethodChannel _channel = MethodChannel(
    'com.tunbridge/management',
  );

  Future<SystemSnapshotRecord> captureSnapshot(String reason) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'captureSnapshot',
          <String, Object>{'reason': reason},
        );
    if (raw == null) {
      throw StateError('captureSnapshot returned empty payload');
    }
    return _parseSnapshot(raw);
  }

  Future<List<SystemSnapshotRecord>> listSnapshots() async {
    final List<Object?>? rawList = await _channel
        .invokeMethod<List<Object?>>('listSnapshots');
    if (rawList == null) {
      throw StateError('listSnapshots returned empty payload');
    }
    return rawList
        .map((e) => _parseSnapshot(e as Map<Object?, Object?>))
        .toList(growable: false);
  }

  Future<BaselineVerificationReport> verifyBaseline() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('verifyBaseline');
    if (raw == null) {
      throw StateError('verifyBaseline returned empty payload');
    }
    return _parseVerification(raw);
  }

  Future<HotspotRuntimeInfo> inspectHotspotRuntime() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('inspectHotspotRuntime');
    if (raw == null) {
      throw StateError('inspectHotspotRuntime returned empty payload');
    }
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

  Future<HostVpnHealthReport> verifyHostVpnHealth(int mixedPort) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'verifyHostVpnHealth',
          <String, Object>{'mixedPort': mixedPort},
        );
    if (raw == null) {
      throw StateError('verifyHostVpnHealth returned empty payload');
    }
    return _parseVpnHealth(raw);
  }

  Future<bool> openSharingSettings() async {
    final bool? ok = await _channel.invokeMethod<bool>('openSharingSettings');
    return ok == true;
  }

  Future<AutoResumePreferences> loadPreferences() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('loadPreferences');
    if (raw == null) {
      throw StateError('loadPreferences returned empty payload');
    }
    return _parsePreferences(raw);
  }

  Future<AutoResumePreferences> savePreferences({
    bool? autoResumeEnabled,
    InternetSharingControlMode? autoStartMode,
    bool? lastHotspotWanted,
    bool? lastVpnBridgeWanted,
    String? language,
  }) async {
    final Map<String, Object> args = <String, Object>{};
    if (autoResumeEnabled != null) {
      args['autoResumeEnabled'] = autoResumeEnabled;
    }
    if (autoStartMode != null) {
      args['autoStartMode'] =
          autoStartMode == InternetSharingControlMode.experimentalAutoStart
              ? 'experimental'
              : 'guided';
    }
    if (lastHotspotWanted != null) {
      args['lastHotspotWanted'] = lastHotspotWanted;
    }
    if (lastVpnBridgeWanted != null) {
      args['lastVpnBridgeWanted'] = lastVpnBridgeWanted;
    }
    if (language != null) {
      args['language'] = language;
    }
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('savePreferences', args);
    if (raw == null) {
      throw StateError('savePreferences returned empty payload');
    }
    return _parsePreferences(raw);
  }

  Future<HelperStatusInfo> inspectHelperStatus() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('inspectHelperStatus');
    if (raw == null) {
      throw StateError('inspectHelperStatus returned empty payload');
    }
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
      message: raw['message'] as String,
    );
  }

  Future<HelperActionResult> installHelper() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('installHelper');
    if (raw == null) {
      throw StateError('installHelper returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<HelperActionResult> uninstallHelper() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('uninstallHelper');
    if (raw == null) {
      throw StateError('uninstallHelper returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<HelperActionResult> startVpnBridge({
    required String bridgeIf,
    required String bridgeSubnet,
    required String upstreamIf,
    required int socksPort,
    required bool blockIpv6,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'startVpnBridge',
          <String, Object>{
            'bridgeIf': bridgeIf,
            'bridgeSubnet': bridgeSubnet,
            'upstreamIf': upstreamIf,
            'socksPort': socksPort,
            'blockIpv6': blockIpv6,
          },
        );
    if (raw == null) {
      throw StateError('startVpnBridge returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<HelperActionResult> startDirectBypass({
    required String bridgeIf,
    required String bridgeSubnet,
    required String upstreamIf,
    required String upstreamGw,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'startDirectBypass',
          <String, Object>{
            'bridgeIf': bridgeIf,
            'bridgeSubnet': bridgeSubnet,
            'upstreamIf': upstreamIf,
            'upstreamGw': upstreamGw,
          },
        );
    if (raw == null) {
      throw StateError('startDirectBypass returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<HelperActionResult> startLanBridge({
    required String bridgeIf,
    required String bridgeSubnet,
    required String upstreamIf,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'startLanBridge',
          <String, Object>{
            'bridgeIf': bridgeIf,
            'bridgeSubnet': bridgeSubnet,
            'upstreamIf': upstreamIf,
          },
        );
    if (raw == null) {
      throw StateError('startLanBridge returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<HelperActionResult> stopVpnBridge() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('stopVpnBridge');
    if (raw == null) {
      throw StateError('stopVpnBridge returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<HelperActionResult> tryEnableHotspotExperimental({
    required String upstreamIf,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'tryEnableHotspotExperimental',
          <String, Object>{'upstreamIf': upstreamIf},
        );
    if (raw == null) {
      throw StateError('tryEnableHotspotExperimental returned empty payload');
    }
    return _parseHelperAction(raw);
  }

  Future<AdbRuntimeStatus> inspectAdbStatus({
    required String hotspotSubnet,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'inspectAdbStatus',
          <String, Object>{'hotspotSubnet': hotspotSubnet},
        );
    if (raw == null) {
      throw StateError('inspectAdbStatus returned empty payload');
    }
    final List<Object?> rawDevices =
        (raw['devices'] as List<Object?>?) ?? const <Object?>[];
    return AdbRuntimeStatus(
      adbAvailable: raw['adbAvailable'] as bool,
      adbPath: raw['adbPath'] as String,
      devices: rawDevices
          .map((e) => _parseAdbDevice(e as Map<Object?, Object?>))
          .toList(growable: false),
    );
  }

  Future<AdbActionResult> adbConnect({
    required String host,
    required int port,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'adbConnect',
          <String, Object>{
            'host': host,
            'port': port,
          },
        );
    if (raw == null) {
      throw StateError('adbConnect returned empty payload');
    }
    return _parseAdbAction(raw);
  }

  Future<AdbActionResult> adbPair({
    required String host,
    required int pairingPort,
    required String pairingCode,
    int connectPort = 0,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'adbPair',
          <String, Object>{
            'host': host,
            'pairingPort': pairingPort,
            'pairingCode': pairingCode,
            'connectPort': connectPort,
          },
        );
    if (raw == null) {
      throw StateError('adbPair returned empty payload');
    }
    return _parseAdbAction(raw);
  }

  Future<AdbActionResult> adbDisconnect({
    required String endpoint,
  }) async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>(
          'adbDisconnect',
          <String, Object>{'endpoint': endpoint},
        );
    if (raw == null) {
      throw StateError('adbDisconnect returned empty payload');
    }
    return _parseAdbAction(raw);
  }

  Future<AdbActionResult> adbRestartServer() async {
    final Map<Object?, Object?>? raw = await _channel
        .invokeMethod<Map<Object?, Object?>>('adbRestartServer');
    if (raw == null) {
      throw StateError('adbRestartServer returned empty payload');
    }
    return _parseAdbAction(raw);
  }

  static AutoResumePreferences _parsePreferences(Map<Object?, Object?> raw) {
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

  static HelperActionResult _parseHelperAction(Map<Object?, Object?> raw) {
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
    );
  }

  static SystemSnapshotRecord _parseSnapshot(Map<Object?, Object?> raw) {
    return SystemSnapshotRecord(
      snapshotId: raw['snapshotId'] as String,
      timestamp: raw['timestamp'] as String,
      reason: raw['reason'] as String,
      pfSummary: raw['pfSummary'] as String,
      routeSummary: raw['routeSummary'] as String,
      restoredCleanly: raw['restoredCleanly'] as bool,
    );
  }

  static BaselineVerificationReport _parseVerification(
    Map<Object?, Object?> raw,
  ) {
    final List<Object?> checks = raw['checks'] as List<Object?>;
    return BaselineVerificationReport(
      passed: raw['passed'] as bool,
      snapshotId: raw['snapshotId'] as String,
      summary: raw['summary'] as String,
      checks: checks.map(_parseCheckItem).toList(growable: false),
    );
  }

  static HostVpnHealthReport _parseVpnHealth(Map<Object?, Object?> raw) {
    final List<Object?> checks = raw['checks'] as List<Object?>;
    return HostVpnHealthReport(
      healthy: raw['healthy'] as bool,
      rttMs: (raw['rttMs'] as num).toDouble(),
      summary: raw['summary'] as String,
      checks: checks.map(_parseCheckItem).toList(growable: false),
    );
  }

  static VerificationCheckItem _parseCheckItem(Object? entry) {
    final Map<Object?, Object?> m = entry as Map<Object?, Object?>;
    return VerificationCheckItem(
      name: m['name'] as String,
      passed: m['passed'] as bool,
      detail: m['detail'] as String,
    );
  }

  static AdbWirelessDevice _parseAdbDevice(Map<Object?, Object?> raw) {
    return AdbWirelessDevice(
      id: raw['id'] as String,
      deviceName: raw['deviceName'] as String,
      ipAddress: raw['ipAddress'] as String,
      connectPort: (raw['connectPort'] as num).toInt(),
      pairingPort: (raw['pairingPort'] as num).toInt(),
      state: raw['state'] as String,
      serial: raw['serial'] as String,
      apiLevel: raw['apiLevel'] as String,
      onHotspot: raw['onHotspot'] as bool,
    );
  }

  static AdbActionResult _parseAdbAction(Map<Object?, Object?> raw) {
    return AdbActionResult(
      succeeded: raw['succeeded'] as bool,
      message: raw['message'] as String,
    );
  }
}
