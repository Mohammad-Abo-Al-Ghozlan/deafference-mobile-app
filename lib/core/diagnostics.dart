import 'package:flutter/foundation.dart';

import 'errors.dart';

/// One local diagnostics line. Holds codes and technical detail only, never user text.
@immutable
class DiagnosticEntry {
  const DiagnosticEntry({
    required this.at,
    required this.source,
    required this.code,
    this.detail = '',
  });

  final DateTime at;
  final String source;
  final String code;
  final String detail;

  String format() {
    final time = at.toUtc().toIso8601String();
    return detail.isEmpty ? '$time [$source] $code' : '$time [$source] $code: $detail';
  }
}

/// Local diagnostics (review decision E2), the replacement for telemetry: the last
/// [capacity] errors plus facts about versions and runtime health, shown on the diagnostics
/// screen and copied on request. Nothing here is ever sent anywhere by the app.
class DiagnosticsLog extends ChangeNotifier {
  DiagnosticsLog({this.capacity = 50, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const int maxDetailChars = 240;

  final int capacity;
  final DateTime Function() _clock;
  final List<DiagnosticEntry> _entries = <DiagnosticEntry>[];
  final Map<String, String> _facts = <String, String>{};

  /// Newest first.
  List<DiagnosticEntry> get entries => List<DiagnosticEntry>.unmodifiable(_entries.reversed);

  /// Sorted by key for a stable report.
  Map<String, String> get facts {
    final keys = _facts.keys.toList()..sort();
    return <String, String>{for (final key in keys) key: _facts[key]!};
  }

  void record(String source, String code, [String detail = '']) {
    _entries.add(DiagnosticEntry(at: _clock(), source: source, code: code, detail: _clean(detail)));
    if (_entries.length > capacity) _entries.removeRange(0, _entries.length - capacity);
    notifyListeners();
  }

  void recordError(String source, Object error) {
    if (error is DfxException) {
      record(source, error.code, error.detail);
    } else {
      record(source, 'unexpected', error.toString());
    }
  }

  void setFact(String key, String value) {
    if (_facts[key] == value) return;
    _facts[key] = value;
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  /// Plain-text report for the copy button: facts, then errors newest first.
  String report() {
    final buffer = StringBuffer('Deafference diagnostics\n');
    for (final fact in facts.entries) {
      buffer.writeln('${fact.key}: ${fact.value}');
    }
    buffer.writeln('errors (${_entries.length}, newest first):');
    for (final entry in entries) {
      buffer.writeln('  ${entry.format()}');
    }
    return buffer.toString();
  }

  static String _clean(String detail) {
    final flat = detail.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= maxDetailChars ? flat : '${flat.substring(0, maxDetailChars)}...';
  }
}
