import 'dart:convert';
import 'dart:typed_data';

import 'package:is_logbook_format/is_logbook_format.dart';

import 'body_lines.dart';
import 'driver_release.dart';

/// The body of the logbook's `driver-release-expected` entry:
/// `pool <name>` and `release <sha>-<digest>`, and nothing else.
final class DriverReleaseExpectedBody {
  /// Drops [release]'s unit, which the wire can't carry, so a body always
  /// equals what it parses back as.
  DriverReleaseExpectedBody(this.pool, DriverRelease release)
    : release = release.withoutUnit;

  final DriverPoolName pool;

  /// The release the pool's drivers must run; never has a unit.
  final DriverRelease release;

  static const _pool = 'pool ';
  static const _release = 'release ';

  /// [body] read back; null unless it is exactly the two lines.
  static DriverReleaseExpectedBody? parse(Uint8List body) {
    final (poolLine, afterPool) = firstLine(body);
    final (releaseLine, afterRelease) = firstLine(afterPool);
    if (poolLine == null ||
        releaseLine == null ||
        afterRelease.isNotEmpty ||
        !poolLine.startsWith(_pool) ||
        !releaseLine.startsWith(_release)) {
      return null;
    }
    return switch ((
      DriverPoolName.parse(poolLine.substring(_pool.length)),
      DriverRelease.parseExpected(releaseLine.substring(_release.length)),
    )) {
      (final pool?, final release?) => DriverReleaseExpectedBody(pool, release),
      _ => null,
    };
  }

  Uint8List encode() => ascii.encode(
    '$_pool${pool.name}\n'
    '$_release${release.sha.value}-${release.digest.value}\n',
  );

  @override
  bool operator ==(Object other) =>
      other is DriverReleaseExpectedBody &&
      other.pool == pool &&
      other.release == release;

  @override
  int get hashCode => Object.hash(pool, release);
}
