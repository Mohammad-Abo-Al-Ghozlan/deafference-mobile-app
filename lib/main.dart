import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'app_scope.dart';
import 'core/config.dart';
import 'core/diagnostics.dart';
import 'data/library/content_store.dart';
import 'data/library/library_repository.dart';
import 'data/library/release_api.dart';
import 'data/settings/settings_controller.dart';
import 'features/counter/counter_controller.dart';
import 'player/asset_server.dart';
import 'player/player_controller.dart';
import 'player/webview_player_host.dart';
import 'speech/device_speech.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final diagnostics = DiagnosticsLog();
  _captureErrors(diagnostics);
  _registerLicences();

  final config = AppConfig.fromEnvironment();
  final settings = await SettingsController.load(
    deviceLanguageCode: WidgetsBinding.instance.platformDispatcher.locale.languageCode,
  );
  final support = await getApplicationSupportDirectory();
  final contentRoot = Directory('${support.path}/content');
  final apiBase = config.apiBase;
  final library = LibraryRepository(
    store: ContentStore(contentRoot),
    api: apiBase == null ? null : ReleaseApi(client: http.Client(), apiBase: apiBase, signLanguage: config.signLanguage),
    settings: settings,
    diagnostics: diagnostics,
    signLanguage: config.signLanguage,
  );
  await library.load();

  final player = PlayerController(
    host: WebViewPlayerHost(),
    server: PlayerAssetServer(bundle: rootBundle, contentRoot: contentRoot),
    diagnostics: diagnostics,
    cameraPermission: const DeviceCameraPermission(),
  );
  final counter = CounterController(library: library, player: player, speech: DeviceSpeechInput(), settings: settings);

  diagnostics
    ..setFact('app.version', AppConfig.appVersion)
    ..setFact('app.os', '${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
    ..setFact('library.channel', config.signLanguage)
    ..setFact('library.updates', config.updatesConfigured ? 'configured' : 'off in this build');
  unawaited(_recordAssetsHash(diagnostics));

  runApp(
    DeafferenceApp(
      services: AppServices(
        config: config,
        diagnostics: diagnostics,
        settings: settings,
        library: library,
        player: player,
        counter: counter,
        speechOutput: DeviceSpeechOutput(),
      ),
    ),
  );

  unawaited(player.start());
  unawaited(library.maybeAutoSync());
}

/// Uncaught errors go to local diagnostics only (no crash reporting SDK: risk R6).
void _captureErrors(DiagnosticsLog diagnostics) {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    diagnostics.record('flutter', 'framework_error', details.exceptionAsString());
    previous?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    diagnostics.recordError('dart', error);
    return true;
  };
}

/// Notices for what ships inside the app besides Dart packages (those register themselves).
void _registerLicences() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(<String>['Geist'], await rootBundle.loadString('assets/licenses/OFL-Geist.txt'));
    yield LicenseEntryWithLineBreaks(<String>['IBM Plex Sans Arabic'], await rootBundle.loadString('assets/licenses/OFL-IBMPlexSansArabic.txt'));
    yield LicenseEntryWithLineBreaks(<String>['three.js'], await rootBundle.loadString('assets/licenses/three-MIT.txt'));
    yield LicenseEntryWithLineBreaks(
      <String>['MediaPipe Holistic (Google)'],
      'MediaPipe Holistic 0.5.1675471629, bundled in the player.\n\n${await rootBundle.loadString('assets/licenses/Apache-2.0.txt')}',
    );
    yield const LicenseEntryWithLineBreaks(<String>['Avatar and sign data'], kAssetNotice);
  });
}

/// Honest status of the bundled 3D and motion data (risk R1): shipped in pilot builds only until
/// the licences are confirmed in writing.
const String kAssetNotice = 'The 3D avatar (based on a RenderPeople scan) and the prototype sign library and '
    'recognizer (derived from the Google Isolated Sign Language Recognition dataset) are included for '
    'pilot testing. Licence confirmation for distribution is pending; these builds are not for public '
    'release.';

/// The player bundle's own manifest (assets/player/asl/ASSETS.json) hashed, so a report shows
/// exactly which assets a build carries.
Future<void> _recordAssetsHash(DiagnosticsLog diagnostics) async {
  try {
    final text = await rootBundle.loadString('assets/player/asl/ASSETS.json');
    diagnostics.setFact('player.assets', sha256OfBytes(utf8.encode(text)).substring(0, 12));
  } catch (_) {
    diagnostics.record('player', 'assets_manifest_missing');
  }
}
