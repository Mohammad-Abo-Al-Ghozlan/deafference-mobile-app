import 'package:flutter/widgets.dart';

/// What the player controller needs from a web view, so the controller is testable without one.
abstract interface class PlayerHost {
  /// True between a successful [open] and [close].
  bool get isOpen;

  /// Increments on every [open]; the view is keyed by it so a restart builds a fresh web view.
  int get generation;

  /// Creates a fresh web view, loads [page] and forwards bridge messages to [onMessage].
  /// [allowNavigation] gates every navigation; [onCameraRequest] decides camera access requests
  /// from the page; [onFailure] reports load failures with a short technical detail.
  Future<void> open({
    required Uri page,
    required Color background,
    required bool Function(Uri uri) allowNavigation,
    required void Function(String message) onMessage,
    required Future<bool> Function() onCameraRequest,
    required void Function(String detail) onFailure,
  });

  /// Delivers one encoded command (see PlayerCommand.toJavaScript).
  Future<void> send(String javaScript);

  /// The web view widget, or null before [open].
  Widget? buildView();

  Future<void> close();
}

/// Camera permission as the OS sees it. Android needs the runtime permission before the web
/// view may ask; iOS lets WebKit prompt with the app's usage string.
abstract interface class CameraPermission {
  /// Asks if needed. True when the web view may use the camera.
  Future<bool> request();
}
