import '../../../core/channel/method_channels.dart';
import '../models/traffic_control_models.dart';

class TrafficControlClient {
  const TrafficControlClient();

  Future<TrafficRulesBundle> loadTrafficRules() async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>('loadTrafficRules');
    if (raw is! Map<Object?, Object?>) {
      return const TrafficRulesBundle();
    }
    return _parseBundle(raw);
  }

  Future<TrafficRulesBundle> saveTrafficRules({
    required List<ClientPolicyRule> clientPolicies,
    required List<PortForwardRule> portForwards,
    required List<CustomDnsRule> customDnsRules,
  }) async {
    final Object? raw = await TunBridgeChannels.management
        .invokeMethod<Object?>(
          'saveTrafficRules',
          <String, Object>{
            'clientPolicies':
                clientPolicies.map((e) => e.toMap()).toList(growable: false),
            'portForwards':
                portForwards.map((e) => e.toMap()).toList(growable: false),
            'customDnsRules':
                customDnsRules.map((e) => e.toMap()).toList(growable: false),
          },
        );
    if (raw is! Map<Object?, Object?>) {
      return TrafficRulesBundle(
        clientPolicies: clientPolicies,
        portForwards: portForwards,
        customDnsRules: customDnsRules,
      );
    }
    return _parseBundle(raw);
  }

  static TrafficRulesBundle _parseBundle(Map<Object?, Object?> raw) {
    final List<Object?> rawPolicies =
        (raw['clientPolicies'] as List<Object?>?) ?? const <Object?>[];
    final List<Object?> rawForwards =
        (raw['portForwards'] as List<Object?>?) ?? const <Object?>[];
    final List<Object?> rawDns =
        (raw['customDnsRules'] as List<Object?>?) ?? const <Object?>[];

    return TrafficRulesBundle(
      clientPolicies: rawPolicies
          .whereType<Map<Object?, Object?>>()
          .map(ClientPolicyRule.fromMap)
          .toList(growable: false),
      portForwards: rawForwards
          .whereType<Map<Object?, Object?>>()
          .map(PortForwardRule.fromMap)
          .toList(growable: false),
      customDnsRules: rawDns
          .whereType<Map<Object?, Object?>>()
          .map(CustomDnsRule.fromMap)
          .toList(growable: false),
    );
  }
}
