// Applies Deafference's platform settings to the Android and iOS projects that `flutter create`
// generates. Run once after creating the platform folders, and again after regenerating them:
//
//   flutter create --org com.deafference --project-name deafference_mobile --platforms android,ios .
//   dart run tool/configure_platforms.dart
//
// Idempotent: every change checks whether it is already there. Exits 1 and says what to do by hand
// when an expected anchor is missing (a newer Flutter template, for example).
//
// Android: microphone, camera and internet permissions (internet is needed for the loopback player
// server and content updates), speech and TTS service queries, cleartext only for 127.0.0.1,
// no cloud backup, minSdk 24.
// iOS: usage strings for microphone, speech recognition and camera, local networking for the
// loopback player, deployment target 16.4 (DecompressionStream in WKWebView), privacy manifest.
import 'dart:io';

final List<String> problems = <String>[];
final List<String> changes = <String>[];

void main() {
  _androidManifest();
  _androidGradle();
  _iosInfoPlist();
  _iosProject();
  _iosPodfile();
  for (final change in changes) {
    stdout.writeln('  changed: $change');
  }
  if (changes.isEmpty) stdout.writeln('  nothing to change');
  if (problems.isNotEmpty) {
    stderr.writeln('\nNot applied, do these by hand:');
    for (final problem in problems) {
      stderr.writeln('  - $problem');
    }
    exitCode = 1;
  }
}

String? _read(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    problems.add('$path is missing: run flutter create first');
    return null;
  }
  return file.readAsStringSync();
}

void _write(String path, String before, String after, String what) {
  if (before == after) return;
  File(path).writeAsStringSync(after);
  changes.add('$path ($what)');
}

void _androidManifest() {
  const path = 'android/app/src/main/AndroidManifest.xml';
  final before = _read(path);
  if (before == null) return;
  var text = before;
  final application = text.indexOf('<application');
  if (application < 0) {
    problems.add('$path: no <application> element');
    return;
  }
  const permissions = <String>[
    'android.permission.INTERNET',
    'android.permission.RECORD_AUDIO',
    'android.permission.CAMERA',
  ];
  final missing = permissions.where((p) => !text.contains('"$p"')).toList();
  final features = <String>[
    if (!text.contains('android.hardware.camera"')) '    <uses-feature android:name="android.hardware.camera" android:required="false" />',
    if (!text.contains('android.hardware.microphone"')) '    <uses-feature android:name="android.hardware.microphone" android:required="false" />',
  ];
  final queries = text.contains('android.speech.RecognitionService')
      ? ''
      : '    <queries>\n'
          '        <intent>\n            <action android:name="android.speech.RecognitionService" />\n        </intent>\n'
          '        <intent>\n            <action android:name="android.intent.action.TTS_SERVICE" />\n        </intent>\n'
          '    </queries>\n';
  final block = StringBuffer()
    ..writeAll(missing.map((p) => '    <uses-permission android:name="$p" />\n'))
    ..writeAll(features.map((f) => '$f\n'))
    ..write(queries);
  if (block.isNotEmpty) {
    final lineStart = text.lastIndexOf('\n', application) + 1;
    text = '${text.substring(0, lineStart)}$block${text.substring(lineStart)}';
  }
  text = _addAttribute(text, 'android:networkSecurityConfig', '@xml/network_security_config');
  text = _addAttribute(text, 'android:allowBackup', 'false');
  text = text.replaceFirst(RegExp(r'android:label="deafference_mobile"'), 'android:label="Deafference"');
  _write(path, before, text, 'permissions, queries, network security, backup off');
  if (!File('android/app/src/main/res/xml/network_security_config.xml').existsSync()) {
    problems.add('android/app/src/main/res/xml/network_security_config.xml is missing (it ships in this repo: restore it)');
  }
}

String _addAttribute(String manifest, String name, String value) {
  if (manifest.contains('$name=')) return manifest;
  return manifest.replaceFirst('<application', '<application\n        $name="$value"');
}

void _androidGradle() {
  for (final path in <String>['android/app/build.gradle.kts', 'android/app/build.gradle']) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final before = file.readAsStringSync();
    final kts = path.endsWith('.kts');
    final pattern = kts ? RegExp(r'minSdk\s*=\s*([^\n]+)') : RegExp(r'minSdk(?:Version)?\s+([^\n]+)');
    final match = pattern.firstMatch(before);
    if (match == null) {
      problems.add('$path: set minSdk to 24 or higher by hand');
      return;
    }
    final value = match.group(1)!.trim();
    final current = int.tryParse(value);
    if ((current != null && current >= 24) || value.contains('24')) return;
    // At least 24, and never below what the Flutter version itself requires.
    final replacement = kts ? 'minSdk = maxOf(24, flutter.minSdkVersion)' : 'minSdkVersion Math.max(24, flutter.minSdkVersion)';
    _write(path, before, before.replaceRange(match.start, match.end, replacement), 'minSdk at least 24');
    return;
  }
  problems.add('android/app/build.gradle(.kts) is missing: run flutter create first');
}

