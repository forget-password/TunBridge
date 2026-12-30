import 'package:flutter/foundation.dart';

enum LogSeverity {
  info,
  warning,
  critical,
  audit,
}

class DiagnosticLogEntry {
  const DiagnosticLogEntry({
    required this.timestamp,
    required this.subsystem,
    required this.severity,
    required this.message,
  });

  final String timestamp;
  final String subsystem;
  final LogSeverity severity;
  final String message;
}

class DiagnosticLogStore extends ChangeNotifier {
  static const int maxEntries = 200;

  final List<DiagnosticLogEntry> _entries = <DiagnosticLogEntry>[];
  String _filterSubsystem = 'ALL';

  String get filterSubsystem => _filterSubsystem;
  List<DiagnosticLogEntry> get entries => List.unmodifiable(_entries);

  List<DiagnosticLogEntry> get filteredEntries {
    if (_filterSubsystem == 'ALL') {
      return List.unmodifiable(_entries);
    }
    return _entries
        .where((entry) => entry.subsystem == _filterSubsystem)
        .toList(growable: false);
  }

  void setFilter(String subsystem) {
    if (_filterSubsystem == subsystem) return;
    _filterSubsystem = subsystem;
    notifyListeners();
  }

  void append({
    String? timestamp,
    required String subsystem,
    required LogSeverity severity,
    required String message,
  }) {
    _entries.insert(
      0,
      DiagnosticLogEntry(
        timestamp: timestamp ?? formatNowTimestamp(),
        subsystem: subsystem,
        severity: severity,
        message: message,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    notifyListeners();
  }

  static String formatNowTimestamp() {
    final DateTime now = DateTime.now();
    final String h = now.hour.toString().padLeft(2, '0');
    final String m = now.minute.toString().padLeft(2, '0');
    final String s = now.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}
