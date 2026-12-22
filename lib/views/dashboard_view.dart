import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';
import 'widgets/approval_dialog.dart';
import 'widgets/traffic_sparkline.dart';

class DashboardView extends StatelessWidget {
  const DashboardView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  void _openApproval(BuildContext context, PrivilegedActionPlan plan) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ApprovalReviewDialog(
        plan: plan,
        onApproved: () => controller.commitApprovedPlan(plan),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Expanded(flex: 5, child: _buildGatewaySwitchCard(context)),
              Expanded(flex: 6, child: _buildThroughputCard()),
            ],
          ),
        ),
        _buildTopologyAndSelfCheckCard(),
        _buildConnectedDevicesCard(),
      ],
    );
  }

  Widget _buildGatewaySwitchCard(BuildContext context) {
    final HotspotLifecycleState state = controller.lifecycleState;
    final MihomoInstanceInfo? core = controller.selectedMihomo;
    final bool isActive = state != HotspotLifecycleState.stopped;

    final (String statusLabel, Color statusColor) = switch (state) {
      HotspotLifecycleState.stopped => ('未启用', MacDesktopPalette.textSecondary),
      HotspotLifecycleState.running => ('正在共享代理', MacDesktopPalette.emerald),
      HotspotLifecycleState.killSwitchLocked => (
          '防泄漏已锁定',
          MacDesktopPalette.crimson,
        ),
    };

    return MacCard(
      borderColor: state == HotspotLifecycleState.killSwitchLocked
          ? MacDesktopPalette.crimson.withValues(alpha: 0.55)
          : MacDesktopPalette.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 14,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 8,
            children: [
              Expanded(
                child: Row(
                  spacing: 10,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        state == HotspotLifecycleState.killSwitchLocked
                            ? CupertinoIcons.lock_shield_fill
                            : CupertinoIcons.personalhotspot,
                        color: statusColor,
                        size: 18,
                      ),
                    ),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          const Text(
                            'Wi-Fi 热点透明代理',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: MacDesktopPalette.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          StatusPill(label: statusLabel, color: statusColor),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoSwitch(
                value: isActive,
                activeTrackColor: MacDesktopPalette.emerald,
                onChanged: (_) {
                  final PrivilegedActionPlan plan = isActive
                      ? controller.buildStopApprovalPlan()
                      : controller.buildStartApprovalPlan();
                  _openApproval(context, plan);
                },
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Column(
              spacing: 7,
              children: [
                _KvRow(
                  label: '热点 SSID',
                  value: controller.hotspotSsid.isEmpty
                      ? '加载中...'
                      : controller.hotspotSsid,
                ),
                _KvRow(
                  label: '无线接口 / 网段',
                  value:
                      '${controller.hotspotBand} • ${controller.hotspotGatewayIp}/24',
                ),
                _KvRow(
                  label: '代理上游',
                  value: core != null
                      ? '${core.clientName} (127.0.0.1:${core.mixedPort})'
                      : '未检测到 Mihomo 进程',
                ),
                _KvRow(
                  label: '物理出口',
                  value: controller.upstreamInterface.isEmpty
                      ? '检测中...'
                      : '${controller.upstreamInterface} (${controller.upstreamIp})',
                ),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '宿主机 VPN 独立运行',
                style: TextStyle(
                  color: MacDesktopPalette.textMuted,
                  fontSize: 11.5,
                ),
              ),
              if (isActive)
                MacButton(
                  label: state == HotspotLifecycleState.running
                      ? '测试断流保护'
                      : '恢复代理连接',
                  compact: true,
                  icon: state == HotspotLifecycleState.running
                      ? CupertinoIcons.shield_slash
                      : CupertinoIcons.arrow_clockwise,
                  tintColor: state == HotspotLifecycleState.running
                      ? MacDesktopPalette.crimson
                      : MacDesktopPalette.emerald,
                  onPressed: controller.toggleProxyDisconnectDrill,
                )
              else
                MacButton(
                  label: '启动网关...',
                  compact: true,
                  primary: true,
                  onPressed: () => _openApproval(
                    context,
                    controller.buildStartApprovalPlan(),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThroughputCard() {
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
              const Text(
                '实时转发吞吐',
                style: TextStyle(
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
                    value: formatThroughput(controller.currentRxKbps),
                  ),
                  _SpeedReadout(
                    arrow: '↑',
                    color: MacDesktopPalette.emerald,
                    value: formatThroughput(controller.currentTxKbps),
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
              samples: controller.samples,
              height: 108,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              MonoTag(
                text: controller.rateSourceInterface.isEmpty
                    ? '采样网卡: 初始化中'
                    : '采样网卡: ${controller.rateSourceInterface} (实时内核计数)',
                color: MacDesktopPalette.textSecondary,
              ),
              MonoTag(
                text: 'DNS 映射: ${controller.mapDnsSubnet}',
                color: MacDesktopPalette.accentSky,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopologyAndSelfCheckCard() {
    final List<PipelineHopInfo> hops = controller.pipelineHops;
    final List<ProtocolCheckItem> checks = controller.protocolChecks;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          MacSectionTitle(
            title: '流量转发链路与协议自检',
            trailing: MonoTag(
              text: controller.pfAnchorName,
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
                Expanded(child: _CompactCheckTile(item: item)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConnectedDevicesCard() {
    final List<HotspotClientLease> clients = controller.connectedClients;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          MacSectionTitle(
            title: '接入设备 (${clients.length})',
            trailing: const MonoTag(
              text: 'DHCP 租约监听: /var/db/dhcpd_leases',
              color: MacDesktopPalette.textMuted,
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 30,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: MacDesktopPalette.border),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Expanded(flex: 3, child: _TableHead('设备名称')),
                      Expanded(flex: 2, child: _TableHead('分配 IP')),
                      Expanded(flex: 3, child: _TableHead('MAC 地址')),
                      Expanded(flex: 2, child: _TableHead('活跃会话')),
                      Expanded(flex: 2, child: _TableHead('实时速率')),
                    ],
                  ),
                ),
                if (clients.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        '当前暂无热点客户端接入',
                        style: TextStyle(
                          color: MacDesktopPalette.textMuted,
                          fontSize: 12,
                        ),
                      ),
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

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      spacing: 8,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: MacDesktopPalette.textSecondary,
            fontSize: 11.5,
          ),
        ),
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: MacDesktopPalette.monoFont,
              fontFeatures: MacDesktopPalette.tabularNums,
              color: MacDesktopPalette.textPrimary,
              fontSize: 11.5,
            ),
          ),
        ),
      ],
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
  const _CompactCheckTile({required this.item});

  final ProtocolCheckItem item;

  @override
  Widget build(BuildContext context) {
    final (String badge, Color col) = switch (item.state) {
      ProtocolCheckState.untested => ('未检测', MacDesktopPalette.textMuted),
      ProtocolCheckState.protectedBlock => (
          '阻断保护',
          MacDesktopPalette.accentSky,
        ),
      ProtocolCheckState.passed => ('已通过', MacDesktopPalette.emerald),
      ProtocolCheckState.failed => ('异常', MacDesktopPalette.crimson),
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

class _TableHead extends StatelessWidget {
  const _TableHead(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: MacDesktopPalette.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
