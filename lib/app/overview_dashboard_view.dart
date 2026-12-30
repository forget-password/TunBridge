import 'package:material_ui/material_ui.dart';
import '../core/theme/macos_theme.dart';
import '../features/adb_wireless/widgets/adb_wireless_card.dart';
import '../features/hotspot_gateway/widgets/dual_switch_card.dart';
import '../features/hotspot_gateway/widgets/pipeline_topology_card.dart';
import '../features/network_inspector/widgets/connected_devices_card.dart';
import '../features/network_inspector/widgets/throughput_card.dart';
import 'gateway_workspace_controller.dart';

class OverviewDashboardView extends StatelessWidget {
  const OverviewDashboardView({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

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
    final String? notice = await workspace.toggleWifiHotspot(
      targetOn: targetOn,
    );
    if (notice != null && notice.isNotEmpty && context.mounted) {
      _showNotice(context, notice);
    }
  }

  Future<void> _onToggleVpnBridge(BuildContext context, bool targetOn) async {
    final String? err = await workspace.setVpnBridgeEnabled(targetOn);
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
        if (workspace.hotspot.hotspotResumeBanner.isNotEmpty)
          HotspotResumeBanner(
            workspace: workspace,
            onToggleHotspot: (on) => _onToggleWifiHotspot(context, on),
          ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Expanded(
                flex: 6,
                child: DualSwitchCard(
                  workspace: workspace,
                  onToggleHotspot: (on) => _onToggleWifiHotspot(context, on),
                  onToggleVpnBridge: (on) => _onToggleVpnBridge(context, on),
                ),
              ),
              Expanded(
                flex: 5,
                child: ThroughputCard(workspace: workspace),
              ),
            ],
          ),
        ),
        PipelineTopologyCard(workspace: workspace),
        AdbWirelessCard(
          workspace: workspace,
          onShowNotice: (msg) => _showNotice(context, msg),
        ),
        ConnectedDevicesCard(workspace: workspace),
      ],
    );
  }
}
