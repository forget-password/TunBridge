import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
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
    final HotspotLifecycleState state = controller.lifecycleState;
    final bool wifiOn = controller.wifiHotspotActive;
    final Color dotCol = switch (state) {
      HotspotLifecycleState.stopped =>
        wifiOn ? MacDesktopPalette.emerald : MacDesktopPalette.textMuted,
      HotspotLifecycleState.running => MacDesktopPalette.accentSky,
      HotspotLifecycleState.killSwitchLocked => MacDesktopPalette.crimson,
    };
    final String stateText = switch (state) {
      HotspotLifecycleState.stopped => wifiOn ? '普通直连热点' : '网关待命',
      HotspotLifecycleState.running => '热点走 VPN',
      HotspotLifecycleState.killSwitchLocked => '防泄漏锁定',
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
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '网关',
                      style: TextStyle(
                        color: MacDesktopPalette.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.waveform_path_ecg,
                    label: '总览',
                    selected:
                        controller.currentSection == NavigationSection.overview,
                    onTap: () =>
                        controller.selectSection(NavigationSection.overview),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.arrow_branch,
                    label: '代理与网络',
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
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      '系统',
                      style: TextStyle(
                        color: MacDesktopPalette.textMuted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _SidebarItem(
                    icon: CupertinoIcons.slider_horizontal_3,
                    label: '规则与引擎',
                    selected: controller.currentSection ==
                        NavigationSection.rulesAndEngine,
                    onTap: () => controller
                        .selectSection(NavigationSection.rulesAndEngine),
                  ),
                  _SidebarItem(
                    icon: Icons.terminal_rounded,
                    label: '快照与日志',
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
              children: [
                Row(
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
                    Text(
                      stateText,
                      style: const TextStyle(
                        color: MacDesktopPalette.textPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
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
    final String title = switch (controller.currentSection) {
      NavigationSection.overview => '总览',
      NavigationSection.proxyAndNetwork => '代理与网络',
      NavigationSection.rulesAndEngine => '规则与引擎',
      NavigationSection.snapshotsAndLogs => '快照与日志',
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
                    ? 'IPv6 阻断保护'
                    : 'IPv6 双栈转发',
                color: MacDesktopPalette.accentSky,
              ),
              MacButton(
                label: '刷新诊断',
                compact: true,
                icon: CupertinoIcons.refresh,
                onPressed: controller.refreshDiagnostics,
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
            Text(
              label,
              style: TextStyle(
                color: selected
                    ? MacDesktopPalette.textPrimary
                    : MacDesktopPalette.textSecondary,
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
