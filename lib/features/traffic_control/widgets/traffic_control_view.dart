import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../../network_inspector/models/network_models.dart';
import '../../network_inspector/widgets/traffic_sparkline.dart';
import '../models/traffic_control_models.dart';
import 'client_policy_dialog.dart';
import 'custom_dns_card.dart';
import 'port_forward_card.dart';

class TrafficControlView extends StatelessWidget {
  const TrafficControlView({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  void _openPolicyDialog(
    BuildContext context, {
    required ClientPolicyRule initial,
    required bool ipEditable,
  }) {
    showDialog<void>(
      context: context,
      builder: (_) => ClientPolicyDialog(
        strings: workspace.tr,
        initialPolicy: initial,
        ipEditable: ipEditable,
        onSave: workspace.traffic.upsertClientPolicy,
      ),
    );
  }

  List<_MergedDeviceEntry> _mergedDevices() {
    final Map<String, _MergedDeviceEntry> byIp = <String, _MergedDeviceEntry>{};
    for (final HotspotClientLease lease in workspace.network.connectedClients) {
      byIp[lease.ipAddress] = _MergedDeviceEntry(
        ip: lease.ipAddress,
        name: lease.hostname,
        mac: lease.macAddress,
        online: true,
        policy: workspace.traffic.policyForIp(lease.ipAddress) ??
            ClientPolicyRule(
              ip: lease.ipAddress,
              name: lease.hostname,
              mac: lease.macAddress,
            ),
      );
    }
    for (final ClientPolicyRule p in workspace.traffic.clientPolicies) {
      byIp.putIfAbsent(
        p.ip,
        () => _MergedDeviceEntry(
          ip: p.ip,
          name: p.name.isEmpty ? p.ip : p.name,
          mac: p.mac,
          online: false,
          policy: p,
        ),
      );
    }
    return byIp.values.toList(growable: false);
  }

  String _formatLimit(int kbps) {
    if (kbps >= 1024) {
      return '${(kbps / 1024).toStringAsFixed(1)} MB/s';
    }
    return '$kbps KB/s';
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final List<_MergedDeviceEntry> entries = _mergedDevices();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        MacCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Text(
                    s.devicePoliciesTitle(entries.length),
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  MacButton(
                    label: s.btnAddDevicePolicy,
                    compact: true,
                    primary: true,
                    icon: CupertinoIcons.add,
                    onPressed: () => _openPolicyDialog(
                      context,
                      initial: const ClientPolicyRule(ip: '192.168.2.2'),
                      ipEditable: true,
                    ),
                  ),
                ],
              ),
              if (entries.isEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: MacDesktopPalette.insetBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: MacDesktopPalette.border),
                  ),
                  child: Text(
                    s.devicePolicyEmptyHint,
                    style: const TextStyle(
                      color: MacDesktopPalette.textMuted,
                      fontSize: 11.8,
                      height: 1.4,
                    ),
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    for (final _MergedDeviceEntry item in entries)
                      _buildDevicePolicyRow(context, s, item),
                  ],
                ),
            ],
          ),
        ),
        PortForwardCard(workspace: workspace),
        CustomDnsCard(workspace: workspace),
      ],
    );
  }

  Widget _buildDevicePolicyRow(
    BuildContext context,
    AppStrings s,
    _MergedDeviceEntry entry,
  ) {
    final ClientPolicyRule p = entry.policy;
    final ClientLiveMetric? metric =
        workspace.traffic.metricForClientIp(entry.ip);
    final String routeText = switch (p.routingMode) {
      ClientRoutingMode.follow => s.routeFollow,
      ClientRoutingMode.vpn => s.routeForceVpn,
      ClientRoutingMode.direct => s.routeForceDirect,
    };
    final Color routeColor = switch (p.routingMode) {
      ClientRoutingMode.follow => MacDesktopPalette.textSecondary,
      ClientRoutingMode.vpn => MacDesktopPalette.accentSky,
      ClientRoutingMode.direct => MacDesktopPalette.amber,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: MacDesktopPalette.insetBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: p.blocked
              ? MacDesktopPalette.crimson.withValues(alpha: 0.55)
              : MacDesktopPalette.border,
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    p.name.isNotEmpty ? p.name : entry.name,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  StatusPill(
                    label: p.blocked ? s.deviceBlocked : s.deviceAllowed,
                    color: p.blocked
                        ? MacDesktopPalette.crimson
                        : MacDesktopPalette.emerald,
                  ),
                  MonoTag(text: routeText, color: routeColor),
                  if (p.rxLimitKbps > 0 || p.txLimitKbps > 0)
                    MonoTag(
                      text:
                          '↓${p.rxLimitKbps > 0 ? _formatLimit(p.rxLimitKbps) : "∞"} / ↑${p.txLimitKbps > 0 ? _formatLimit(p.txLimitKbps) : "∞"}',
                      color: MacDesktopPalette.amber,
                    ),
                ],
              ),
              Text(
                '${entry.ip}${entry.mac.isNotEmpty ? "  •  ${entry.mac}" : ""}'
                '${metric != null ? "  •  会话 ${metric.activeSessions}  •  ↓${formatThroughput(metric.rxKbps)} / ↑${formatThroughput(metric.txKbps)}" : ""}',
                style: const TextStyle(
                  fontFamily: MacDesktopPalette.monoFont,
                  color: MacDesktopPalette.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              CupertinoSwitch(
                value: !p.blocked,
                activeTrackColor: MacDesktopPalette.emerald,
                onChanged: (allowed) => workspace.traffic.setClientAllowed(
                  ip: entry.ip,
                  allowed: allowed,
                  name: entry.name,
                  mac: entry.mac,
                ),
              ),
              MacButton(
                label: s.btnPolicyEdit,
                compact: true,
                onPressed: () => _openPolicyDialog(
                  context,
                  initial: p.name.isEmpty ? p.copyWith(name: entry.name) : p,
                  ipEditable: false,
                ),
              ),
              if (!p.isDefault)
                MacButton(
                  label: s.btnDelete,
                  compact: true,
                  tintColor: MacDesktopPalette.crimson,
                  onPressed: () => workspace.traffic.removeClientPolicy(p.ip),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MergedDeviceEntry {
  const _MergedDeviceEntry({
    required this.ip,
    required this.name,
    required this.mac,
    required this.online,
    required this.policy,
  });

  final String ip;
  final String name;
  final String mac;
  final bool online;
  final ClientPolicyRule policy;
}
