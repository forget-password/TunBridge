import 'package:material_ui/material_ui.dart';
import '../../../app/gateway_workspace_controller.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/macos_theme.dart';
import '../models/network_models.dart';

class ConnectedDevicesCard extends StatelessWidget {
  const ConnectedDevicesCard({
    super.key,
    required this.workspace,
  });

  final GatewayWorkspaceController workspace;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = workspace.tr;
    final List<HotspotClientLease> clients = workspace.network.connectedClients;

    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          MacSectionTitle(
            title: s.connectedDevicesTitle(clients.length),
            trailing: MonoTag(
              text: s.dhcpLeaseTag,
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
                  child: Row(
                    children: [
                      Expanded(flex: 3, child: _TableHead(s.colDeviceName)),
                      Expanded(flex: 2, child: _TableHead(s.colAssignedIp)),
                      Expanded(flex: 3, child: _TableHead(s.colMacAddress)),
                      Expanded(flex: 2, child: _TableHead(s.colActiveSessions)),
                      Expanded(flex: 2, child: _TableHead(s.colStatus)),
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
