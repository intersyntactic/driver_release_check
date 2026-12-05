import 'dart:convert';
import 'dart:typed_data';

import 'package:is_driver_release_check/is_driver_release_check.dart';
import 'package:is_logbook_format/is_logbook_format.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';
import 'package:test/test.dart';

void main() {
  final pool = DriverPoolName.parse('web-request')!;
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

  group('DriverReleaseExpectedBody', () {
    final id = '${'a' * 40}-${'b' * 12}';
    final release = DriverRelease.parseExpected(id)!;

    test('is exactly the pool and release lines, read back', () {
      final body = DriverReleaseExpectedBody(pool, release).encode();
      expect(utf8.decode(body), 'pool web-request\nrelease $id\n');
      final read = DriverReleaseExpectedBody.parse(body)!;
      expect(read, DriverReleaseExpectedBody(pool, release));
      expect(read.hashCode, DriverReleaseExpectedBody(pool, release).hashCode);
      expect(read.release.unit, isNull);
    });

    test('never writes a unit, even for a release read from a cgroup', () {
      final observed = DriverRelease.parse(
        '0::/system.slice/system-release_${'a' * 40}_${'b' * 12}.slice/'
        'intersyntactic-web-request-driver.service',
      )!;
      expect(observed.unit, isNotNull);
      final body = DriverReleaseExpectedBody(pool, observed);
      expect(body.release.unit, isNull);
      expect(utf8.decode(body.encode()), 'pool web-request\nrelease $id\n');
      expect(DriverReleaseExpectedBody.parse(body.encode()), body);
    });

    test('refuses extra lines, a bad release and a bad pool', () {
      for (final bad in [
        'pool web-request\nrelease $id\nmore\n',
        'pool web-request\nrelease ${'a' * 40}\n',
        'pool a b\nrelease $id\n',
        'release $id\npool web-request\n',
        'pool web-request\nrelease $id',
        'zzzzzweb-request\nrelease $id\n',
        'pool web-request\nzzzzzzzz$id\n',
        'pool wéb-request\nrelease $id\n',
      ]) {
        expect(
          DriverReleaseExpectedBody.parse(bytes(bad)),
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