const Map<String, String> _usage = <String, String>{
  'NSMicrophoneUsageDescription': 'The microphone hears what staff say so it can be signed. Audio stays on this device.',
  'NSSpeechRecognitionUsageDescription': 'Speech is turned into text on this device so it can be signed. Nothing is sent to Deafference.',
  'NSCameraUsageDescription': 'The camera reads signs on this device. Video is never saved or sent.',
};

void _iosInfoPlist() {
  const path = 'ios/Runner/Info.plist';
  final before = _read(path);
  if (before == null) return;
  final end = before.lastIndexOf('</dict>');
  if (end < 0) {
    problems.add('$path: no closing </dict>');
    return;
  }
  final add = StringBuffer();
  for (final entry in _usage.entries) {
    if (!before.contains('<key>${entry.key}</key>')) add.write('\t<key>${entry.key}</key>\n\t<string>${entry.value}</string>\n');
  }
  if (!before.contains('<key>NSAppTransportSecurity</key>')) {
    add.write('\t<key>NSAppTransportSecurity</key>\n\t<dict>\n\t\t<key>NSAllowsLocalNetworking</key>\n\t\t<true/>\n\t</dict>\n');
  } else if (!before.contains('NSAllowsLocalNetworking')) {
    problems.add('$path: NSAppTransportSecurity exists; add NSAllowsLocalNetworking = true to it');
  }
  var text = '${before.substring(0, end)}$add${before.substring(end)}';
  text = text.replaceFirstMapped(
    RegExp(r'(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)'),
    (m) => '${m.group(1)}Deafference${m.group(2)}',
  );
  _write(path, before, text, 'usage strings, local networking, display name');
}

void _iosProject() {
  const path = 'ios/Runner.xcodeproj/project.pbxproj';
  final before = _read(path);
  if (before == null) return;
  var text = before.replaceAllMapped(RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);'), (m) {
    final parts = m.group(1)!.split('.').map(int.parse).toList();
    final major = parts.first;
    final minor = parts.length > 1 ? parts[1] : 0;
    final old = major < 16 || (major == 16 && minor < 4);
    return old ? 'IPHONEOS_DEPLOYMENT_TARGET = 16.4;' : m.group(0)!;
  });
  text = _addPrivacyManifest(text, path);
  _write(path, before, text, 'deployment target 16.4, PrivacyInfo.xcprivacy in Runner resources');
  if (!File('ios/Runner/PrivacyInfo.xcprivacy').existsSync()) {
    problems.add('ios/Runner/PrivacyInfo.xcprivacy is missing (it ships in this repo: restore it)');
  }
}

/// Adds ios/Runner/PrivacyInfo.xcprivacy to the Runner group and its Resources build phase.
String _addPrivacyManifest(String project, String path) {
  if (project.contains('PrivacyInfo.xcprivacy')) return project;
  const fileId = 'DF0A11CE0000000000000001';
  const buildId = 'DF0A11CE0000000000000002';
  const fileRef = '\t\t$fileId /* PrivacyInfo.xcprivacy */ = {isa = PBXFileReference; lastKnownFileType = text.xml; path = PrivacyInfo.xcprivacy; sourceTree = "<group>"; };\n';
  const buildFile = '\t\t$buildId /* PrivacyInfo.xcprivacy in Resources */ = {isa = PBXBuildFile; fileRef = $fileId /* PrivacyInfo.xcprivacy */; };\n';
  final buildSection = project.indexOf('/* Begin PBXBuildFile section */');
  final fileSection = project.indexOf('/* Begin PBXFileReference section */');
  final infoChild = RegExp(r'\n(\s*)[0-9A-F]{24} /\* Info\.plist \*/,').firstMatch(project);
  final resources = RegExp(r'files = \(\n(\s*)[0-9A-F]{24} /\* LaunchScreen\.storyboard in Resources \*/,').firstMatch(project);
  if (buildSection < 0 || fileSection < 0 || infoChild == null || resources == null) {
    problems.add('$path: add ios/Runner/PrivacyInfo.xcprivacy to the Runner target in Xcode (Runner > Add Files, target Runner)');
    return project;
  }
  // Insert from the end of the file backwards so earlier offsets stay valid.
  final edits = <int, String>{
    resources.end: '\n${resources.group(1)}$buildId /* PrivacyInfo.xcprivacy in Resources */,',
    infoChild.end: '\n${infoChild.group(1)}$fileId /* PrivacyInfo.xcprivacy */,',
    project.indexOf('\n', fileSection) + 1: fileRef,
    project.indexOf('\n', buildSection) + 1: buildFile,
  };
  var text = project;
  for (final offset in edits.keys.toList()..sort((a, b) => b.compareTo(a))) {
    text = text.replaceRange(offset, offset, edits[offset]!);
  }
  return text;
}

void _iosPodfile() {
  const path = 'ios/Podfile';
  final file = File(path);
  if (!file.existsSync()) return; // Flutter writes it on the first iOS build; run this again then.
  final before = file.readAsStringSync();
  final platform = RegExp(r"^#?\s*platform :ios, '[0-9.]+'", multiLine: true);
  final text = platform.hasMatch(before) ? before.replaceFirst(platform, "platform :ios, '16.4'") : "platform :ios, '16.4'\n$before";
  _write(path, before, text, 'platform :ios 16.4');
}
