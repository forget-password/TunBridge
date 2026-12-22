import 'package:material_ui/material_ui.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';

class SnapshotsLogsView extends StatelessWidget {
  const SnapshotsLogsView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  static const List<String> _filters = ['ALL', 'AUDIT', 'GUARD', 'PF', 'CORE'];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _buildSnapshotsCard(),
        _buildConsoleCard(),
      ],
    );
  }

  Widget _buildSnapshotsCard() {
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const MacSectionTitle(
            title: '网络配置快照与基线还原记录',
            trailing: MonoTag(
              text: '变更前自动备份',
              color: MacDesktopPalette.emerald,
            ),
          ),
          for (final SystemSnapshotRecord snap in controller.snapshots)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: MacDesktopPalette.insetBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: MacDesktopPalette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Row(
                          spacing: 8,
                          children: [
                            MonoTag(
                              text: snap.snapshotId,
                              color: MacDesktopPalette.accentSky,
                            ),
                            Flexible(
                              child: Text(
                                snap.reason,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: MacDesktopPalette.textPrimary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        spacing: 8,
                        children: [
                          Text(
                            snap.timestamp,
                            style: const TextStyle(
                              fontFamily: MacDesktopPalette.monoFont,
                              color: MacDesktopPalette.textMuted,
                              fontSize: 11,
                            ),
                          ),
                          StatusPill(
                            label: snap.restoredCleanly ? '基线一致' : '会话运行中',
                            color: snap.restoredCleanly
                                ? MacDesktopPalette.emerald
                                : MacDesktopPalette.amber,
                          ),
                        ],
                      ),
                    ],
                  ),
                  Text(
                    '${snap.pfSummary}  •  ${snap.routeSummary}',
                    style: const TextStyle(
                      fontFamily: MacDesktopPalette.monoFont,
                      color: MacDesktopPalette.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConsoleCard() {
    return MacCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              const Text(
                '系统与审计日志',
                style: TextStyle(
                  color: MacDesktopPalette.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                spacing: 5,
                children: [
                  for (final String f in _filters)
                    InkWell(
                      onTap: () => controller.setLogFilter(f),
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        height: 22,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: controller.logFilterSubsystem == f
                              ? MacDesktopPalette.accentBlue
                                  .withValues(alpha: 0.18)
                              : MacDesktopPalette.insetBg,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: controller.logFilterSubsystem == f
                                ? MacDesktopPalette.accentBlue
                                : MacDesktopPalette.border,
                          ),
                        ),
                        child: Text(
                          f,
                          style: TextStyle(
                            fontFamily: MacDesktopPalette.monoFont,
                            fontSize: 10.5,
                            color: controller.logFilterSubsystem == f
                                ? MacDesktopPalette.accentSky
                                : MacDesktopPalette.textMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                for (final DiagnosticLogEntry log in controller.filteredLogs)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(
                        log.timestamp,
                        style: const TextStyle(
                          fontFamily: MacDesktopPalette.monoFont,
                          fontFeatures: MacDesktopPalette.tabularNums,
                          color: MacDesktopPalette.textMuted,
                          fontSize: 11,
                        ),
                      ),
                      MonoTag(
                        text: log.subsystem,
                        color: _levelColor(log.severity),
                      ),
                      Expanded(
                        child: Text(
                          log.message,
                          style: TextStyle(
                            color: log.severity == LogSeverity.critical
                                ? MacDesktopPalette.crimson
                                : MacDesktopPalette.textPrimary,
                            fontSize: 11.8,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _levelColor(LogSeverity severity) {
    return switch (severity) {
      LogSeverity.info => MacDesktopPalette.accentSky,
      LogSeverity.warning => MacDesktopPalette.amber,
      LogSeverity.critical => MacDesktopPalette.crimson,
      LogSeverity.audit => MacDesktopPalette.emerald,
    };
  }
}
