import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// What the player controller needs from the loopback server (a fake in tests).
abstract interface class PlayerServer {
  bool get isRunning;

  /// The player page. Valid after [start].
  Uri get pageUri;

  /// URL of a file under the content root (`releases/<sha>/clips/<file>`).
  Uri contentUri(String relativePath);

  /// True for URLs this server serves: the only navigation the web view may make.
  bool owns(Uri uri);

  Future<void> start();

  Future<void> stop();
}

/// Serves the offline player to the WebView from 127.0.0.1 (design doc: Security, privacy).
///
///   http://127.0.0.1:<random port>/<128-bit token>/player/...   bundled player + engine assets
///   http://127.0.0.1:<random port>/<128-bit token>/content/...  verified release clips on disk
///
/// Loopback only, GET/HEAD only, a fresh unguessable token per start, no directory listings,
/// traversal refused, and only known file types. Another app on the device can reach the port
/// but cannot guess the token, and the content is not private anyway (no user data is served).
class PlayerAssetServer implements PlayerServer {
  PlayerAssetServer({
    required AssetBundle bundle,
    required Directory contentRoot,
    this.assetPrefix = 'assets/player/',
    Random? random,
  })  : _bundle = bundle,
        _contentRoot = contentRoot,
        _random = random ?? Random.secure();

  /// CSP sent with the page; mirrors the meta tag in player/index.html, plus frame-ancestors.
  static const String contentSecurityPolicy = "default-src 'none'; script-src 'self' 'wasm-unsafe-eval' 'unsafe-eval'; "
      "connect-src 'self' data: blob:; img-src 'self' data: blob:; media-src 'self' blob: mediastream:; "
      "style-src 'self'; worker-src 'self' blob:; font-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

  static const Map<String, String> playerTypes = <String, String>{
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.css': 'text/css; charset=utf-8',
    '.json': 'application/json',
    '.wasm': 'application/wasm',
    '.glb': 'model/gltf-binary',
    '.gz': 'application/gzip',
    '.bin': 'application/octet-stream',
    '.data': 'application/octet-stream',
    '.binarypb': 'application/octet-stream',
    '.tflite': 'application/octet-stream',
  };

  static const Map<String, String> contentTypes = <String, String>{
    '.json': 'application/json',
    '.glb': 'model/gltf-binary',
  };

  final AssetBundle _bundle;
  final Directory _contentRoot;
  final Random _random;
  final String assetPrefix;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _subscription;
  String _token = '';
  bool _broken = false;

  @override
  bool get isRunning => _server != null && !_broken;

  int get port => _server?.port ?? 0;

  @override
  Uri get pageUri => Uri.parse('http://127.0.0.1:$port/$_token/player/index.html');

  @override
  Uri contentUri(String relativePath) => Uri.parse('http://127.0.0.1:$port/$_token/content/$relativePath');

  @override
  bool owns(Uri uri) =>
      isRunning && uri.scheme == 'http' && uri.host == '127.0.0.1' && uri.port == port && uri.path.startsWith('/$_token/');

  @override
  Future<void> start() async {
    if (isRunning) return;
    await stop();
    _token = _newToken();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server
      ..autoCompress = false
      ..idleTimeout = const Duration(seconds: 30)
      ..serverHeader = null;
    _broken = false;
    _server = server;
    _subscription = server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) => _broken = true,
      onDone: () => _broken = true,
    );
  }

  @override
  Future<void> stop() async {
    final server = _server;
    _server = null;
    await _subscription?.cancel();
    _subscription = null;
    if (server != null) await server.close(force: true);
  }

  String _newToken() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      response.headers
        ..set('Cache-Control', 'no-store')
        ..set('X-Content-Type-Options', 'nosniff')
        ..set('Cross-Origin-Resource-Policy', 'same-origin')
        ..set('Referrer-Policy', 'no-referrer');
      if (request.method != 'GET' && request.method != 'HEAD') return await _status(response, HttpStatus.methodNotAllowed);
      final host = request.headers.host;
      if (host != '127.0.0.1' && host != 'localhost') return await _status(response, HttpStatus.forbidden);
      final segments = request.uri.pathSegments;
      if (segments.length < 3 || segments[0] != _token) return await _status(response, HttpStatus.notFound);
      final rest = segments.sublist(2);
      if (!_safe(rest)) return await _status(response, HttpStatus.forbidden);
      final head = request.method == 'HEAD';
      switch (segments[1]) {
        case 'player':
          return await _serveAsset(response, rest.join('/'), head: head);
        case 'content':
          return await _serveContent(response, rest, head: head);
        default:
          return await _status(response, HttpStatus.notFound);
      }
    } catch (_) {
      try {
        await _status(response, HttpStatus.internalServerError);
      } catch (_) {
        // The client went away; nothing to answer.
      }
    }
  }

  /// No empty, dot or dot-dot segments, and no separators or NUL inside a segment.
  static bool _safe(List<String> segments) {
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') return false;
      if (segment.contains('/') || segment.contains(r'\') || segment.contains('\u0000')) return false;
    }
    return true;
  }

  static String _extension(String path) {
    final slash = path.lastIndexOf('/');
    final dot = path.lastIndexOf('.');
    return dot > slash ? path.substring(dot).toLowerCase() : '';
  }

  Future<void> _serveAsset(HttpResponse response, String path, {required bool head}) async {
    final type = playerTypes[_extension(path)];
    if (type == null) return _status(response, HttpStatus.notFound);
    final ByteData data;
    try {
      data = await _bundle.load('$assetPrefix$path');
    } catch (_) {
      return _status(response, HttpStatus.notFound);
    }
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    response.statusCode = HttpStatus.ok;
    response.headers.set(HttpHeaders.contentTypeHeader, type);
    if (type.startsWith('text/html')) response.headers.set('Content-Security-Policy', contentSecurityPolicy);
    response.contentLength = bytes.length;
    if (!head) response.add(bytes);
    await response.close();
  }

  Future<void> _serveContent(HttpResponse response, List<String> segments, {required bool head}) async {
    final relative = segments.join('/');
    final type = contentTypes[_extension(relative)];
    if (type == null) return _status(response, HttpStatus.notFound);
    final root = _contentRoot.absolute.path;
    final file = File('$root${Platform.pathSeparator}${segments.join(Platform.pathSeparator)}');
    if (!await file.exists()) return _status(response, HttpStatus.notFound);
    final resolved = await file.resolveSymbolicLinks();
    final resolvedRoot = await _contentRoot.resolveSymbolicLinks();
    if (!resolved.startsWith('$resolvedRoot${Platform.pathSeparator}')) return _status(response, HttpStatus.forbidden);
    final length = await file.length();
    response.statusCode = HttpStatus.ok;
    response.headers.set(HttpHeaders.contentTypeHeader, type);
    response.contentLength = length;
    if (!head) await response.addStream(file.openRead());
    await response.close();
  }

  Future<void> _status(HttpResponse response, int status) async {
    response.statusCode = status;
    response.headers.set(HttpHeaders.contentTypeHeader, 'text/plain; charset=utf-8');
    response.write('$status');
    await response.close();
  }

  /// Visible for tests: current token.
  String get debugToken => _token;

}
