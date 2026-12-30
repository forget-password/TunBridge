class VerificationCheckItem {
  const VerificationCheckItem({
    required this.name,
    required this.passed,
    required this.detail,
  });

  final String name;
  final bool passed;
  final String detail;

  factory VerificationCheckItem.fromMap(Map<Object?, Object?> raw) {
    return VerificationCheckItem(
      name: raw['name'] as String,
      passed: raw['passed'] as bool,
      detail: raw['detail'] as String,
    );
  }
}

class BaselineVerificationReport {
  const BaselineVerificationReport({
    required this.passed,
    required this.snapshotId,
    required this.summary,
    required this.checks,
  });

  final bool passed;
  final String snapshotId;
  final String summary;
  final List<VerificationCheckItem> checks;

  factory BaselineVerificationReport.fromMap(Map<Object?, Object?> raw) {
    final List<Object?> checks = raw['checks'] as List<Object?>;
    return BaselineVerificationReport(
      passed: raw['passed'] as bool,
      snapshotId: raw['snapshotId'] as String,
      summary: raw['summary'] as String,
      checks: checks
          .map((e) => VerificationCheckItem.fromMap(e as Map<Object?, Object?>))
          .toList(growable: false),
    );
  }
}

class SystemSnapshotRecord {
  const SystemSnapshotRecord({
    required this.snapshotId,
    required this.timestamp,
    required this.reason,
    required this.pfSummary,
    required this.routeSummary,
    required this.restoredCleanly,
  });

  final String snapshotId;
  final String timestamp;
  final String reason;
  final String pfSummary;
  final String routeSummary;
  final bool restoredCleanly;

  factory SystemSnapshotRecord.fromMap(Map<Object?, Object?> raw) {
    return SystemSnapshotRecord(
      snapshotId: raw['snapshotId'] as String,
      timestamp: raw['timestamp'] as String,
      reason: raw['reason'] as String,
      pfSummary: raw['pfSummary'] as String,
      routeSummary: raw['routeSummary'] as String,
      restoredCleanly: raw['restoredCleanly'] as bool,
    );
  }
}

class DiagnosticRiskItem {
  const DiagnosticRiskItem({
    required this.code,
    required this.title,
    required this.currentState,
    required this.protectionRule,
    required this.isWarning,
  });

  final String code;
  final String title;
  final String currentState;
  final String protectionRule;
  final bool isWarning;
}

class ConfigDiffItem {
  const ConfigDiffItem({
    required this.target,
    required this.beforeValue,
    required this.afterValue,
  });

  final String target;
  final String beforeValue;
  final String afterValue;
}

class PrivilegedCommandItem {
  const PrivilegedCommandItem({
    required this.id,
    required this.tag,
    required this.summary,
    required this.commandLine,
  });

  final String id;
  final String tag;
  final String summary;
  final String commandLine;
}

class PrivilegedActionPlan {
  const PrivilegedActionPlan({
    required this.planId,
    required this.isStartAction,
    required this.title,
    required this.subtitle,
    required this.blockedReason,
    required this.diffs,
    required this.commands,
  });

  final String planId;
  final bool isStartAction;
  final String title;
  final String subtitle;
  final String blockedReason;
  final List<ConfigDiffItem> diffs;
  final List<PrivilegedCommandItem> commands;
}
