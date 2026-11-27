import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../core/config.dart';
import '../../core/errors.dart';
import '../../domain/library/manifest.dart';
import 'content_store.dart';

sealed class PointerResult {
  const PointerResult();
}

/// 304: the active release is current.
final class PointerNotModified extends PointerResult {
  const PointerNotModified();
}

/// 404: nothing published for this sign language yet.
final class PointerNotPublished extends PointerResult {
  const PointerNotPublished();
}

final class PointerFound extends PointerResult {
  const PointerFound(this.pointer);

  final ReleasePointer pointer;
}

/// Client for the public release API (design doc: API contracts). Requests carry no cookies,
/// identifiers or user content: only the sign language and, for the pointer, If-None-Match.
/// Responses are size-capped while streaming; redirects are refused, so a download can never be
/// bounced to plain http or another origin.
class ReleaseApi {
  ReleaseApi({
    required http.Client client,
    required this.apiBase,
    required this.signLanguage,
    this.timeout = AppConfig.requestTimeout,
  }) : _client = client;

  final http.Client _client;
  final Uri apiBase;
  final String signLanguage;
  final Duration timeout;

  /// `GET /api/v1/releases/current?lang=<lang>` with `If-None-Match: "<sha>"` when one is active.
  Future<PointerResult> fetchPointer({String? activeSha256}) async {
    final uri = apiBase.replace(path: '/api/v1/releases/current', queryParameters: <String, String>{'lang': signLanguage});
    final response = await _get(
      uri,
      maxBytes: AppConfig.maxPointerBytes,
      headers: <String, String>{
        'Accept': 'application/json',
        if (activeSha256 != null) 'If-None-Match': '"$activeSha256"',
      },
    );
    switch (response.status) {
      case 304:
        return const PointerNotModified();
      case 404:
        return const PointerNotPublished();
      case 200:
        return PointerFound(ReleasePointer.parse(decodeJsonBytes(response.body)));
      default:
        throw HttpStatusException(response.status, 'release pointer');
    }
  }

  /// The manifest bytes, verified against the pointer's sha256.
  Future<Uint8List> fetchManifest(ReleasePointer pointer) async {
    final response = await _get(resolve(pointer.manifestUrl), maxBytes: AppConfig.maxManifestBytes, headers: const <String, String>{'Accept': 'application/json'});
    if (response.status != 200) throw HttpStatusException(response.status, 'manifest');
    if (sha256OfBytes(response.body) != pointer.sha256) throw const IntegrityException('manifest sha256 differs from the pointer');
    return response.body;
  }

  /// One clip, verified against its sha256 when the release recorded one.
  Future<Uint8List> fetchClip(ReleaseClip clip) async {
    final response = await _get(resolve(clip.url), maxBytes: AppConfig.maxClipBytes);
    if (response.status != 200) throw HttpStatusException(response.status, 'clip ${clip.id}');
    if (response.body.isEmpty) throw IntegrityException('clip ${clip.id} is empty');
    final expected = clip.sha256;
    if (expected != null && sha256OfBytes(response.body) != expected) throw IntegrityException('clip ${clip.id} sha256 differs');
    return response.body;
  }

  /// Root-relative paths resolve against the API origin; absolute URLs must be https.
  Uri resolve(String url) {
    final uri = url.startsWith('/') ? apiBase.resolve(url) : Uri.parse(url);
    if (uri.scheme != 'https') throw const ManifestFormatException('content URL is not https');
    return uri;
  }

  Future<_Response> _get(Uri uri, {required int maxBytes, Map<String, String> headers = const <String, String>{}}) async {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers.addAll(headers);
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(timeout);
    } on TimeoutException {
      throw NetworkUnavailableException('timeout: ${uri.path}');
    } on SocketException catch (error) {
      throw NetworkUnavailableException('socket: ${error.osError?.errorCode ?? ''}');
    } on TlsException catch (error) {
      throw NetworkUnavailableException('tls: ${error.type}');
    } on http.ClientException catch (error) {
      throw NetworkUnavailableException('client: ${error.message}');
    }
    final declared = response.contentLength;
    if (declared != null && declared > maxBytes) {
      unawaited(response.stream.listen(null).cancel());
      throw PayloadTooLargeException(maxBytes, '${uri.path}: $declared bytes');
    }
    final builder = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        builder.add(chunk);
        if (builder.length > maxBytes) throw PayloadTooLargeException(maxBytes, '${uri.path}: over $maxBytes bytes');
      }
    } on TimeoutException {
      throw NetworkUnavailableException('timeout reading ${uri.path}');
    } on SocketException catch (error) {
      throw NetworkUnavailableException('socket: ${error.osError?.errorCode ?? ''}');
    } on http.ClientException catch (error) {
      throw NetworkUnavailableException('client: ${error.message}');
    }
    return _Response(response.statusCode, builder.takeBytes());
  }
}

class _Response {
  const _Response(this.status, this.body);

  final int status;
  final Uint8List body;
}
