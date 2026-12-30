import '../../../core/channel/method_channels.dart';
import '../models/hotspot_models.dart';

class HotspotGatewayClient {
  const HotspotGatewayClient();

  Future<HotspotRuntimeInfo> inspectHotspotRuntime() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('inspectHotspotRuntime'),
      'inspectHotspotRuntime',
    );
    return HotspotRuntimeInfo.fromMap(raw);
  }

  Future<bool> openSharingSettings() async {
    final bool? ok = await TunBridgeChannels.management
        .invokeMethod<bool>('openSharingSettings');
    return ok == true;
  }

  Future<AutoResumePreferences> loadPreferences() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('loadPreferences'),
      'loadPreferences',
    );
    return AutoResumePreferences.fromMap(raw);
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
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('savePreferences', args),
      'savePreferences',
    );
    return AutoResumePreferences.fromMap(raw);
  }

  Future<HelperStatusInfo> inspectHelperStatus() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('inspectHelperStatus'),
      'inspectHelperStatus',
    );
    return HelperStatusInfo.fromMap(raw);
  }

  Future<HelperActionResult> installHelper() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('installHelper'),
      'installHelper',
    );
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> uninstallHelper() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('uninstallHelper'),
      'uninstallHelper',
    );
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> applyGatewaySpec(
    Map<String, Object> spec,
  ) async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>(
          'applyGatewaySpec',
          <String, Object>{'spec': spec},
        );
    if (raw is! Map<Object?, Object?>) {
      return const HelperActionResult(
        succeeded: false,
        message: 'applyGatewaySpec unsupported',
      );
    }
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> startVpnBridge({
    required String bridgeIf,
    required String bridgeSubnet,
    required String upstreamIf,
    String upstreamGw = '',
    required int socksPort,
    required bool blockIpv6,
    List<Map<String, Object>> clientPolicies = const <Map<String, Object>>[],
    List<Map<String, Object>> portForwards = const <Map<String, Object>>[],
    List<Map<String, Object>> customDnsRules = const <Map<String, Object>>[],
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'startVpnBridge',
        <String, Object>{
          'bridgeIf': bridgeIf,
          'bridgeSubnet': bridgeSubnet,
          'upstreamIf': upstreamIf,
          'upstreamGw': upstreamGw,
          'socksPort': socksPort,
          'blockIpv6': blockIpv6,
          'clientPolicies': clientPolicies,
          'portForwards': portForwards,
          'customDnsRules': customDnsRules,
        },
      ),
      'startVpnBridge',
    );
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> startDirectBypass({
    required String bridgeIf,
    required String bridgeSubnet,
    required String upstreamIf,
    required String upstreamGw,
    int socksPort = 0,
    bool blockIpv6 = true,
    List<Map<String, Object>> clientPolicies = const <Map<String, Object>>[],
    List<Map<String, Object>> portForwards = const <Map<String, Object>>[],
    List<Map<String, Object>> customDnsRules = const <Map<String, Object>>[],
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'startDirectBypass',
        <String, Object>{
          'bridgeIf': bridgeIf,
          'bridgeSubnet': bridgeSubnet,
          'upstreamIf': upstreamIf,
          'upstreamGw': upstreamGw,
          'socksPort': socksPort,
          'blockIpv6': blockIpv6,
          'clientPolicies': clientPolicies,
          'portForwards': portForwards,
          'customDnsRules': customDnsRules,
        },
      ),
      'startDirectBypass',
    );
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> startLanBridge({
    required String bridgeIf,
    required String bridgeSubnet,
    required String upstreamIf,
    String upstreamGw = '',
    int socksPort = 0,
    bool blockIpv6 = true,
    List<Map<String, Object>> clientPolicies = const <Map<String, Object>>[],
    List<Map<String, Object>> portForwards = const <Map<String, Object>>[],
    List<Map<String, Object>> customDnsRules = const <Map<String, Object>>[],
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'startLanBridge',
        <String, Object>{
          'bridgeIf': bridgeIf,
          'bridgeSubnet': bridgeSubnet,
          'upstreamIf': upstreamIf,
          'upstreamGw': upstreamGw,
          'socksPort': socksPort,
          'blockIpv6': blockIpv6,
          'clientPolicies': clientPolicies,
          'portForwards': portForwards,
          'customDnsRules': customDnsRules,
        },
      ),
      'startLanBridge',
    );
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> stopVpnBridge() async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management
          .invokeMethod<Map<Object?, Object?>>('stopVpnBridge'),
      'stopVpnBridge',
    );
    return HelperActionResult.fromMap(raw);
  }

  Future<HelperActionResult> tryEnableHotspotExperimental({
    required String upstreamIf,
  }) async {
    final Map<Object?, Object?> raw = TunBridgeChannels.requirePayload(
      await TunBridgeChannels.management.invokeMethod<Map<Object?, Object?>>(
        'tryEnableHotspotExperimental',
        <String, Object>{'upstreamIf': upstreamIf},
      ),
      'tryEnableHotspotExperimental',
    );
    return HelperActionResult.fromMap(raw);
  }
}
