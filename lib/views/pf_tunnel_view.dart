import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';

class PfTunnelView extends StatelessWidget {
  const PfTunnelView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  void _copy(BuildContext context, String label, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: MacDesktopPalette.cardAltBg,
        content: Text(
          '已复制 $label',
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _buildPreferencesCard(),
        _buildConfigViewer(
          context: context,
          title: 'PF 独立锚点规则 (${controller.pfAnchorName})',
          tag: '不修改 /etc/pf.conf',
          code: controller.generatedPfAnchorRules,
        ),
        _buildConfigViewer(
          context: context,
          title: '用户态隧道与 DNS 引擎 (hev-socks5-tunnel)',
          tag: 'SOCKS5 + mapdns',
          code: controller.generatedHevTunnelConfig,
        ),
      ],
    );
  }

  Widget _buildPreferencesCard() {
    return MacCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                const MacSectionTitle(title: 'IPv6 流量策略'),
                _CompactRadioRow(
                  title: '防泄漏阻断模式 (默认)',
                  subtitle: '拦截非链路本地 IPv6 与系统 NAT64 直连旁路',
                  selected: controller.ipv6PolicyMode ==
                      Ipv6PolicyMode.failClosedGuard,
                  onTap: () => controller
                      .setIpv6PolicyMode(Ipv6PolicyMode.failClosedGuard),
                ),
                _CompactRadioRow(
                  title: '双栈隧道转发模式',
                  subtitle: '导入客户端 IPv6 至专属隧道，经 SOCKS5 交由代理节点处理',
                  selected: controller.ipv6PolicyMode ==
                      Ipv6PolicyMode.dualStackSocks,
                  onTap: () => controller
                      .setIpv6PolicyMode(Ipv6PolicyMode.dualStackSocks),
                ),
              ],
            ),
          ),
          Container(width: 1, height: 118, color: MacDesktopPalette.border),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                const MacSectionTitle(title: '系统互联网共享联动'),
                _CompactRadioRow(
                  title: '配置预检 + 系统共享页深链',
                  subtitle: '校验主接口为 en7 后引导开启，检测到 bridge100 自动接管',
                  selected: controller.sharingControlMode ==
                      InternetSharingControlMode.deepLinkAssist,
                  onTap: () => controller.setSharingControlMode(
                    InternetSharingControlMode.deepLinkAssist,
                  ),
                ),
                _CompactRadioRow(
                  title: '辅助功能授权自动开关',
                  subtitle: '通过已授权的 macOS 辅助功能自动切换系统共享开关',
                  selected: controller.sharingControlMode ==
                      InternetSharingControlMode.accessibilityOneClick,
                  onTap: () => controller.setSharingControlMode(
                    InternetSharingControlMode.accessibilityOneClick,
                  ),
                ),
              ],
            ),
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
                label: '复制',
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
