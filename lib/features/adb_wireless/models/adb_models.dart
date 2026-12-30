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
  String get disconnectTarget => serial.isNotEmpty ? serial : connectEndpoint;

  factory AdbWirelessDevice.fromMap(Map<Object?, Object?> raw) {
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

  factory AdbRuntimeStatus.fromMap(Map<Object?, Object?> raw) {
    final List<Object?> rawDevices =
        (raw['devices'] as List<Object?>?) ?? const <Object?>[];
    return AdbRuntimeStatus(
      adbAvailable: raw['adbAvailable'] as bool,
      adbPath: raw['adbPath'] as String,
      devices: rawDevices
          .map((e) => AdbWirelessDevice.fromMap(e as Map<Object?, Object?>))
          .toList(growable: false),
    );
  }
}

class AdbActionResult {
  const AdbActionResult({
    required this.succeeded,
    required this.message,
  });

  final bool succeeded;
  final String message;

  factory AdbActionResult.fromMap(Map<Object?, Object?> raw) {
    return AdbActionResult(
      succeeded: raw['succeeded'] as bool,
      message: raw['message'] as String,
    );
  }
}
