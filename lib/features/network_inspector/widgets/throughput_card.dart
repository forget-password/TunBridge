import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../../hotspot_gateway/state/hotspot_gateway_controller.dart';
import 'traffic_sparkline.dart';

class ThroughputCard extends StatelessWidget {
  const ThroughputCard({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final network = workspace.network;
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
                    value: formatThroughput(network.currentRxKbps),
                  ),
                  _SpeedReadout(
                    arrow: '↑',
                    color: MacDesktopPalette.emerald,
                    value: formatThroughput(network.currentTxKbps),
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
              samples: network.samples,
              height: 118,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              MonoTag(
                text: network.rateSourceInterface.isEmpty
                    ? s.rateInit
                    : s.rateSource(network.rateSourceInterface),
                color: MacDesktopPalette.textSecondary,
              ),
              MonoTag(
                text: s.dnsMapTag(HotspotGatewayController.mapDnsSubnet),
                color: MacDesktopPalette.accentSky,
              ),
            ],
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
