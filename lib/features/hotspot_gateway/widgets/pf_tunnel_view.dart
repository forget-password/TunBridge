import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/hotspot_models.dart';
import '../state/hotspot_gateway_controller.dart';

class PfTunnelView extends StatelessWidget {
  const PfTunnelView({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  void _copy(BuildContext context, String label, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: MacDesktopPalette.cardAltBg,
        content: Text(
          workspace.tr.copiedToast(label),
          style: const TextStyle(
            color: MacDesktopPalette.textPrimary,
            fontSize: 12,
          ),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final hotspot = workspace.hotspot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _buildPreferencesCard(),
        _buildConfigViewer(
          context: context,
          title: s.pfRulesTitle(HotspotGatewayController.pfAnchorName),
          tag: hotspot.vpnBridgeActive
              ? s.pfTagVpn
              : (hotspot.directBypassActive ? s.pfTagBypass : s.pfTagPreview),
          code: hotspot.buildGeneratedPfAnchorRules(
            upstreamInterface: workspace.network.upstreamInterface,
          ),
        ),
        _buildConfigViewer(
          context: context,
          title: s.goEngineTitle,
          tag: hotspot.helperInstalled
              ? s.goTagInstalled
              : s.goTagNotInstalled,
          code: hotspot.buildGeneratedGoEngineSummary(
            core: workspace.network.selectedMihomo,
          ),
        ),
      ],
    );
  }

  Widget _buildPreferencesCard() {
    final AppStrings s = workspace.tr;
    final hotspot = workspace.hotspot;
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    MacSectionTitle(title: s.ipv6PolicyTitle),
                    _CompactRadioRow(
                      title: s.ipv6BlockTitle,
                      subtitle: s.ipv6BlockDesc,
                      selected: hotspot.ipv6PolicyMode ==
                          Ipv6PolicyMode.failClosedGuard,
                      onTap: () => hotspot
                          .setIpv6PolicyMode(Ipv6PolicyMode.failClosedGuard),
                    ),
                    _CompactRadioRow(
                      title: s.ipv6PassTitle,
                      subtitle: s.ipv6PassDesc,
                      selected: hotspot.ipv6PolicyMode ==
                          Ipv6PolicyMode.dualStackSocks,
                      onTap: () => hotspot
                          .setIpv6PolicyMode(Ipv6PolicyMode.dualStackSocks),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 138, color: MacDesktopPalette.border),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          s.autoResumeTitle,
                          style: const TextStyle(
                            color: MacDesktopPalette.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        CupertinoSwitch(
                          value: hotspot.autoResumeEnabled,
                          activeTrackColor: MacDesktopPalette.emerald,
                          onChanged: hotspot.setAutoResumeEnabled,
                        ),
                      ],
                    ),
                    _CompactRadioRow(
                      title: s.mode1Title,
                      subtitle: s.mode1Desc,
                      selected: hotspot.sharingControlMode ==
                          InternetSharingControlMode.deepLinkAssist,
                      onTap: () => hotspot.setSharingControlMode(
                        InternetSharingControlMode.deepLinkAssist,
                      ),
                    ),
                    _CompactRadioRow(
                      title: s.mode2Title,
                      subtitle: s.mode2Desc,
                      selected: hotspot.sharingControlMode ==
                          InternetSharingControlMode.experimentalAutoStart,
                      onTap: () => hotspot.setSharingControlMode(
                        InternetSharingControlMode.experimentalAutoStart,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConfigViewer({
    required BuildContext context,
    required String title,
    required String tag,
    required String code,
  }) {
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 10,
            children: [
              Expanded(
                child: Row(
                  spacing: 8,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: MacDesktopPalette.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    MonoTag(text: tag, color: MacDesktopPalette.emerald),
                  ],
                ),
              ),
              MacButton(
                label: workspace.tr.btnCopy,
                compact: true,
                icon: CupertinoIcons.doc_on_doc,
                onPressed: () => _copy(context, title, code),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: SelectableText(
              code,
              style: const TextStyle(
                fontFamily: MacDesktopPalette.monoFont,
                color: MacDesktopPalette.textSecondary,
                fontSize: 11.5,
                height: 1.48,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactRadioRow extends StatelessWidget {
  const _CompactRadioRow({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? MacDesktopPalette.accentBlue.withValues(alpha: 0.10)
              : MacDesktopPalette.insetBg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: selected
                ? MacDesktopPalette.accentBlue.withValues(alpha: 0.6)
                : MacDesktopPalette.border,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Icon(
              selected
                  ? CupertinoIcons.largecircle_fill_circle
                  : CupertinoIcons.circle,
              size: 14,
              color: selected
                  ? MacDesktopPalette.accentBlue
                  : MacDesktopPalette.textMuted,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: MacDesktopPalette.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
