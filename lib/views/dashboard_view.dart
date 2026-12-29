import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';
import 'widgets/traffic_sparkline.dart';

class DashboardView extends StatelessWidget {
  const DashboardView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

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
    final String? notice = await controller.toggleWifiHotspot(
      targetOn: targetOn,
    );
    if (notice != null && notice.isNotEmpty && context.mounted) {
      _showNotice(context, notice);
    }
  }

  Future<void> _onToggleVpnBridge(BuildContext context, bool targetOn) async {
    final String? err = await controller.setVpnBridgeEnabled(targetOn);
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
        if (controller.hotspotResumeBanner.isNotEmpty)
          _buildResumeBanner(context),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Expanded(flex: 6, child: _buildDualSwitchCard(context)),
              Expanded(flex: 5, child: _buildThroughputCard()),
            ],
          ),
        ),
        _buildTopologyAndSelfCheckCard(),
        _buildConnectedDevicesCard(),
      ],
    );
  }

  Widget _buildResumeBanner(BuildContext context) {
    return MacCard(
      borderColor: MacDesktopPalette.amber.withValues(alpha: 0.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          Expanded(
            child: Row(
              spacing: 8,
              children: [
                const Icon(
                  CupertinoIcons.info_circle_fill,
                  size: 16,
                  color: MacDesktopPalette.amber,
                ),
                Expanded(
                  child: Text(
                    controller.hotspotResumeBanner,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          MacButton(
            label: '去开启热点',
            compact: true,
            primary: true,
            onPressed: () => _onToggleWifiHotspot(context, true),
          ),
        ],
      ),
    );
  }

  Widget _buildDualSwitchCard(BuildContext context) {
    final bool wifiOn = controller.wifiHotspotActive;
    final HotspotLifecycleState vpnState = controller.lifecycleState;
    final bool vpnOn = controller.vpnBridgeActive;
    final MihomoInstanceInfo? core = controller.selectedMihomo;
    final HotspotRuntimeInfo? rt = controller.hotspotRuntime;

    final (String wifiLabel, Color wifiColor) = wifiOn
        ? (
            vpnOn
                ? '运行中 (已走 VPN)'
                : (controller.directBypassActive
                    ? '运行中 (跳过宿主机 VPN 直连)'
                    : '运行中 (普通直连热点)'),
            MacDesktopPalette.emerald,
          )
        : ('未开启', MacDesktopPalette.textSecondary);

    final (String vpnLabel, Color vpnColor) = switch (vpnState) {
      HotspotLifecycleState.stopped => (
          controller.helperInstalled
              ? (controller.directBypassActive
                  ? '未开启 (内核直连绕过 TUN 中)'
                  : '未开启 (空闲 0 进程)')
              : '未安装授权服务',
          MacDesktopPalette.textSecondary,
        ),
      HotspotLifecycleState.running => (
          '透明代理中 (${controller.dedicatedUtunName})',
          MacDesktopPalette.accentSky,
        ),
      HotspotLifecycleState.killSwitchLocked => (
          '防泄漏阻断锁定',
          MacDesktopPalette.crimson,
        ),
    };

    return MacCard(
      borderColor: vpnState == HotspotLifecycleState.killSwitchLocked
          ? MacDesktopPalette.crimson.withValues(alpha: 0.55)
          : MacDesktopPalette.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 12,
        children: [
          // Switch 1: Plain Wi-Fi Hotspot
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: MacDesktopPalette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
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
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: wifiColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Icon(
                              CupertinoIcons.personalhotspot,
                              color: wifiColor,
                              size: 16,
                            ),
                          ),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                const Text(
                                  '1. Wi-Fi 热点（普通直连）',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: MacDesktopPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                StatusPill(label: wifiLabel, color: wifiColor),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: wifiOn,
                      activeTrackColor: MacDesktopPalette.emerald,
                      onChanged: (val) => _onToggleWifiHotspot(context, val),
                    ),
                  ],
                ),
                if (rt != null && rt.blockerReason.isNotEmpty)
                  Text(
                    rt.blockerReason,
                    style: const TextStyle(
                      color: MacDesktopPalette.crimson,
                      fontSize: 11,
                    ),
                  )
                else if (rt != null && rt.advisoryNote.isNotEmpty)
                  Text(
                    rt.advisoryNote,
                    style: const TextStyle(
                      color: MacDesktopPalette.amber,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),

          // Switch 2: Hotspot VPN Forwarding (Go On-Demand Helper)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: MacDesktopPalette.insetBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: vpnState == HotspotLifecycleState.killSwitchLocked
                    ? MacDesktopPalette.crimson.withValues(alpha: 0.6)
                    : MacDesktopPalette.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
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
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: vpnColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Icon(
                              vpnState == HotspotLifecycleState.killSwitchLocked
                                  ? CupertinoIcons.lock_shield_fill
                                  : CupertinoIcons.shield_lefthalf_fill,
                              color: vpnColor,
                              size: 16,
                            ),
                          ),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                const Text(
                                  '2. 热点走 VPN（内存态无痕转发）',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: MacDesktopPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                StatusPill(label: vpnLabel, color: vpnColor),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    CupertinoSwitch(
                      value: vpnOn,
                      activeTrackColor: MacDesktopPalette.accentBlue,
                      onChanged: controller.isBusyHelperAction
                          ? null
                          : (val) => _onToggleVpnBridge(context, val),
                    ),
                  ],
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      core != null
                          ? '代理核心: ${core.clientName} (127.0.0.1:${core.mixedPort})'
                          : '未检测到 Mihomo / Clash 进程',
                      style: const TextStyle(
                        fontFamily: MacDesktopPalette.monoFont,
                        color: MacDesktopPalette.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    if (!controller.helperInstalled)
                      MacButton(
                        label: controller.isBusyHelperAction
                            ? '安装中...'
                            : '安装按需授权服务',
                        compact: true,
                        primary: true,
                        onPressed: controller.isBusyHelperAction
                            ? null
                            : controller.installPrivilegedHelper,
                      )
                    else
                      MacButton(
                        label: '卸载服务',
                        compact: true,
                        onPressed: controller.isBusyHelperAction
                            ? null
                            : controller.uninstallPrivilegedHelper,
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Summary & quick actions
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              InkWell(
                onTap: controller.runHostVpnSelfCheck,
                borderRadius: BorderRadius.circular(5),
                child: Text(
                  controller.hostVpnHealth != null
                      ? (controller.hostVpnHealth!.healthy
                          ? '本机 VPN 正常 (${controller.hostVpnHealth!.rttMs} ms)'
                          : '本机 VPN 异常 (点击重检)')
                      : '点击自检本机 VPN',
                  style: TextStyle(
                    color: controller.hostVpnHealth?.healthy == true
                        ? MacDesktopPalette.emerald
                        : MacDesktopPalette.textMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    '出口: ${controller.upstreamInterface.isEmpty ? "—" : controller.upstreamInterface} • ${controller.hotspotBridgeInterface}',
                    style: const TextStyle(
                      fontFamily: MacDesktopPalette.monoFont,
                      color: MacDesktopPalette.textMuted,
                      fontSize: 11,
                    ),
                  ),
                  MacButton(
                    label: '系统共享设置',
                    compact: true,
                    onPressed: controller.openSystemSharingPane,
                  ),
                ],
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
              height: 118,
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
                      Expanded(flex: 2, child: _TableHead('状态')),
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
                  )
                else
                  for (final HotspotClientLease c in clients)
                    Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: const BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: MacDesktopPalette.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              c.hostname,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: MacDesktopPalette.textPrimary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              c.ipAddress,
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              c.macAddress,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              '${c.activeSessions}',
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textSecondary,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              c.rateLabel,
                              style: const TextStyle(
                                color: MacDesktopPalette.emerald,
                                fontSize: 11.5,
                              ),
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
      ProtocolCheckState.untested => ('待启用', MacDesktopPalette.textMuted),
      ProtocolCheckState.protectedBlock => (
          '阻断保护',
          MacDesktopPalette.accentSky,
        ),
      ProtocolCheckState.passed => ('已接管', MacDesktopPalette.emerald),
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
