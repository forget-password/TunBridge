import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../../traffic_control/models/traffic_control_models.dart';
import '../../traffic_control/widgets/client_policy_dialog.dart';
import '../models/network_models.dart';
import 'traffic_sparkline.dart';

class ConnectedDevicesCard extends StatelessWidget {
  const ConnectedDevicesCard({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  void _openPolicyDialog(BuildContext context, HotspotClientLease lease) {
    final ClientPolicyRule initial =
        workspace.traffic.policyForIp(lease.ipAddress) ??
            ClientPolicyRule(
              ip: lease.ipAddress,
              mac: lease.macAddress,
              name: lease.hostname,
            );
    showDialog<void>(
      context: context,
      builder: (_) => ClientPolicyDialog(
        strings: workspace.tr,
        initialPolicy: initial,
        ipEditable: false,
        onSave: workspace.traffic.upsertClientPolicy,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final List<HotspotClientLease> clients = workspace.network.connectedClients;

    return MacCard(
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
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Text(
                    s.connectedDevicesTitle(clients.length),
                    style: const TextStyle(
                      color: MacDesktopPalette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                  MonoTag(
                    text: s.dhcpLeaseTag,
                    color: MacDesktopPalette.textMuted,
                  ),
                ],
              ),
              MacButton(
                label: workspace.network.isRefreshingClients
                    ? s.btnRefreshingDevices
                    : s.btnRefreshDevices,
                compact: true,
                icon: CupertinoIcons.refresh,
                onPressed: workspace.network.isRefreshingClients
                    ? null
                    : () => workspace.network.refreshConnectedClients(),
              ),
            ],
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
                  child: Row(
                    children: [
                      Expanded(flex: 3, child: _TableHead(s.colDeviceName)),
                      Expanded(flex: 2, child: _TableHead(s.colAssignedIp)),
                      Expanded(flex: 3, child: _TableHead(s.colMacAddress)),
                      Expanded(flex: 2, child: _TableHead(s.colActiveSessions)),
                      Expanded(flex: 3, child: _TableHead(s.colStatus)),
                      Expanded(flex: 2, child: _TableHead(s.colAccessSwitch)),
                    ],
                  ),
                ),
                if (clients.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        s.noDevicesHint,
                        style: const TextStyle(
                          color: MacDesktopPalette.textMuted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  for (final HotspotClientLease c in clients)
                    _buildClientRow(context, s, c),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClientRow(
    BuildContext context,
    AppStrings s,
    HotspotClientLease c,
  ) {
    final ClientPolicyRule? policy = workspace.traffic.policyForIp(c.ipAddress);
    final ClientLiveMetric? metric =
        workspace.traffic.metricForClientIp(c.ipAddress);
    final bool blocked = policy?.blocked ?? false;
    final int sessions = metric?.activeSessions ?? c.activeSessions;

    String statusText = c.rateLabel;
    Color statusColor = MacDesktopPalette.emerald;
    if (blocked) {
      statusText = s.deviceBlocked;
      statusColor = MacDesktopPalette.crimson;
    } else if (metric != null && (metric.rxKbps > 0.2 || metric.txKbps > 0.2)) {
      statusText = '↓${formatThroughput(metric.rxKbps)}';
    } else if (policy != null && policy.routingMode != ClientRoutingMode.follow) {
      statusText = policy.routingMode == ClientRoutingMode.vpn
          ? s.routeForceVpn
          : s.routeForceDirect;
      statusColor = MacDesktopPalette.accentSky;
    } else if (policy != null && policy.hasRateLimit) {
      statusText = '限速 ${policy.rxLimitKbps} KB/s';
      statusColor = MacDesktopPalette.amber;
    }

    return Container(
      height: 36,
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
              (policy != null && policy.name.isNotEmpty)
                  ? policy.name
                  : c.hostname,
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
              '$sessions',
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
              statusText,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: statusColor,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Transform.scale(
                  scale: 0.78,
                  child: CupertinoSwitch(
                    value: !blocked,
                    activeTrackColor: MacDesktopPalette.emerald,
                    onChanged: (allowed) => workspace.traffic.setClientAllowed(
                      ip: c.ipAddress,
                      allowed: allowed,
                      name: c.hostname,
                      mac: c.macAddress,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _openPolicyDialog(context, c),
                  borderRadius: BorderRadius.circular(5),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      CupertinoIcons.slider_horizontal_3,
                      size: 14,
                      color: MacDesktopPalette.accentSky,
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
