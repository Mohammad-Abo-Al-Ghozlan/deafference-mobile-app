/// Named failures (review decision E4). Every type has a stable [code] for diagnostics and for
/// picking a localised message; [detail] is for diagnostics only and never holds user text
/// (no transcripts, no typed input, nothing the camera saw).
sealed class DfxException implements Exception {
  const DfxException(this.detail);

  final String detail;

  String get code;

  @override
  String toString() => '$code: $detail';
}

/// No connection, DNS failure, TLS failure or timeout.
final class NetworkUnavailableException extends DfxException {
  const NetworkUnavailableException(super.detail);

  @override
  String get code => 'offline';
}

/// The server answered with an unexpected status.
final class HttpStatusException extends DfxException {
  const HttpStatusException(this.status, String detail) : super(detail);

  final int status;

  @override
  String get code => 'http_$status';
}

/// A download did not match its published sha256.
final class IntegrityException extends DfxException {
  const IntegrityException(super.detail);

  @override
  String get code => 'integrity';
}

/// The manifest uses a schema this app does not know: keep the last good release.
final class UnsupportedSchemaException extends DfxException {
  const UnsupportedSchemaException(this.schema) : super('schema "$schema"');

  final String schema;

  @override
  String get code => 'schema';
}

/// The manifest or pointer is malformed or breaks a limit.
final class ManifestFormatException extends DfxException {
  const ManifestFormatException(super.detail);

  @override
  String get code => 'manifest_invalid';
}

/// A response is larger than its cap (manifest 2 MB, clip 500 KB).
final class PayloadTooLargeException extends DfxException {
  const PayloadTooLargeException(this.limitBytes, String detail) : super(detail);

  final int limitBytes;

  @override
  String get code => 'too_large';
}

/// The device ran out of space while saving a release.
final class StorageFullException extends DfxException {
  const StorageFullException(super.detail);

  @override
  String get code => 'storage_full';
}

/// Any other file-system failure while saving or reading content.
final class StorageException extends DfxException {
  const StorageException(super.detail);

  @override
  String get code => 'storage';
}

/// The embedded player failed to start or stopped responding.
final class PlayerException extends DfxException {
  const PlayerException(this.reason, String detail) : super(detail);

  final String reason;

  @override
  String get code => 'player_$reason';
}
