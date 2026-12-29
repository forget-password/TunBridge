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
          title: 'PF 内存子锚点规则 (${controller.pfAnchorName})',
          tag: controller.vpnBridgeActive
              ? '已加载 VPN 转发规则'
              : (controller.directBypassActive
                  ? '已加载直连绕过 TUN 规则'
                  : '预览 (0 磁盘修改)'),
          code: controller.generatedPfAnchorRules,
        ),
        _buildConfigViewer(
          context: context,
          title: 'Go 按需唤醒引擎 (tunbridge-helper)',
          tag: controller.helperInstalled ? '按需唤醒 (空闲 0 进程)' : '未安装授权服务',
          code: controller.generatedGoEngineSummary,
        ),
      ],
    );
  }

  Widget _buildPreferencesCard() {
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
                      title: 'IPv6 放行模式',
                      subtitle: '保留本地链路 IPv6，不强制阻断热点 IPv6 流量',
                      selected: controller.ipv6PolicyMode ==
                          Ipv6PolicyMode.dualStackSocks,
                      onTap: () => controller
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
                        const Text(
                          '下次启动自动恢复',
                          style: TextStyle(
                            color: MacDesktopPalette.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        CupertinoSwitch(
                          value: controller.autoResumeEnabled,
                          activeTrackColor: MacDesktopPalette.emerald,
                          onChanged: controller.setAutoResumeEnabled,
                        ),
                      ],
                    ),
                    _CompactRadioRow(
                      title: '方式 1：零配置改动（默认，推荐）',
                      subtitle:
                          '热点在线时全自动恢复 VPN 转发，热点未开时弹窗一键跳转系统设置。',
                          // 绝不修改 com.apple.nat.plist；
                      selected: controller.sharingControlMode ==
                          InternetSharingControlMode.deepLinkAssist,
                      onTap: () => controller.setSharingControlMode(
                        InternetSharingControlMode.deepLinkAssist,
                      ),
                    ),
                    _CompactRadioRow(
                      title: '方式 2：实验性自动拉起热点（可选）',
                      subtitle:
                          '尝试通过授权服务自动拉起互联网共享（会修改系统 nat.plist，失败自动降级跳转系统设置）。',
                      selected: controller.sharingControlMode ==
                          InternetSharingControlMode.experimentalAutoStart,
                      onTap: () => controller.setSharingControlMode(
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
