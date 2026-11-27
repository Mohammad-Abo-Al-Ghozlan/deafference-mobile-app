import 'dart:io';

import 'package:deafference_mobile/app.dart';
import 'package:deafference_mobile/app_scope.dart';
import 'package:deafference_mobile/core/config.dart';
import 'package:deafference_mobile/core/diagnostics.dart';
import 'package:deafference_mobile/data/library/content_store.dart';
import 'package:deafference_mobile/data/library/library_repository.dart';
import 'package:deafference_mobile/data/settings/settings_controller.dart';
import 'package:deafference_mobile/features/counter/counter_controller.dart';
import 'package:deafference_mobile/features/counter/counter_screen.dart';
import 'package:deafference_mobile/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

void main() {
  late FakePlayerHost host;
  late AppServices services;

  Future<void> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final settings = await SettingsController.load(deviceLanguageCode: 'en');
    final diagnostics = DiagnosticsLog();
    final library = LibraryRepository(
      store: ContentStore(Directory.systemTemp),
      api: null,
      settings: settings,
      diagnostics: diagnostics,
      signLanguage: 'ASL',
    );
    host = FakePlayerHost();
    final player = PlayerController(
      host: host,
      server: FakePlayerServer(),
      diagnostics: diagnostics,
      cameraPermission: FakeCameraPermission(),
      heartbeatTimeout: const Duration(hours: 1),
      startTimeout: const Duration(hours: 1),
    );
    await player.start();
    host.emit(readyEvent());
    services = AppServices(
      config: const AppConfig(apiBase: null),
      diagnostics: diagnostics,
      settings: settings,
      library: library,
      player: player,
      counter: CounterController(library: library, player: player, speech: FakeSpeechInput(), settings: settings),
      speechOutput: FakeSpeechOutput(),
    );
    await tester.pumpWidget(DeafferenceApp(services: services));
    await tester.pumpAndSettle();
  }

  /// Timers must be gone before a widget test ends.
  Future<void> shutDown(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    services.counter.dispose();
    services.player.dispose();
  }

  testWidgets('boots on the counter in English and labels the prototype', (tester) async {
    await boot(tester);
    expect(find.text('Counter'), findsOneWidget);
    expect(find.text('Phrasebook'), findsOneWidget);
    expect(find.text('Tap to speak'), findsOneWidget);
    expect(find.text('English words only (prototype)'), findsOneWidget);
    expect(find.text('Prototype, not reviewed by Deaf signers'), findsWidgets);
    await shutDown(tester);
  });

  testWidgets('typed English goes to the prototype word lookup', (tester) async {
    await boot(tester);
    host.clearSent();
    await tester.enterText(find.byType(TextField).first, 'hello water');
    await tester.tap(find.text('Sign'));
    await tester.pump();
    expect(host.commandTypes, contains('playText'));
    expect(services.counter.result, isA<PrototypeResult>());
    await shutDown(tester);
  });

  testWidgets('Arabic switches the whole UI to Arabic, right to left', (tester) async {
    await boot(tester);
    await services.settings.setLanguage(AppLanguage.ar);
    await tester.pumpAndSettle();
    expect(find.text('الاستقبال'), findsOneWidget);
    expect(find.text('الإعدادات'), findsOneWidget);
    expect(Directionality.of(tester.element(find.byType(CounterScreen))), TextDirection.rtl);
    await shutDown(tester);
  });

  testWidgets('the phrasebook lists prototype words when no release is installed', (tester) async {
    await boot(tester);
    await tester.tap(find.text('Phrasebook'));
    await tester.pumpAndSettle();
    expect(find.text('Prototype words'), findsOneWidget);
    expect(find.text('water'), findsOneWidget);
    host.clearSent();
    await tester.tap(find.text('water'));
    await tester.pump();
    expect(host.commandTypes, contains('playGlosses'));
    await shutDown(tester);
  });

  testWidgets('the visitor view hides navigation and closes on a long press only', (tester) async {
    await boot(tester);
    await tester.tap(find.byTooltip('Show to visitor'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(VisitorCaptions), findsOneWidget);
    await tester.tap(find.byType(HomeShell));
    await tester.pumpAndSettle();
    expect(find.byType(VisitorCaptions), findsOneWidget, reason: 'a tap must not close it');
    await tester.longPress(find.byType(HomeShell));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    await shutDown(tester);
  });

  testWidgets('settings open over the stage and show the update status', (tester) async {
    await boot(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('App language'), findsOneWidget);
    expect(find.textContaining("Updates aren't set up"), findsOneWidget);
    await shutDown(tester);
  });
}
