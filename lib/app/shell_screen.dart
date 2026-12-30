import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../core/l10n/app_strings.dart';
import '../core/theme/macos_theme.dart';
import '../features/baseline_audit/widgets/snapshots_logs_view.dart';
import '../features/hotspot_gateway/models/hotspot_models.dart';
import '../features/hotspot_gateway/widgets/pf_tunnel_view.dart';
import '../features/network_inspector/widgets/diagnostics_view.dart';
import '../features/packet_capture/widgets/packet_capture_view.dart';
import '../features/traffic_control/widgets/traffic_control_view.dart';
import 'gateway_workspace_controller.dart';
import 'navigation_section.dart';
import 'overview_dashboard_view.dart';

class TunBridgeShellScreen extends StatelessWidget {
  const TunBridgeShellScreen({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: workspace,
      builder: (context, _) {
        return Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSidebar(),
              Container(width: 1, color: MacDesktopPalette.border),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildWindowToolbar(),
                    Container(height: 1, color: MacDesktopPalette.border),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(18),
                        child: _buildActiveSection(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSidebar() {
    final AppStrings s = workspace.tr;
    final hotspot = workspace.hotspot;
    final HotspotLifecycleState state = hotspot.lifecycleState;
    final bool wifiOn = hotspot.wifiHotspotActive;
    final Color dotCol = switch (state) {
      HotspotLifecycleState.stopped =>
        wifiOn ? MacDesktopPalette.emerald : MacDesktopPalette.textMuted,
      HotspotLifecycleState.running => MacDesktopPalette.accentSky,
      HotspotLifecycleState.killSwitchLocked => MacDesktopPalette.crimson,
    };
    final String stateText = switch (state) {
      HotspotLifecycleState.stopped => wifiOn
          ? (hotspot.directBypassActive
              ? s.stateDirectBypass
              : s.statePlainHotspot)
          : s.stateStandby,
      HotspotLifecycleState.running => s.stateHotspotVpn,
      HotspotLifecycleState.killSwitchLocked => s.stateKillSwitch,
    };
    final selectedMihomo = workspace.network.selectedMihomo;

    return Container(
      width: 212,
      color: MacDesktopPalette.sidebarBg,
      padding: const EdgeInsets.fromLTRB(12, 42, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: MacDesktopPalette.accentBlue,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: const Icon(
                        CupertinoIcons.personalhotspot,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TunBridge',
                            style: TextStyle(
                              color: MacDesktopPalette.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Hotspot Proxy Gateway',
                            style: TextStyle(
                              color: MacDesktopPalette.textMuted,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      s.groupGateway,
                      style: const TextStyle(
                        color: MacDesktopPalette.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.waveform_path_ecg,
                    label: s.navOverview,
                    selected:
                        workspace.currentSection == NavigationSection.overview,
                    onTap: () =>
                        workspace.selectSection(NavigationSection.overview),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.person_2_square_stack,
                    label: s.navTrafficControl,
                    selected: workspace.currentSection ==
                        NavigationSection.trafficControl,
                    onTap: () => workspace
                        .selectSection(NavigationSection.trafficControl),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.arrow_branch,
                    label: s.navProxyAndNetwork,
                    selected: workspace.currentSection ==
                        NavigationSection.proxyAndNetwork,
                    onTap: () => workspace
                        .selectSection(NavigationSection.proxyAndNetwork),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      s.groupSystem,
                      style: const TextStyle(
                        color: MacDesktopPalette.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.antenna_radiowaves_left_right,
                    label: s.navPacketCapture,
                    selected: workspace.currentSection ==
                        NavigationSection.packetCapture,
                    onTap: () => workspace
                        .selectSection(NavigationSection.packetCapture),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.slider_horizontal_3,
                    label: s.navRulesAndEngine,
                    selected: workspace.currentSection ==
                        NavigationSection.rulesAndEngine,
                    onTap: () => workspace
                        .selectSection(NavigationSection.rulesAndEngine),
                  ),
                  _SidebarItem(
                    icon: Icons.terminal_rounded,
                    label: s.navSnapshotsAndLogs,
                    selected: workspace.currentSection ==
                        NavigationSection.snapshotsAndLogs,
                    onTap: () => workspace
                        .selectSection(NavigationSection.snapshotsAndLogs),
                  ),
                ],
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: MacDesktopPalette.cardBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 6,
              children: [
                Expanded(
                  child: Row(
                    spacing: 7,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dotCol,
                          shape: BoxShape.circle,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          stateText,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: MacDesktopPalette.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  selectedMihomo != null ? ':${selectedMihomo.mixedPort}' : '—',
                  style: const TextStyle(
                    fontFamily: MacDesktopPalette.monoFont,
                    color: MacDesktopPalette.textMuted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWindowToolbar() {
    final AppStrings s = workspace.tr;
    final String title = switch (workspace.currentSection) {
      NavigationSection.overview => s.navOverview,
      NavigationSection.trafficControl => s.navTrafficControl,
      NavigationSection.proxyAndNetwork => s.navProxyAndNetwork,
      NavigationSection.packetCapture => s.navPacketCapture,
      NavigationSection.rulesAndEngine => s.navRulesAndEngine,
      NavigationSection.snapshotsAndLogs => s.navSnapshotsAndLogs,
    };
    final selectedMihomo = workspace.network.selectedMihomo;

    return Container(
      height: 46,
      color: MacDesktopPalette.toolbarBg,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: MacDesktopPalette.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Row(
            spacing: 8,
            children: [
              if (selectedMihomo != null)
                MonoTag(
                  text:
                      '${selectedMihomo.clientName} • 127.0.0.1:${selectedMihomo.mixedPort}',
                  color: selectedMihomo.isProcessRunning
                      ? MacDesktopPalette.emerald
                      : MacDesktopPalette.amber,
                ),
              MonoTag(
                text: workspace.hotspot.ipv6PolicyMode ==
                        Ipv6PolicyMode.failClosedGuard
                    ? s.tagIpv6Blocked
                    : s.tagIpv6Allowed,
                color: MacDesktopPalette.accentSky,
              ),
              MacButton(
                label: s.btnSwitchLang,
                compact: true,
                icon: CupertinoIcons.globe,
                onPressed: workspace.hotspot.toggleLanguage,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveSection() {
    return switch (workspace.currentSection) {
      NavigationSection.overview => OverviewDashboardView(workspace: workspace),
      NavigationSection.trafficControl =>
        TrafficControlView(workspace: workspace),
      NavigationSection.proxyAndNetwork =>
        DiagnosticsView(workspace: workspace),
      NavigationSection.packetCapture =>
        PacketCaptureView(workspace: workspace),
      NavigationSection.rulesAndEngine => PfTunnelView(workspace: workspace),
      NavigationSection.snapshotsAndLogs =>
        SnapshotsLogsView(workspace: workspace),
    };
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: selected
              ? MacDesktopPalette.accentBlue.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          spacing: 8,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected
                  ? MacDesktopPalette.accentSky
                  : MacDesktopPalette.textSecondary,
            ),
            Expanded(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected
                      ? MacDesktopPalette.textPrimary
                      : MacDesktopPalette.textSecondary,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
