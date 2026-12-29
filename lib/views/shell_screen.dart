import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_strings.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';
import 'dashboard_view.dart';
import 'diagnostics_view.dart';
import 'pf_tunnel_view.dart';
import 'snapshots_logs_view.dart';

class TunBridgeShellScreen extends StatelessWidget {
  const TunBridgeShellScreen({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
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
    final AppStrings s = controller.tr;
    final HotspotLifecycleState state = controller.lifecycleState;
    final bool wifiOn = controller.wifiHotspotActive;
    final Color dotCol = switch (state) {
      HotspotLifecycleState.stopped =>
        wifiOn ? MacDesktopPalette.emerald : MacDesktopPalette.textMuted,
      HotspotLifecycleState.running => MacDesktopPalette.accentSky,
      HotspotLifecycleState.killSwitchLocked => MacDesktopPalette.crimson,
    };
    final String stateText = switch (state) {
      HotspotLifecycleState.stopped => wifiOn
          ? (controller.directBypassActive
              ? s.stateDirectBypass
              : s.statePlainHotspot)
          : s.stateStandby,
      HotspotLifecycleState.running => s.stateHotspotVpn,
      HotspotLifecycleState.killSwitchLocked => s.stateKillSwitch,
    };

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
                        controller.currentSection == NavigationSection.overview,
                    onTap: () =>
                        controller.selectSection(NavigationSection.overview),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.arrow_branch,
                    label: s.navProxyAndNetwork,
                    selected: controller.currentSection ==
                        NavigationSection.proxyAndNetwork,
                    onTap: () => controller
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
                    icon: CupertinoIcons.slider_horizontal_3,
                    label: s.navRulesAndEngine,
                    selected: controller.currentSection ==
                        NavigationSection.rulesAndEngine,
                    onTap: () => controller
                        .selectSection(NavigationSection.rulesAndEngine),
                  ),
                  _SidebarItem(
                    icon: Icons.terminal_rounded,
                    label: s.navSnapshotsAndLogs,
                    selected: controller.currentSection ==
                        NavigationSection.snapshotsAndLogs,
                    onTap: () => controller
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
                  controller.selectedMihomo != null
                      ? ':${controller.selectedMihomo!.mixedPort}'
                      : '—',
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
    final AppStrings s = controller.tr;
    final String title = switch (controller.currentSection) {
      NavigationSection.overview => s.navOverview,
      NavigationSection.proxyAndNetwork => s.navProxyAndNetwork,
      NavigationSection.rulesAndEngine => s.navRulesAndEngine,
      NavigationSection.snapshotsAndLogs => s.navSnapshotsAndLogs,
    };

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
              if (controller.selectedMihomo != null)
                MonoTag(
                  text:
                      '${controller.selectedMihomo!.clientName} • 127.0.0.1:${controller.selectedMihomo!.mixedPort}',
                  color: controller.selectedMihomo!.isProcessRunning
                      ? MacDesktopPalette.emerald
                      : MacDesktopPalette.amber,
                ),
              MonoTag(
                text: controller.ipv6PolicyMode == Ipv6PolicyMode.failClosedGuard
                    ? s.tagIpv6Blocked
                    : s.tagIpv6Allowed,
                color: MacDesktopPalette.accentSky,
              ),
              MacButton(
                label: s.btnSwitchLang,
                compact: true,
                icon: CupertinoIcons.globe,
                onPressed: controller.toggleLanguage,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveSection() {
    return switch (controller.currentSection) {
      NavigationSection.overview => DashboardView(controller: controller),
      NavigationSection.proxyAndNetwork =>
        DiagnosticsView(controller: controller),
      NavigationSection.rulesAndEngine => PfTunnelView(controller: controller),
      NavigationSection.snapshotsAndLogs =>
        SnapshotsLogsView(controller: controller),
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
