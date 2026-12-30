import 'package:flutter/services.dart';

abstract final class TunBridgeChannels {
  static const MethodChannel diagnostics = MethodChannel(
    'com.tunbridge/diagnostics',
  );
  static const MethodChannel management = MethodChannel(
    'com.tunbridge/management',
  );

  static T requirePayload<T>(T? value, String methodName) {
    if (value == null) {
      throw StateError('$methodName returned empty payload');
    }
    return value;
  }
}
