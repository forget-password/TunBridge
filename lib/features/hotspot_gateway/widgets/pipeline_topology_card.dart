import 'package:cupertino_ui/cupertino_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/hotspot_models.dart';
import '../state/hotspot_gateway_controller.dart';

class PipelineTopologyCard extends StatelessWidget {
  const PipelineTopologyCard({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final List<PipelineHopInfo> hops = workspace.hotspot.buildPipelineHops(
      core: workspace.network.selectedMihomo,
      upstreamInterface: workspace.network.upstreamInterface,
      upstreamIp: workspace.network.upstreamIp,
    );
    final List<ProtocolCheckItem> checks =
        workspace.hotspot.buildProtocolChecks(
      core: workspace.network.selectedMihomo,
    );

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          MacSectionTitle(
            title: s.topologyTitle,
            trailing: const MonoTag(
              text: HotspotGatewayController.pfAnchorName,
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
