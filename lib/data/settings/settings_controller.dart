import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/matching/matcher.dart';
import '../../player/player_protocol.dart';

enum AppLanguage { en, ar }

enum SigningSpeed {
  normal(1),
  slow(0.7);

  const SigningSpeed(this.rate);

  final double rate;
}

/// Local settings (shared preferences). Nothing here identifies anyone, and nothing is synced.
class SettingsController extends ChangeNotifier {
  SettingsController._(this._prefs, {required AppLanguage defaultLanguage})
      : _language = _byName(AppLanguage.values, _prefs.getString(_kLanguage)) ?? defaultLanguage,
        _autoUpdate = _prefs.getBool(_kAutoUpdate) ?? true,
        _reducedMotion = _prefs.getBool(_kReducedMotion) ?? false,
        _speed = _byName(SigningSpeed.values, _prefs.getString(_kSpeed)) ?? SigningSpeed.normal,
        _handedness = _byName(Handedness.values, _prefs.getString(_kHandedness)) ?? Handedness.auto,
        _inputLanguage = _byName(MatchLanguage.values, _prefs.getString(_kInputLanguage)) ??
            (defaultLanguage == AppLanguage.ar ? MatchLanguage.ar : MatchLanguage.en),
        _lastUpdateCheck = _readTime(_prefs.getInt(_kLastUpdateCheck));

  /// [deviceLanguageCode] picks the first-run language (Arabic devices start in Arabic).
  static Future<SettingsController> load({required String deviceLanguageCode}) async {
    final prefs = await SharedPreferences.getInstance();
    return SettingsController._(prefs, defaultLanguage: deviceLanguageCode == 'ar' ? AppLanguage.ar : AppLanguage.en);
  }

  static const String _kLanguage = 'dfx.language';
  static const String _kAutoUpdate = 'dfx.autoUpdate';
  static const String _kReducedMotion = 'dfx.reducedMotion';
  static const String _kSpeed = 'dfx.speed';
  static const String _kHandedness = 'dfx.handedness';
  static const String _kInputLanguage = 'dfx.inputLanguage';
  static const String _kLastUpdateCheck = 'dfx.lastUpdateCheck';

  final SharedPreferences _prefs;
  AppLanguage _language;
  bool _autoUpdate;
  bool _reducedMotion;
  SigningSpeed _speed;
  Handedness _handedness;
  MatchLanguage _inputLanguage;
  DateTime? _lastUpdateCheck;

  AppLanguage get language => _language;
  bool get autoUpdate => _autoUpdate;
  bool get reducedMotion => _reducedMotion;
  SigningSpeed get speed => _speed;
  Handedness get handedness => _handedness;
  MatchLanguage get inputLanguage => _inputLanguage;
  DateTime? get lastUpdateCheck => _lastUpdateCheck;

  Future<void> setLanguage(AppLanguage value) async {
    if (_language == value) return;
    _language = value;
    notifyListeners();
    await _prefs.setString(_kLanguage, value.name);
  }

  Future<void> setAutoUpdate(bool value) async {
    if (_autoUpdate == value) return;
    _autoUpdate = value;
    notifyListeners();
    await _prefs.setBool(_kAutoUpdate, value);
  }

  Future<void> setReducedMotion(bool value) async {
    if (_reducedMotion == value) return;
    _reducedMotion = value;
    notifyListeners();
    await _prefs.setBool(_kReducedMotion, value);
  }

  Future<void> setSpeed(SigningSpeed value) async {
    if (_speed == value) return;
    _speed = value;
    notifyListeners();
    await _prefs.setString(_kSpeed, value.name);
  }

  Future<void> setHandedness(Handedness value) async {
    if (_handedness == value) return;
    _handedness = value;
    notifyListeners();
    await _prefs.setString(_kHandedness, value.name);
  }

  Future<void> setInputLanguage(MatchLanguage value) async {
    if (_inputLanguage == value) return;
    _inputLanguage = value;
    notifyListeners();
    await _prefs.setString(_kInputLanguage, value.name);
  }

  Future<void> setLastUpdateCheck(DateTime value) async {
    _lastUpdateCheck = value;
    notifyListeners();
    await _prefs.setInt(_kLastUpdateCheck, value.millisecondsSinceEpoch);
  }

  static T? _byName<T extends Enum>(List<T> values, String? name) {
    if (name == null) return null;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  static DateTime? _readTime(int? millis) => millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
}
