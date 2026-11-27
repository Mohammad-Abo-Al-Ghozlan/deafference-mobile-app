import 'dart:io';

import 'package:deafference_mobile/core/config.dart';
import 'package:deafference_mobile/core/diagnostics.dart';
import 'package:deafference_mobile/core/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AppConfig.appVersion matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(AppConfig.appVersion, version);
  });

  test('the API base must be a bare https origin', () {
    expect(AppConfig.parseApiBase(''), isNull);
    expect(AppConfig.parseApiBase('http://deafference.example'), isNull);
    expect(AppConfig.parseApiBase('https://user:pass@deafference.example'), isNull);
    expect(AppConfig.parseApiBase('https://deafference.example/api'), isNull);
    expect(AppConfig.parseApiBase('https://deafference.example?x=1'), isNull);
    expect(AppConfig.parseApiBase('https://deafference.example/').toString(), 'https://deafference.example');
    expect(AppConfig.parseApiBase(' https://deafference.example:8443 ').toString(), 'https://deafference.example:8443');
  });

  group('diagnostics', () {
    test('keeps the last 50 entries, newest first', () {
      final log = DiagnosticsLog();
      for (var i = 0; i < 60; i += 1) {
        log.record('test', 'code_$i');
      }
      expect(log.entries.length, 50);
      expect(log.entries.first.code, 'code_59');
      expect(log.entries.last.code, 'code_10');
    });

    test('details are flattened and capped', () {
      final log = DiagnosticsLog()..record('test', 'long', 'line one\nline two ${'x' * 400}');
      final detail = log.entries.single.detail;
      expect(detail, isNot(contains('\n')));
      expect(detail.length, DiagnosticsLog.maxDetailChars + 3);
    });

    test('named errors record their code', () {
      final log = DiagnosticsLog()..recordError('sync', const StorageFullException('no space'));
      expect(log.entries.single.code, 'storage_full');
    });

    test('the report lists facts then errors', () {
      final log = DiagnosticsLog(clock: () => DateTime.utc(2026, 11, 26, 9, 30))
        ..setFact('app.version', '0.1.0+1')
        ..record('player', 'restart', 'heartbeat');
      final report = log.report();
      expect(report, contains('app.version: 0.1.0+1'));
      expect(report, contains('2026-11-26T09:30:00.000Z [player] restart: heartbeat'));
    });
  });
}
