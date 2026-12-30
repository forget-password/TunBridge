import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/adb_models.dart';
import 'adb_pair_connect_dialog.dart';

class AdbWirelessCard extends StatelessWidget {
  const AdbWirelessCard({
    super.key,
    required this.workspace,
    required this.onShowNotice,
  });

  final GatewayWorkspaceController workspace;
  final ValueChanged<String> onShowNotice;

  void _openPairDialog(
    BuildContext context, {
    AdbWirelessDevice? device,
    bool initialPairMode = true,
  }) {
    final String defaultHost = device?.ipAddress ??
        (workspace.network.connectedClients.isNotEmpty
            ? workspace.network.connectedClients.first.ipAddress
            : '192.168.2.2');
    showDialog<void>(
      context: context,
      builder: (_) => AdbPairConnectDialog(
        controller: workspace.adb,
        strings: workspace.tr,
        initialHost: defaultHost,
        initialPairingPort: (device != null && device.pairingPort > 0)
            ? '${device.pairingPort}'
            : '',
        initialConnectPort: (device != null && device.connectPort > 0)
            ? '${device.connectPort}'
            : '',
        initialPairMode: initialPairMode,
        onCompleted: (msg) {
          if (msg.isNotEmpty && context.mounted) {
            onShowNotice(msg);
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final adb = workspace.adb;
    final List<AdbWirelessDevice> devices = adb.devices;
    final bool busy = adb.isBusy;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    s.adbSectionTitle(devices.length),
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                  MonoTag(
                    text: adb.adbAvailable
                        ? s.adbBonjourTag
                        : s.adbNotInstalledTag,
                    color: adb.adbAvailable
                        ? MacDesktopPalette.accentSky
                        : MacDesktopPalette.amber,
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  MacButton(
                    label: s.btnAdbManual,
                    compact: true,
                    icon: CupertinoIcons.qrcode_viewfinder,
                    onPressed: busy
                        ? null
                        : () => _openPairDialog(
                              context,
                              initialPairMode: true,
                            ),
                  ),
                  MacButton(
                    label: s.btnAdbResetServer,
                    compact: true,
                    icon: CupertinoIcons.refresh,
                    onPressed: busy
                        ? null
                        : () async {
                            final String msg = await adb.restartServer();
                            if (msg.isNotEmpty && context.mounted) {
                              onShowNotice(msg);
                            }
                          },
                  ),
                ],
              ),
            ],
          ),
          if (devices.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: MacDesktopPalette.insetBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: MacDesktopPalette.border),
              ),
              child: Row(
                spacing: 10,
                children: [
                  const Icon(
                    CupertinoIcons.device_phone_portrait,
                    size: 16,
                    color: MacDesktopPalette.textMuted,
                  ),
                  Expanded(
                    child: Text(
                      s.adbEmptyHint,
                      style: const TextStyle(
                        color: MacDesktopPalette.textMuted,
                        fontSize: 11.8,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (final AdbWirelessDevice dev in devices)
                  _buildDeviceRow(context, dev, busy),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildDeviceRow(
    BuildContext context,
    AdbWirelessDevice dev,
    bool busy,
  ) {
    final AppStrings s = workspace.tr;
    final adb = workspace.adb;
    final (String statusLabel, Color statusColor) = switch (dev.state) {
      'connected' => (s.adbStateConnected, MacDesktopPalette.emerald),
      'unauthorized' => (s.adbStateUnauthorized, MacDesktopPalette.amber),
      'offline' => (s.adbStateOffline, MacDesktopPalette.crimson),
      'pairing_ready' => (
          s.adbStatePairingReady(dev.pairingPort),
          MacDesktopPalette.amber,
        ),
      _ => (s.adbStateDiscovered, MacDesktopPalette.accentSky),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: dev.isConnected
              ? MacDesktopPalette.emerald.withValues(alpha: 0.45)
              : (dev.hasPairingPort
                  ? MacDesktopPalette.amber.withValues(alpha: 0.5)
                  : MacDesktopPalette.border),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(
                  CupertinoIcons.device_phone_portrait,
                  size: 16,
                  color: statusColor,
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Text(
                        dev.deviceName,
                        style: const TextStyle(
                          color: MacDesktopPalette.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (dev.onHotspot)
                        MonoTag(
                          text: s.adbTagHotspot,
                          color: MacDesktopPalette.emerald,
                        ),
                      if (dev.apiLevel.isNotEmpty)
                        MonoTag(
                          text: 'API ${dev.apiLevel}',
                          color: MacDesktopPalette.textSecondary,
                        ),
                    ],
                  ),
                  Text(
                    dev.hasConnectPort
                        ? '${dev.ipAddress}:${dev.connectPort}'
                        : (dev.hasPairingPort
                            ? '${dev.ipAddress}:${dev.pairingPort}'
                            : dev.ipAddress),
                    style: const TextStyle(
                      fontFamily: MacDesktopPalette.monoFont,
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              StatusPill(label: statusLabel, color: statusColor),
              if (dev.isConnected)
                MacButton(
                  label: s.btnAdbDisconnect,
                  compact: true,
                  tintColor: MacDesktopPalette.crimson,
                  onPressed: busy
                      ? null
                      : () async {
                          final String msg = await adb.disconnectDevice(
                            dev.disconnectTarget,
                          );
                          if (msg.isNotEmpty && context.mounted) {
                            onShowNotice(msg);
                          }
                        },
                )
              else ...[
                if (dev.hasPairingPort || !dev.hasConnectPort)
                  MacButton(
                    label: s.btnAdbPair,
                    compact: true,
                    primary: dev.hasPairingPort,
                    tintColor:
                        dev.hasPairingPort ? MacDesktopPalette.amber : null,
                    onPressed: busy
                        ? null
                        : () => _openPairDialog(
                              context,
                              device: dev,
                              initialPairMode: true,
                            ),
                  ),
                if (dev.hasConnectPort) ...[
                  if (!dev.hasPairingPort)
                    MacButton(
                      label: s.btnAdbPair,
                      compact: true,
                      onPressed: busy
                          ? null
                          : () => _openPairDialog(
                                context,
                                device: dev,
                                initialPairMode: true,
                              ),
                    ),
                  MacButton(
                    label: s.btnAdbConnect,
                    compact: true,
                    primary: !dev.hasPairingPort,
                    onPressed: busy
                        ? null
                        : () async {
                            final String msg = await adb.connectDevice(
                              host: dev.ipAddress,
                              port: dev.connectPort,
                            );
                            if (msg.isNotEmpty && context.mounted) {
                              onShowNotice(msg);
                            }
                          },
                  ),
                ],
              ],
            ],
          ),
        ],
      ),
    );
  }
}
