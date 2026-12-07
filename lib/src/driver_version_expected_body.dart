import 'dart:convert';
import 'dart:typed_data';

import 'package:is_logbook_format/is_logbook_format.dart';

import 'body_lines.dart';
import 'driver_version.dart';

/// The body of the logbook's `driver-version-expected` entry:
/// `pool <name>` and `version <sha>-<digest>`, and nothing else.
final class DriverVersionExpectedBody {
  /// Drops [version]'s unit, which the wire can't carry, so a body always
  /// equals what it parses back as.
  DriverVersionExpectedBody(this.pool, DriverVersion version)
    : version = version.withoutUnit;

  final DriverPoolName pool;

  /// The version the pool's drivers must run; never has a unit.
  final DriverVersion version;

  static const _pool = 'pool ';
  static const _version = 'version ';

  /// [body] read back; null unless it is exactly the two lines.
  static DriverVersionExpectedBody? parse(Uint8List body) {
    final (poolLine, afterPool) = firstLine(body);
    final (versionLine, afterVersion) = firstLine(afterPool);
    if (poolLine == null ||
        versionLine == null ||
        afterVersion.isNotEmpty ||
        !poolLine.startsWith(_pool) ||
        !versionLine.startsWith(_version)) {
      return null;
    }
    return switch ((
      DriverPoolName.parse(poolLine.substring(_pool.length)),
      DriverVersion.parseExpected(versionLine.substring(_version.length)),
    )) {
      (final pool?, final version?) => DriverVersionExpectedBody(pool, version),
      _ => null,
    };
  }

  Uint8List encode() => ascii.encode(
    '$_pool${pool.name}\n'
    '$_version${version.sha.value}-${version.digest.value}\n',
  );

  @override
  bool operator ==(Object other) =>
      other is DriverVersionExpectedBody &&
      other.pool == pool &&
      other.version == version;

  @override
  int get hashCode => Object.hash(pool, version);
}
