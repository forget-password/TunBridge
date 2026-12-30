import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_strings.dart';
import '../models/architecture_models.dart';
import '../state/tun_bridge_controller.dart';
import '../theme/macos_theme.dart';

class SnapshotsLogsView extends StatelessWidget {
  const SnapshotsLogsView({
    super.key,
    required this.controller,
  });

  final TunBridgeController controller;

  static const List<String> _filters = [
    'ALL',
    'AUDIT',
    'GUARD',
    'PF',
    'ADB',
    'CORE',
  ];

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
    final AppStrings s = controller.tr;
    final BaselineVerificationReport? verify = controller.latestVerification;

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
              Text(
                s.snapshotsTitle,
                style: const TextStyle(
                  color: MacDesktopPalette.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  MacButton(
                    label: s.btnSaveSnapshot,
                    compact: true,
                    icon: CupertinoIcons.camera,
                    onPressed: controller.captureManualSnapshot,
                  ),
                  MacButton(
                    label: s.btnVerifyBaseline,
                    compact: true,
                    primary: true,
                    icon: CupertinoIcons.checkmark_shield,
                    onPressed: controller.verifyBaselineRestoration,
                  ),
                ],
              ),
            ],
          ),
          if (verify != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: (verify.passed
                        ? MacDesktopPalette.emerald
                        : MacDesktopPalette.crimson)
                    .withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: (verify.passed
                          ? MacDesktopPalette.emerald
                          : MacDesktopPalette.crimson)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    verify.summary,
                    style: const TextStyle(
                      color: MacDesktopPalette.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final VerificationCheckItem c in verify.checks)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            Icon(
                              c.passed
                                  ? CupertinoIcons.checkmark_circle_fill
                                  : CupertinoIcons.xmark_circle_fill,
                              size: 13,
                              color: c.passed
                                  ? MacDesktopPalette.emerald
                                  : MacDesktopPalette.crimson,
                            ),
                            Text(
                              '${c.name}: ${c.detail}',
                              style: const TextStyle(
                                fontFamily: MacDesktopPalette.monoFont,
                                color: MacDesktopPalette.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ],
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
                            label: snap.restoredCleanly
                                ? s.snapClean
                                : s.snapActive,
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
    final AppStrings s = controller.tr;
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
              Text(
                s.logsTitle,
                style: const TextStyle(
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
