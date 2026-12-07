import 'dart:convert';
import 'dart:typed_data';

import 'package:is_driver_version_check/is_driver_version_check.dart';
import 'package:is_logbook_format/is_logbook_format.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';
import 'package:test/test.dart';

void main() {
  final driver = DriverName.parse('web-request')!;
  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

  group('TakeNonce', () {
    test('is sixteen bytes, read back from its hex', () {
      final n = TakeNonce.generate();
      expect(n.bytes.length, TakeNonce.length);
      expect(TakeNonce.parse(n.hex), n);
    });

    test('refuses hex of the wrong length or case', () {
      for (final bad in ['', 'ab', 'A' * 32, 'g' * 32, '0' * 34]) {
        expect(TakeNonce.parse(bad), isNull, reason: bad);
      }
    });

    test('changing the bytes it hands out leaves it unchanged', () {
      final n = TakeNonce.parse('0' * 32)!;
      n.bytes[0] = 0xff;
      expect(n.hex, '0' * 32);
    });
  });

  group('DriverVersionExpectedBody', () {
    final id = '${'a' * 40}-${'b' * 12}';
    final version = DriverVersion.parseExpected(id)!;

    test('is exactly the driver and version lines, read back', () {
      final body = DriverVersionExpectedBody(driver, version).encode();
      expect(utf8.decode(body), 'driver web-request\nversion $id\n');
      final read = DriverVersionExpectedBody.parse(body)!;
      expect(read, DriverVersionExpectedBody(driver, version));
      expect(
        read.hashCode,
        DriverVersionExpectedBody(driver, version).hashCode,
      );
      expect(read.version.unit, isNull);
    });

    test('never writes a unit, even for a version read from a cgroup', () {
      final observed = DriverVersion.parse(
        '0::/system.slice/system-version_${'a' * 40}_${'b' * 12}.slice/'
        'intersyntactic-web-request-driver.service',
      )!;
      expect(observed.unit, isNotNull);
      final body = DriverVersionExpectedBody(driver, observed);
      expect(body.version.unit, isNull);
      expect(utf8.decode(body.encode()), 'driver web-request\nversion $id\n');
      expect(DriverVersionExpectedBody.parse(body.encode()), body);
    });

    test('refuses extra lines, a bad version and a bad driver', () {
      for (final bad in [
        'driver web-request\nversion $id\nmore\n',
        'driver web-request\nversion ${'a' * 40}\n',
        'driver a b\nversion $id\n',
        'version $id\ndriver web-request\n',
        'driver web-request\nversion $id',
        'zzzzzzzweb-request\nversion $id\n',
        'driver web-request\nzzzzzzzz$id\n',
        'driver wéb-request\nversion $id\n',
        'driver web-request\nrelease $id\n',
        'pool web-request\nversion $id\n',
      ]) {
        expect(
          DriverVersionExpectedBody.parse(bytes(bad)),
          isNull,
          reason: bad,
        );
      }
    });
  });

  group('TakeBody', () {
    final nonce = TakeNonce.generate();
    final user = UserId.parse(1001)!;

    test('is exactly the user and nonce lines, read back', () {
      final body = TakeBody(user, nonce).encode();
      expect(utf8.decode(body), 'user 1001\nnonce ${nonce.hex}\n');
      final read = TakeBody.parse(body)!;
      expect(read, TakeBody(user, nonce));
      expect(read.hashCode, TakeBody(user, nonce).hashCode);
      expect(read, isNot(TakeBody(user, TakeNonce.generate())));
    });

    test('refuses extra lines, a refused uid and a missing newline', () {
      for (final bad in [
        'user 1001\nnonce ${nonce.hex}\nmore\n',
        'user 65534\nnonce ${nonce.hex}\n',
        'user 01001\nnonce ${nonce.hex}\n',
        'user 1001\nnonce ${nonce.hex}',
        'nonce ${nonce.hex}\nuser 1001\n',
        'user 1001\r\nnonce ${nonce.hex}\n',
        'xxxxx1001\nnonce ${nonce.hex}\n',
        'user 1001\nxxxxxx${nonce.hex}\n',
        'user 1001\nnonce ${nonce.hex}é\n',
      ]) {
        expect(TakeBody.parse(bytes(bad)), isNull, reason: bad);
      }
    });
  });
}
