import 'package:flutter/widgets.dart';

import 'core/config.dart';
import 'core/diagnostics.dart';
import 'data/library/library_repository.dart';
import 'data/settings/settings_controller.dart';
import 'features/counter/counter_controller.dart';
import 'player/player_controller.dart';
import 'speech/speech_input.dart';

/// The app's long-lived services. Built once in main() (or with fakes in tests).
class AppServices {
  const AppServices({
    required this.config,
    required this.diagnostics,
    required this.settings,
    required this.library,
    required this.player,
    required this.counter,
    required this.speechOutput,
  });

  final AppConfig config;
  final DiagnosticsLog diagnostics;
  final SettingsController settings;
  final LibraryRepository library;
  final PlayerController player;
  final CounterController counter;
  final SpeechOutput speechOutput;
}

/// Hands [AppServices] down the tree. Widgets listen to the individual controllers they use.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) => !identical(services, oldWidget.services);
}
