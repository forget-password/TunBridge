import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../../network_inspector/models/network_models.dart';
import '../models/hotspot_models.dart';

class HotspotResumeBanner extends StatelessWidget {
  const HotspotResumeBanner({
    super.key,
    required this.workspace,
    required this.onToggleHotspot,
  });

  final GatewayWorkspaceController workspace;
  final ValueChanged<bool> onToggleHotspot;

  @override
  Widget build(BuildContext context) {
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
                    workspace.hotspot.hotspotResumeBanner,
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
            label: workspace.tr.btnEnableHotspot,
            compact: true,
            primary: true,
            onPressed: () => onToggleHotspot(true),
          ),
        ],
      ),
    );
  }
}

class DualSwitchCard extends StatelessWidget {
  const DualSwitchCard({
    super.key,
    required this.workspace,
    required this.onToggleHotspot,
    required this.onToggleVpnBridge,
  });

  final GatewayWorkspaceController workspace;
  final ValueChanged<bool> onToggleHotspot;
  final ValueChanged<bool> onToggleVpnBridge;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final hotspot = workspace.hotspot;
    final network = workspace.network;
    final bool wifiOn = hotspot.wifiHotspotActive;
    final HotspotLifecycleState vpnState = hotspot.lifecycleState;
    final bool vpnOn = hotspot.vpnBridgeActive;
    final MihomoInstanceInfo? core = network.selectedMihomo;
    final HotspotRuntimeInfo? rt = hotspot.hotspotRuntime;

    final (String wifiLabel, Color wifiColor) = wifiOn
        ? (
            vpnOn
                ? s.wifiStatusVpn
                : (hotspot.directBypassActive
                    ? s.wifiStatusDirectBypass
                    : s.wifiStatusPlain),
            MacDesktopPalette.emerald,
          )
        : (s.wifiStatusOff, MacDesktopPalette.textSecondary);

    final (String vpnLabel, Color vpnColor) = switch (vpnState) {
      HotspotLifecycleState.stopped => (
          hotspot.helperInstalled
              ? (hotspot.directBypassActive
                  ? s.vpnStatusBypass
                  : s.vpnStatusIdle)
              : s.vpnStatusNotInstalled,
          MacDesktopPalette.textSecondary,
        ),
      HotspotLifecycleState.running => (
          s.vpnStatusRunning(hotspot.dedicatedUtunName),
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
                      onChanged: onToggleHotspot,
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
                      onChanged: hotspot.isBusyHelperAction
                          ? null
                          : onToggleVpnBridge,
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
                    if (!hotspot.helperInstalled)
                      MacButton(
                        label: hotspot.isBusyHelperAction
                            ? s.btnInstalling
                            : s.btnInstallHelper,
                        compact: true,
                        primary: true,
                        onPressed: hotspot.isBusyHelperAction
                            ? null
                            : workspace.installPrivilegedHelper,
                      )
                    else
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          if (hotspot.helperNeedsUpdate)
                            MacButton(
                              label: hotspot.isBusyHelperAction
                                  ? s.btnInstalling
                                  : s.btnUpdateHelper,
                              compact: true,
                              primary: true,
                              tintColor: MacDesktopPalette.amber,
                              onPressed: hotspot.isBusyHelperAction
                                  ? null
                                  : workspace.installPrivilegedHelper,
                            ),
                          MacButton(
                            label: s.btnUninstallHelper,
                            compact: true,
                            onPressed: hotspot.isBusyHelperAction
                                ? null
                                : workspace.uninstallPrivilegedHelper,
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
                onTap: network.runHostVpnSelfCheck,
                borderRadius: BorderRadius.circular(5),
                child: Text(
                  network.hostVpnHealth != null
                      ? (network.hostVpnHealth!.healthy
                          ? s.hostVpnHealthy(network.hostVpnHealth!.rttMs)
                          : s.hostVpnUnhealthy)
                      : s.hostVpnCheckPrompt,
                  style: TextStyle(
                    color: network.hostVpnHealth?.healthy == true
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
                      network.upstreamInterface,
                      hotspot.hotspotBridgeInterface,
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
                    onPressed: hotspot.openSystemSharingPane,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
