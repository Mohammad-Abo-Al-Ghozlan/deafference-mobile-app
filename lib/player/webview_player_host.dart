import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'player_host.dart';
import 'player_protocol.dart';

/// [PlayerHost] on webview_flutter: Android System WebView or WKWebView.
///
/// The page is offline (CSP 'self', navigation locked to the loopback server), media plays
/// inline without a gesture (the camera preview), and the only permission ever granted to the
/// page is the camera, after the OS permission allows it.
class WebViewPlayerHost implements PlayerHost {
  WebViewController? _controller;
  int _generation = 0;

  @override
  bool get isOpen => _controller != null;

  @override
  int get generation => _generation;

  @override
  Future<void> open({
    required Uri page,
    required Color background,
    required bool Function(Uri uri) allowNavigation,
    required void Function(String message) onMessage,
    required Future<bool> Function() onCameraRequest,
    required void Function(String detail) onFailure,
  }) async {
    await close();
    final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }
    final controller = WebViewController.fromPlatformCreationParams(
      params,
      onPermissionRequest: (request) => unawaited(_decide(request, onCameraRequest)),
    );
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(background);
    await controller.enableZoom(false);
    await controller.addJavaScriptChannel(
      kBridgeChannel,
      onMessageReceived: (message) => onMessage(message.message),
    );
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          return uri != null && allowNavigation(uri) ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame ?? true) onFailure('web_resource ${error.errorCode}');
        },
      ),
    );
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setMediaPlaybackRequiresUserGesture(false);
    }
    _controller = controller;
    _generation += 1;
    await controller.loadRequest(page);
  }

  Future<void> _decide(WebViewPermissionRequest request, Future<bool> Function() onCameraRequest) async {
    final cameraOnly = request.types.isNotEmpty && request.types.every((type) => type == WebViewPermissionResourceType.camera);
    if (cameraOnly && await onCameraRequest()) {
      await request.grant();
    } else {
      await request.deny();
    }
  }

  @override
  Future<void> send(String javaScript) async {
    final controller = _controller;
    if (controller == null) return;
    await controller.runJavaScript(javaScript);
  }

  @override
  Widget? buildView() {
    final controller = _controller;
    if (controller == null) return null;
    return WebViewWidget(key: ValueKey<int>(_generation), controller: controller);
  }

  @override
  Future<void> close() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    try {
      // Release the camera before the view goes; the widget's disposal tears the page down.
      await controller.runJavaScript(PlayerCommand.cameraStop.toJavaScript());
    } catch (_) {
      // The page may already be gone.
    }
  }
}

/// Android: the runtime permission must be granted before the web view may use the camera.
/// iOS: WebKit asks with the app's NSCameraUsageDescription, so there is nothing to do here.
class DeviceCameraPermission implements CameraPermission {
  const DeviceCameraPermission();

  @override
  Future<bool> request() async {
    if (!Platform.isAndroid) return true;
    final status = await Permission.camera.request();
    return status.isGranted;
  }
}
