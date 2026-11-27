import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deafference_mobile/player/asset_server.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Bundled assets from memory instead of the app bundle.
class MemoryBundle extends CachingAssetBundle {
  MemoryBundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final text = files[key];
    if (text == null) throw StateError('missing asset $key');
    final bytes = Uint8List.fromList(utf8.encode(text));
    return ByteData.view(bytes.buffer);
  }
}

class RawResponse {
  RawResponse(this.status, this.headers, this.body);

  final int status;
  final Map<String, String> headers;
  final String body;
}

/// A hand-written HTTP/1.1 request, so paths reach the server exactly as written.
Future<RawResponse> raw(int port, String method, String path, {String host = '127.0.0.1'}) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  socket.write('$method $path HTTP/1.1\r\nHost: $host:$port\r\nConnection: close\r\n\r\n');
  await socket.flush();
  final bytes = await socket.fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
  socket.destroy();
  final text = utf8.decode(bytes, allowMalformed: true);
  final split = text.indexOf('\r\n\r\n');
  final head = text.substring(0, split).split('\r\n');
  final status = int.parse(head.first.split(' ')[1]);
  final headers = <String, String>{
    for (final line in head.skip(1))
      if (line.contains(':')) line.substring(0, line.indexOf(':')).toLowerCase(): line.substring(line.indexOf(':') + 1).trim(),
  };
  return RawResponse(status, headers, text.substring(split + 4));
}

void main() {
  late Directory temp;
  late Directory content;
  late PlayerAssetServer server;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('dfx-server-');
    content = Directory('${temp.path}/content');
    await Directory('${content.path}/releases/abc/clips').create(recursive: true);
    await File('${content.path}/releases/abc/clips/c1-v1.json').writeAsString('{"clip":1}');
    await File('${temp.path}/secret.json').writeAsString('{"secret":true}');
    server = PlayerAssetServer(
      bundle: MemoryBundle(<String, String>{
        'assets/player/index.html': '<!doctype html><title>player</title>',
        'assets/player/player.js': 'console.log(1)',
        'assets/player/asl/mediapipe/0.5.1675471629/holistic.binarypb': 'pb',
        'assets/player/notes.txt': 'not served',
      }),
      contentRoot: content,
    );
    await server.start();
  });

  tearDown(() async {
    await server.stop();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  String path(String rest) => '/${server.debugToken}/$rest';

  test('binds to loopback with a 128-bit token and serves the page with CSP', () async {
    expect(server.isRunning, isTrue);
    expect(server.debugToken, matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(server.pageUri.host, '127.0.0.1');
    final page = await raw(server.port, 'GET', path('player/index.html'));
    expect(page.status, 200);
    expect(page.headers['content-type'], startsWith('text/html'));
    expect(page.headers['content-security-policy'], contains("default-src 'none'"));
    expect(page.headers['cache-control'], 'no-store');
    expect(page.body, contains('player'));
    final pb = await raw(server.port, 'GET', path('player/asl/mediapipe/0.5.1675471629/holistic.binarypb'));
    expect(pb.status, 200);
    expect(pb.headers['content-type'], 'application/octet-stream');
  });

  test('a missing or wrong token is a 404', () async {
    expect((await raw(server.port, 'GET', '/player/index.html')).status, 404);
    expect((await raw(server.port, 'GET', '/00000000000000000000000000000000/player/index.html')).status, 404);
  });

  test('only GET and HEAD are answered', () async {
    expect((await raw(server.port, 'POST', path('player/index.html'))).status, 405);
    expect((await raw(server.port, 'DELETE', path('player/index.html'))).status, 405);
    final head = await raw(server.port, 'HEAD', path('player/player.js'));
    expect(head.status, 200);
    expect(head.body, isEmpty);
  });

  test('traversal and unknown file types are refused', () async {
    for (final attempt in <String>[
      path('content/../../secret.json'),
      path('content/%2e%2e/%2e%2e/secret.json'),
      path('content/releases/abc/clips/..%2F..%2F..%2F..%2Fsecret.json'),
      path('player/../../secret.json'),
    ]) {
      final response = await raw(server.port, 'GET', attempt);
      expect(response.status, isNot(200), reason: attempt);
      expect(response.body, isNot(contains('secret')), reason: attempt);
    }
    expect((await raw(server.port, 'GET', path('player/notes.txt'))).status, 404);
  });

  test('a foreign Host header is refused (DNS rebinding)', () async {
    expect((await raw(server.port, 'GET', path('player/index.html'), host: 'evil.example')).status, 403);
  });

  test('verified clips are served from the content folder', () async {
    final clip = await raw(server.port, 'GET', path('content/releases/abc/clips/c1-v1.json'));
    expect(clip.status, 200);
    expect(clip.headers['content-type'], 'application/json');
    expect(clip.body, '{"clip":1}');
    expect(server.contentUri('releases/abc/clips/c1-v1.json').path, path('content/releases/abc/clips/c1-v1.json'));
    expect((await raw(server.port, 'GET', path('content/releases/abc/clips/missing.json'))).status, 404);
  });

  test('owns() accepts only this server and token', () {
    expect(server.owns(server.pageUri), isTrue);
    expect(server.owns(Uri.parse('https://example.com/')), isFalse);
    expect(server.owns(Uri.parse('http://127.0.0.1:${server.port}/other/player/index.html')), isFalse);
  });

  test('a restart issues a new token', () async {
    final before = server.debugToken;
    await server.stop();
    await server.start();
    expect(server.debugToken, isNot(before));
  });
}
