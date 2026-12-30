import 'package:flutter/foundation.dart';
import '../../../core/logging/diagnostic_log_store.dart';
import '../models/audit_models.dart';
import '../services/baseline_audit_client.dart';

class BaselineAuditController extends ChangeNotifier {
  BaselineAuditController({
    required this.logStore,
    this.client = const BaselineAuditClient(),
  });

  final DiagnosticLogStore logStore;
  final BaselineAuditClient client;

  final List<SystemSnapshotRecord> _snapshots = <SystemSnapshotRecord>[];
  BaselineVerificationReport? latestVerification;

  List<SystemSnapshotRecord> get snapshots => List.unmodifiable(_snapshots);

  Future<void> loadPersistedSnapshots() async {
    try {
      final List<SystemSnapshotRecord> diskList = await client.listSnapshots();
      if (diskList.isNotEmpty) {
        _snapshots
          ..clear()
          ..addAll(diskList);
        notifyListeners();
      }
    } catch (_) {}
  }

  void ensureSeedBaseline(SystemSnapshotRecord seed) {
    if (_snapshots.isEmpty) {
      _snapshots.insert(0, seed);
      notifyListeners();
    }
  }

  Future<void> captureManualSnapshot() async {
    try {
      final SystemSnapshotRecord saved = await client.captureSnapshot(
        '手动保存系统网络基线快照',
      );
      await loadPersistedSnapshots();
      logStore.append(
        timestamp: saved.timestamp,
        subsystem: 'AUDIT',
        severity: LogSeverity.audit,
        message: '基线快照已落盘: ${saved.snapshotId} (${saved.pfSummary})',
      );
      notifyListeners();
    } catch (error) {
      logStore.append(
        subsystem: 'AUDIT',
        severity: LogSeverity.warning,
        message: '保存基线快照失败: $error',
      );
      notifyListeners();
    }
  }

  Future<void> verifyBaselineRestoration() async {
    try {
      final BaselineVerificationReport report = await client.verifyBaseline();
      latestVerification = report;
      await loadPersistedSnapshots();
      logStore.append(
        subsystem: report.passed ? 'AUDIT' : 'GUARD',
        severity: report.passed ? LogSeverity.audit : LogSeverity.critical,
        message: report.summary,
      );
      notifyListeners();
    } catch (error) {
      logStore.append(
        subsystem: 'GUARD',
        severity: LogSeverity.warning,
        message: '基线恢复核验异常: $error',
      );
      notifyListeners();
    }
  }
}
