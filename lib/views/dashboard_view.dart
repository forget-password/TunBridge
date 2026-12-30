import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_strings.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';
import 'widgets/traffic_sparkline.dart';

class DashboardView extends StatelessWidget {
  const DashboardView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  void _showNotice(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: MacDesktopPalette.cardAltBg,
        content: Text(
          message,
          style: const TextStyle(
            color: MacDesktopPalette.textPrimary,
            fontSize: 12,
          ),
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _onToggleWifiHotspot(BuildContext context, bool targetOn) async {
    final String? notice = await controller.toggleWifiHotspot(
      targetOn: targetOn,
    );
    if (notice != null && notice.isNotEmpty && context.mounted) {
      _showNotice(context, notice);
    }
  }

  Future<void> _onToggleVpnBridge(BuildContext context, bool targetOn) async {
    final String? err = await controller.setVpnBridgeEnabled(targetOn);
    if (err != null && err.isNotEmpty && context.mounted) {
      _showNotice(context, err);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (controller.hotspotResumeBanner.isNotEmpty)
          _buildResumeBanner(context),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Expanded(flex: 6, child: _buildDualSwitchCard(context)),
              Expanded(flex: 5, child: _buildThroughputCard()),
            ],
          ),
        ),
        _buildTopologyAndSelfCheckCard(),
        _buildAdbWirelessCard(context),
        _buildConnectedDevicesCard(),
      ],
    );
  }

  Widget _buildResumeBanner(BuildContext context) {
    return MacCard(
      borderColor: MacDesktopPalette.amber.withValues(alpha: 0.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          Expanded(
            child: Row(
              spacing: 8,
              children: [
                const Icon(
                  CupertinoIcons.info_circle_fill,
                  size: 16,
                  color: MacDesktopPalette.amber,
                ),
                Expanded(
                  child: Text(
                    controller.hotspotResumeBanner,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          MacButton(
            label: controller.tr.btnEnableHotspot,
            compact: true,
            primary: true,
            onPressed: () => _onToggleWifiHotspot(context, true),
          ),
        ],
      ),
    );
  }

  Widget _buildDualSwitchCard(BuildContext context) {
    final AppStrings s = controller.tr;
    final bool wifiOn = controller.wifiHotspotActive;
    final HotspotLifecycleState vpnState = controller.lifecycleState;
    final bool vpnOn = controller.vpnBridgeActive;
    final MihomoInstanceInfo? core = controller.selectedMihomo;
    final HotspotRuntimeInfo? rt = controller.hotspotRuntime;

    final (String wifiLabel, Color wifiColor) = wifiOn
        ? (
            vpnOn
                ? s.wifiStatusVpn
                : (controller.directBypassActive
                    ? s.wifiStatusDirectBypass
                    : s.wifiStatusPlain),
            MacDesktopPalette.emerald,
          )
        : (s.wifiStatusOff, MacDesktopPalette.textSecondary);

    final (String vpnLabel, Color vpnColor) = switch (vpnState) {
      HotspotLifecycleState.stopped => (
          controller.helperInstalled
              ? (controller.directBypassActive
                  ? s.vpnStatusBypass
                  : s.vpnStatusIdle)
              : s.vpnStatusNotInstalled,
          MacDesktopPalette.textSecondary,
        ),
      HotspotLifecycleState.running => (
          s.vpnStatusRunning(controller.dedicatedUtunName),
          MacDesktopPalette.accentSky,
        ),
      HotspotLifecycleState.killSwitchLocked => (
          s.vpnStatusLocked,
          MacDesktopPalette.crimson,
        ),
    };

    return MacCard(
      borderColor: vpnState == HotspotLifecycleState.killSwitchLocked
          ? MacDesktopPalette.crimson.withValues(alpha: 0.55)
          : MacDesktopPalette.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          // Switch 1: Plain Wi-Fi Hotspot
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 10,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: wifiColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Icon(
                              CupertinoIcons.personalhotspot,
                              color: wifiColor,
                              size: 16,
                            ),
                          ),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  s.switch1Title,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: MacDesktopPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                StatusPill(label: wifiLabel, color: wifiColor),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: wifiOn,
                      activeTrackColor: MacDesktopPalette.emerald,
                      onChanged: (val) => _onToggleWifiHotspot(context, val),
                    ),
                  ],
                ),
                if (rt != null && rt.blockerReason.isNotEmpty)
                  Text(
                    rt.blockerReason,
                    style: const TextStyle(
                      color: MacDesktopPalette.crimson,
                      fontSize: 11,
                    ),
                  )
                else if (rt != null && rt.advisoryNote.isNotEmpty)
                  Text(
                    rt.advisoryNote,
                    style: const TextStyle(
                      color: MacDesktopPalette.amber,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),

          // Switch 2: Hotspot VPN Forwarding (Go On-Demand Helper)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: vpnState == HotspotLifecycleState.killSwitchLocked
                    ? MacDesktopPalette.crimson.withValues(alpha: 0.6)
                    : MacDesktopPalette.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 10,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: vpnColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Icon(
                              vpnState == HotspotLifecycleState.killSwitchLocked
                                  ? CupertinoIcons.lock_shield_fill
                                  : CupertinoIcons.shield_lefthalf_fill,
                              color: vpnColor,
                              size: 16,
                            ),
                          ),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  s.switch2Title,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: MacDesktopPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                StatusPill(label: vpnLabel, color: vpnColor),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: vpnOn,
                      activeTrackColor: MacDesktopPalette.accentBlue,
                      onChanged: controller.isBusyHelperAction
                          ? null
                          : (val) => _onToggleVpnBridge(context, val),
                    ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      core != null
                          ? s.proxyCoreLabel(core.clientName, core.mixedPort)
                          : s.proxyCoreNotFound,
                      style: const TextStyle(
                        fontFamily: MacDesktopPalette.monoFont,
                        color: MacDesktopPalette.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    if (!controller.helperInstalled)
                      MacButton(
                        label: controller.isBusyHelperAction
                            ? s.btnInstalling
                            : s.btnInstallHelper,
                        compact: true,
                        primary: true,
                        onPressed: controller.isBusyHelperAction
                            ? null
                            : controller.installPrivilegedHelper,
                      )
                    else
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          if (controller.helperNeedsUpdate)
                            MacButton(
                              label: controller.isBusyHelperAction
                                  ? s.btnInstalling
                                  : s.btnUpdateHelper,
                              compact: true,
                              primary: true,
                              tintColor: MacDesktopPalette.amber,
                              onPressed: controller.isBusyHelperAction
                                  ? null
                                  : controller.installPrivilegedHelper,
                            ),
                          MacButton(
                            label: s.btnUninstallHelper,
                            compact: true,
                            onPressed: controller.isBusyHelperAction
                                ? null
                                : controller.uninstallPrivilegedHelper,
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Summary & quick actions
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              InkWell(
                onTap: controller.runHostVpnSelfCheck,
                borderRadius: BorderRadius.circular(5),
                child: Text(
                  controller.hostVpnHealth != null
                      ? (controller.hostVpnHealth!.healthy
                          ? s.hostVpnHealthy(controller.hostVpnHealth!.rttMs)
                          : s.hostVpnUnhealthy)
                      : s.hostVpnCheckPrompt,
                  style: TextStyle(
                    color: controller.hostVpnHealth?.healthy == true
                        ? MacDesktopPalette.emerald
                        : MacDesktopPalette.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    s.outboundLabel(
                      controller.upstreamInterface,
                      controller.hotspotBridgeInterface,
                    ),
                    style: const TextStyle(
                      fontFamily: MacDesktopPalette.monoFont,
                      color: MacDesktopPalette.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  MacButton(
                    label: s.btnSystemSharing,
                    compact: true,
                    onPressed: controller.openSystemSharingPane,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThroughputCard() {
    final AppStrings s = controller.tr;
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                s.throughputTitle,
                style: const TextStyle(
                  color: MacDesktopPalette.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  _SpeedReadout(
                    arrow: '↓',
                    color: MacDesktopPalette.accentBlue,
                    value: formatThroughput(controller.currentRxKbps),
                  ),
                  _SpeedReadout(
                    arrow: '↑',
                    color: MacDesktopPalette.emerald,
                    value: formatThroughput(controller.currentTxKbps),
                  ),
                ],
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: TrafficSparkline(
              samples: controller.samples,
              height: 118,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              MonoTag(
                text: controller.rateSourceInterface.isEmpty
                    ? s.rateInit
                    : s.rateSource(controller.rateSourceInterface),
                color: MacDesktopPalette.textSecondary,
              ),
              MonoTag(
                text: s.dnsMapTag(controller.mapDnsSubnet),
                color: MacDesktopPalette.accentSky,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopologyAndSelfCheckCard() {
    final AppStrings s = controller.tr;
    final List<PipelineHopInfo> hops = controller.pipelineHops;
    final List<ProtocolCheckItem> checks = controller.protocolChecks;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          MacSectionTitle(
            title: s.topologyTitle,
            trailing: MonoTag(
              text: controller.pfAnchorName,
              color: MacDesktopPalette.amber,
            ),
          ),
          Row(
            spacing: 6,
            children: [
              for (int i = 0; i < hops.length; i++) ...[
                Expanded(child: _CompactHopBox(hop: hops[i])),
                if (i < hops.length - 1)
                  const Icon(
                    CupertinoIcons.chevron_right,
                    size: 12,
                    color: MacDesktopPalette.textMuted,
                  ),
              ],
            ],
          ),
          Container(height: 1, color: MacDesktopPalette.border),
          Row(
            spacing: 10,
            children: [
              for (final ProtocolCheckItem item in checks)
                Expanded(child: _CompactCheckTile(item: item, strings: s)),
            ],
          ),
        ],
      ),
    );
  }

  void _openAdbPairDialog(
    BuildContext context, {
    AdbWirelessDevice? device,
    bool initialPairMode = true,
  }) {
    final String defaultHost = device?.ipAddress ??
        (controller.connectedClients.isNotEmpty
            ? controller.connectedClients.first.ipAddress
            : '192.168.2.2');
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => _AdbPairConnectDialog(
        controller: controller,
        initialHost: defaultHost,
        initialPairingPort:
            (device != null && device.pairingPort > 0) ? '${device.pairingPort}' : '',
        initialConnectPort:
            (device != null && device.connectPort > 0) ? '${device.connectPort}' : '',
        initialPairMode: initialPairMode,
        onCompleted: (msg) {
          if (msg.isNotEmpty && context.mounted) {
            _showNotice(context, msg);
          }
        },
      ),
    );
  }

  Widget _buildAdbWirelessCard(BuildContext context) {
    final AppStrings s = controller.tr;
    final List<AdbWirelessDevice> devices = controller.adbDevices;
    final bool busy = controller.isBusyAdbAction;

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
                    text: controller.adbAvailable
                        ? s.adbBonjourTag
                        : s.adbNotInstalledTag,
                    color: controller.adbAvailable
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
                        : () => _openAdbPairDialog(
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
                            final String msg =
                                await controller.restartAdbServer();
                            if (msg.isNotEmpty && context.mounted) {
                              _showNotice(context, msg);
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
                  _buildAdbDeviceRow(context, dev, busy),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildAdbDeviceRow(
    BuildContext context,
    AdbWirelessDevice dev,
    bool busy,
  ) {
    final AppStrings s = controller.tr;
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
                          final String msg = await controller
                              .disconnectAdbDevice(dev.disconnectTarget);
                          if (msg.isNotEmpty && context.mounted) {
                            _showNotice(context, msg);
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
                        : () => _openAdbPairDialog(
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
                          : () => _openAdbPairDialog(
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
                            final String msg =
                                await controller.connectAdbDevice(
                              host: dev.ipAddress,
                              port: dev.connectPort,
                            );
                            if (msg.isNotEmpty && context.mounted) {
                              _showNotice(context, msg);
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

  Widget _buildConnectedDevicesCard() {
    final AppStrings s = controller.tr;
    final List<HotspotClientLease> clients = controller.connectedClients;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          MacSectionTitle(
            title: s.connectedDevicesTitle(clients.length),
            trailing: MonoTag(
              text: s.dhcpLeaseTag,
              color: MacDesktopPalette.textMuted,
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: MacDesktopPalette.border),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(flex: 3, child: _TableHead(s.colDeviceName)),
                      Expanded(flex: 2, child: _TableHead(s.colAssignedIp)),
                      Expanded(flex: 3, child: _TableHead(s.colMacAddress)),
                      Expanded(flex: 2, child: _TableHead(s.colActiveSessions)),
                      Expanded(flex: 2, child: _TableHead(s.colStatus)),
                    ],
                  ),
                ),
                if (clients.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        s.noDevicesHint,
                        style: const TextStyle(
                          color: MacDesktopPalette.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  for (final HotspotClientLease c in clients)
                    Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: MacDesktopPalette.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              c.hostname,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: MacDesktopPalette.textPrimary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              c.ipAddress,
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              c.macAddress,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              '${c.activeSessions}',
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              c.rateLabel,
                              style: const TextStyle(
                                color: MacDesktopPalette.emerald,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedReadout extends StatelessWidget {
  const _SpeedReadout({
    required this.arrow,
    required this.color,
    required this.value,
  });

  final String arrow;
  final Color color;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Text(
          arrow,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontFamily: MacDesktopPalette.monoFont,
            fontFeatures: MacDesktopPalette.tabularNums,
            color: MacDesktopPalette.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _CompactHopBox extends StatelessWidget {
  const _CompactHopBox({required this.hop});

  final PipelineHopInfo hop;

  @override
  Widget build(BuildContext context) {
    final Color dotColor = switch (hop.health) {
      NodeHealth.idle => MacDesktopPalette.textMuted,
      NodeHealth.healthy => MacDesktopPalette.emerald,
      NodeHealth.warning => MacDesktopPalette.amber,
      NodeHealth.blocked => MacDesktopPalette.crimson,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: MacDesktopPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          Row(
            spacing: 6,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Text(
                  hop.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: MacDesktopPalette.textPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Text(
            hop.endpoint,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textMuted,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactCheckTile extends StatelessWidget {
  const _CompactCheckTile({required this.item, required this.strings});

  final ProtocolCheckItem item;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final (String badge, Color col) = switch (item.state) {
      ProtocolCheckState.untested => (
          strings.checkUntested,
          MacDesktopPalette.textMuted,
        ),
      ProtocolCheckState.protectedBlock => (
          strings.checkProtected,
          MacDesktopPalette.accentSky,
        ),
      ProtocolCheckState.passed => (
          strings.checkPassed,
          MacDesktopPalette.emerald,
        ),
      ProtocolCheckState.failed => (
          strings.checkFailed,
          MacDesktopPalette.crimson,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: MacDesktopPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  item.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: MacDesktopPalette.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              StatusPill(label: badge, color: col),
            ],
          ),
          Text(
            item.routeHint,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textMuted,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _TableHead extends StatelessWidget {
  const _TableHead(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: MacDesktopPalette.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _AdbPairConnectDialog extends StatefulWidget {
  const _AdbPairConnectDialog({
    required this.controller,
    required this.initialHost,
    required this.initialPairingPort,
    required this.initialConnectPort,
    required this.initialPairMode,
    required this.onCompleted,
  });

  final TunBridgeController controller;
  final String initialHost;
  final String initialPairingPort;
  final String initialConnectPort;
  final bool initialPairMode;
  final ValueChanged<String> onCompleted;

  @override
  State<_AdbPairConnectDialog> createState() => _AdbPairConnectDialogState();
}

class _AdbPairConnectDialogState extends State<_AdbPairConnectDialog> {
  late bool _pairMode;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _pairingPortCtrl;
  late final TextEditingController _pairingCodeCtrl;
  late final TextEditingController _connectPortCtrl;
  bool _submitting = false;
  String _errorMessage = '';

  @override
  void initState() {
    super.initState();
    _pairMode = widget.initialPairMode;
    _hostCtrl = TextEditingController(text: widget.initialHost);
    _pairingPortCtrl = TextEditingController(text: widget.initialPairingPort);
    _pairingCodeCtrl = TextEditingController();
    _connectPortCtrl = TextEditingController(
      text: widget.initialConnectPort.isNotEmpty
          ? widget.initialConnectPort
          : '5555',
    );
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _pairingPortCtrl.dispose();
    _pairingCodeCtrl.dispose();
    _connectPortCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final String host = _hostCtrl.text.trim();
    if (host.isEmpty) return;

    setState(() {
      _submitting = true;
      _errorMessage = '';
    });

    if (_pairMode) {
      final int pairPort = int.tryParse(_pairingPortCtrl.text.trim()) ?? 0;
      final String code = _pairingCodeCtrl.text.trim();
      final int connPort = int.tryParse(widget.initialConnectPort) ?? 0;
      if (pairPort <= 0 || code.isEmpty) {
        setState(() {
          _submitting = false;
          _errorMessage = '请填写有效的配对端口与 6 位配对码';
        });
        return;
      }
      final AdbActionResult res = await widget.controller.pairAdbDevice(
        host: host,
        pairingPort: pairPort,
        pairingCode: code,
        connectPort: connPort,
      );
      if (!mounted) return;
      if (res.succeeded) {
        Navigator.of(context).pop();
        widget.onCompleted(res.message);
      } else {
        setState(() {
          _submitting = false;
          _errorMessage = res.message;
        });
      }
    } else {
      final int connPort = int.tryParse(_connectPortCtrl.text.trim()) ?? 0;
      if (connPort <= 0) {
        setState(() {
          _submitting = false;
          _errorMessage = '请填写有效的无线调试连接端口';
        });
        return;
      }
      final String msg = await widget.controller.connectAdbDevice(
        host: host,
        port: connPort,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onCompleted(msg);
    }
  }

  Widget _buildInputField({
    required String label,
    required TextEditingController controller,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: MacDesktopPalette.textSecondary,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(
          height: 34,
          child: TextField(
            controller: controller,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textPrimary,
              fontSize: 12.5,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                color: MacDesktopPalette.textMuted,
                fontSize: 12,
              ),
              filled: true,
              fillColor: MacDesktopPalette.insetBg,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(color: MacDesktopPalette.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(7),
                borderSide: const BorderSide(
                  color: MacDesktopPalette.accentBlue,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = widget.controller.tr;

    return Dialog(
      backgroundColor: MacDesktopPalette.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: MacDesktopPalette.borderStrong, width: 1),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    s.adbDialogPairTitle,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    s.adbDialogPairSubtitle,
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: MacButton(
                      label: s.adbModePairAndConnect,
                      primary: _pairMode,
                      compact: true,
                      onPressed: () => setState(() {
                        _pairMode = true;
                        _errorMessage = '';
                      }),
                    ),
                  ),
                  Expanded(
                    child: MacButton(
                      label: s.adbModeDirectConnect,
                      primary: !_pairMode,
                      compact: true,
                      onPressed: () => setState(() {
                        _pairMode = false;
                        _errorMessage = '';
                      }),
                    ),
                  ),
                ],
              ),
              _buildInputField(
                label: s.adbFieldHost,
                controller: _hostCtrl,
                hint: '192.168.2.2',
              ),
              if (_pairMode)
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: _buildInputField(
                        label: s.adbFieldPairingPort,
                        controller: _pairingPortCtrl,
                        hint: '38887',
                      ),
                    ),
                    Expanded(
                      child: _buildInputField(
                        label: s.adbFieldPairingCode,
                        controller: _pairingCodeCtrl,
                        hint: '123456',
                      ),
                    ),
                  ],
                )
              else
                _buildInputField(
                  label: s.adbFieldConnectPort,
                  controller: _connectPortCtrl,
                  hint: '42161',
                ),
              if (_errorMessage.isNotEmpty)
                Text(
                  _errorMessage,
                  style: const TextStyle(
                    color: MacDesktopPalette.crimson,
                    fontSize: 11.5,
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  MacButton(
                    label: s.btnCancel,
                    onPressed:
                        _submitting ? null : () => Navigator.of(context).pop(),
                  ),
                  MacButton(
                    label: _pairMode ? s.btnConfirmPair : s.btnConfirmConnect,
                    primary: true,
                    onPressed: _submitting ? null : _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
