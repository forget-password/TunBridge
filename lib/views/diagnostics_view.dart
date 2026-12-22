import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';

class DiagnosticsView extends StatelessWidget {
  const DiagnosticsView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _buildProxyCoresCard(),
        _buildInterfaceTableCard(),
        _buildRiskAuditCard(),
      ],
    );
  }

  Widget _buildProxyCoresCard() {
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const MacSectionTitle(
            title: '代理上游核心 (SOCKS5 Mixed-Port)',
            trailing: MonoTag(
              text: '自动探测',
              color: MacDesktopPalette.emerald,
            ),
          ),
          Row(
            spacing: 12,
            children: [
              for (final MihomoInstanceInfo core in controller.mihomoInstances)
                Expanded(
                  child: _CoreSelectorTile(
                    instance: core,
                    selected: core.id == controller.selectedMihomo?.id,
                    onTap: () => controller.selectMihomoInstance(core.id),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInterfaceTableCard() {
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const MacSectionTitle(
            title: '网络接口拓扑',
            trailing: MonoTag(text: '动态识别 • 不依赖固定序号'),
          ),
          Container(
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Column(
              children: [
                Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: MacDesktopPalette.border),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Expanded(flex: 2, child: _HeaderCell('接口')),
                      Expanded(flex: 2, child: _HeaderCell('角色')),
                      Expanded(flex: 3, child: _HeaderCell('IPv4 / IPv6')),
                      Expanded(flex: 1, child: _HeaderCell('MTU')),
                      Expanded(flex: 4, child: _HeaderCell('状态说明')),
                    ],
                  ),
                ),
                for (int i = 0; i < controller.interfaces.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: i < controller.interfaces.length - 1
                          ? const Border(
                              bottom:
                                  BorderSide(color: MacDesktopPalette.border),
                            )
                          : null,
                    ),
                    child: _InterfaceRow(iface: controller.interfaces[i]),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRiskAuditCard() {
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const MacSectionTitle(title: '系统路由与 DNS 冲突防护'),
          for (final DiagnosticRiskItem risk in controller.riskFindings)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: MacDesktopPalette.insetBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: MacDesktopPalette.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  MonoTag(
                    text: risk.code,
                    color: risk.isWarning
                        ? MacDesktopPalette.amber
                        : MacDesktopPalette.accentSky,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          risk.title,
                          style: const TextStyle(
                            color: MacDesktopPalette.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '检测状态: ${risk.currentState}',
                          style: const TextStyle(
                            fontFamily: MacDesktopPalette.monoFont,
                            color: MacDesktopPalette.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          '防护策略: ${risk.protectionRule}',
                          style: const TextStyle(
                            color: MacDesktopPalette.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CoreSelectorTile extends StatelessWidget {
  const _CoreSelectorTile({
    required this.instance,
    required this.selected,
    required this.onTap,
  });

  final MihomoInstanceInfo instance;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? MacDesktopPalette.accentBlue.withValues(alpha: 0.10)
              : MacDesktopPalette.insetBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? MacDesktopPalette.accentBlue.withValues(alpha: 0.65)
                : MacDesktopPalette.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 7,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 8,
              children: [
                Expanded(
                  child: Row(
                    spacing: 7,
                    children: [
                      Icon(
                        selected
                            ? CupertinoIcons.checkmark_circle_fill
                            : CupertinoIcons.circle,
                        size: 15,
                        color: selected
                            ? MacDesktopPalette.accentBlue
                            : MacDesktopPalette.textMuted,
                      ),
                      Flexible(
                        child: Text(
                          instance.clientName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: MacDesktopPalette.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: instance.isProcessRunning ? '在线' : '未运行',
                  color: instance.isProcessRunning
                      ? MacDesktopPalette.emerald
                      : MacDesktopPalette.textMuted,
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                MonoTag(
                  text: '127.0.0.1:${instance.mixedPort}',
                  color: MacDesktopPalette.emerald,
                ),
                MonoTag(
                  text: '${instance.tunDevice} (${instance.tunStack})',
                  color: MacDesktopPalette.textSecondary,
                ),
                if (instance.strictRoute)
                  const MonoTag(
                    text: 'strict-route',
                    color: MacDesktopPalette.amber,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InterfaceRow extends StatelessWidget {
  const _InterfaceRow({required this.iface});

  final NetworkInterfaceInfo iface;

  @override
  Widget build(BuildContext context) {
    final Color nameColor = switch (iface.role) {
      InterfaceRole.upstreamPhysical => MacDesktopPalette.accentSky,
      InterfaceRole.dedicatedUtunH => MacDesktopPalette.accentBlue,
      InterfaceRole.mihomoUtun => MacDesktopPalette.emerald,
      InterfaceRole.hotspotBridge => MacDesktopPalette.amber,
      InterfaceRole.wifiRadio => MacDesktopPalette.textPrimary,
      InterfaceRole.systemUtun => MacDesktopPalette.textMuted,
    };

    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Row(
            spacing: 6,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: iface.isActive
                      ? MacDesktopPalette.emerald
                      : MacDesktopPalette.textMuted,
                  shape: BoxShape.circle,
                ),
              ),
              Flexible(
                child: Text(
                  iface.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: MacDesktopPalette.monoFont,
                    color: nameColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: Text(
            iface.displayRole,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: MacDesktopPalette.textPrimary,
              fontSize: 12,
            ),
          ),
        ),
        Expanded(
          flex: 3,
          child: Text(
            '${iface.ipv4}  •  ${iface.ipv6}',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textSecondary,
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          flex: 1,
          child: Text(
            '${iface.mtu}',
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              color: MacDesktopPalette.textMuted,
              fontSize: 11,
            ),
          ),
        ),
        Expanded(
          flex: 4,
          child: Text(
            iface.summary,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: MacDesktopPalette.textSecondary,
              fontSize: 11.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: MacDesktopPalette.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
