import 'dart:convert';
import 'dart:typed_data';

import 'package:is_logbook_format/is_logbook_format.dart';

import 'body_lines.dart';
import 'driver_version.dart';

/// The body of the logbook's `driver-version-expected` entry:
/// `driver <name>` and `version <sha>-<digest>`, and nothing else.
final class DriverVersionExpectedBody {
  /// Drops [version]'s unit, which the wire can't carry, so a body always
  /// equals what it parses back as.
  DriverVersionExpectedBody(this.driver, DriverVersion version)
    : version = version.withoutUnit;

  final DriverName driver;

  /// The version the driver's processes must run; never has a unit.
  final DriverVersion version;

  static const _driver = 'driver ';
  static const _version = 'version ';

  /// [body] read back; null unless it is exactly the two lines.
  static DriverVersionExpectedBody? parse(Uint8List body) {
    final (driverLine, afterDriver) = firstLine(body);
    final (versionLine, afterVersion) = firstLine(afterDriver);
    if (driverLine == null ||
        versionLine == null ||
        afterVersion.isNotEmpty ||
        !driverLine.startsWith(_driver) ||
        !versionLine.startsWith(_version)) {
      return null;
    }
    return switch ((
      DriverName.parse(driverLine.substring(_driver.length)),
      DriverVersion.parseExpected(versionLine.substring(_version.length)),
    )) {
      (final driver?, final version?) => DriverVersionExpectedBody(
        driver,
        version,
      ),
      _ => null,
    };
  }

  Uint8List encode() => ascii.encode(
    '$_driver${driver.name}\n'
    '$_version${version.sha.value}-${version.digest.value}\n',
  );

  @override
  bool operator ==(Object other) =>
      other is DriverVersionExpectedBody &&
      other.driver == driver &&
      other.version == version;

  @override
  int get hashCode => Object.hash(driver, version);
}
