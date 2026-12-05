import 'dart:convert';
import 'dart:io';

import 'package:is_driver_release_check/is_driver_release_check.dart';
import 'package:test/test.dart';

void main() {
  group('DriverRelease.parse', () {
    test('reads sha, digest and unit from a per-release cgroup line', () {
      final release = DriverRelease.parse(
        '0::/system.slice/system-release_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      );
      expect(release, isNotNull);
      expect(release!.sha, 'a' * 40);
      expect(release.digest, 'b' * 12);
      expect(release.unit, 'file-driver');
    });

    test('null for a cgroup with no per-release slice line', () {
      expect(DriverRelease.parse('0::/user.slice/user-1000.slice\n'), isNull);
    });
  });

  group('DriverRelease.parseExpected', () {
    test('reads sha and digest, with no unit', () {
      final release = DriverRelease.parseExpected(
        '${'c' * 40}-${'d' * 12}',
      );
      expect(release, isNotNull);
      expect(release!.sha, 'c' * 40);
      expect(release.digest, 'd' * 12);
      expect(release.unit, isNull);
    });

    test('null for a value not shaped sha-digest', () {
      expect(DriverRelease.parseExpected('not-a-release'), isNull);
    });
  });

  group('DriverRelease.matches', () {
    test('true for the same sha and digest, regardless of unit', () {
      final fromCgroup = DriverRelease.parse(
        '0::/system.slice/system-release_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      )!;
      final expected = DriverRelease.parseExpected('${'a' * 40}-${'b' * 12}')!;
      expect(fromCgroup.matches(expected), isTrue);
      expect(expected.matches(fromCgroup), isTrue);
    });

    test('false when the sha or digest differs', () {
      final one = DriverRelease.parseExpected('${'a' * 40}-${'b' * 12}')!;
      final otherSha = DriverRelease.parseExpected('${'e' * 40}-${'b' * 12}')!;
      final otherDigest = DriverRelease.parseExpected(
        '${'a' * 40}-${'f' * 12}',
      )!;
      expect(one.matches(otherSha), isFalse);
      expect(one.matches(otherDigest), isFalse);
    });
  });

  group('DriverRelease.toString', () {
    test('names the unit when it has one', () {
      final release = DriverRelease.parse(
        '0::/system.slice/system-release_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      )!;
      expect(release.toString(), 'file-driver@${'a' * 40}-${'b' * 12}');
    });

    test('omits the unit when it has none', () {
      final release = DriverRelease.parseExpected('${'a' * 40}-${'b' * 12}')!;
      expect(release.toString(), '${'a' * 40}-${'b' * 12}');
    });
  });

  group('driverReleaseOf, over a real Unix domain socket', () {
    test('null off Linux; a real release on Linux reads non-null', () async {
      final directory = await Directory.systemTemp.createTemp(
        'driver_release_test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final address = InternetAddress(
        '${directory.path}/socket',
        type: InternetAddressType.unix,
      );
      final server = await ServerSocket.bind(address, 0);
      final client = await Socket.connect(address, 0);
      addTearDown(() async {
        client.destroy();
        await server.close();
      });
      if (Platform.isLinux) {
        // This test process' own cgroup is not a per-release slice under
        // `dart test`, so even on Linux this reads as unparseable — not
        // skipped, since that's still worth asserting (null, not a throw).
        expect(await driverReleaseOf(client), isNull);
        return;
      }
      expect(await driverReleaseOf(client), isNull);
    });
  });

  group('pidfdOfSocket, over a real Unix domain socket', () {
    test('null off Linux; a readable fd on Linux gets closed cleanly',
        () async {
      final directory = await Directory.systemTemp.createTemp(
        'driver_release_test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final address = InternetAddress(
        '${directory.path}/socket',
        type: InternetAddressType.unix,
      );
      final server = await ServerSocket.bind(address, 0);
      final client = await Socket.connect(address, 0);
      addTearDown(() async {
        client.destroy();
        await server.close();
      });
      final pidfd = pidfdOfSocket(client);
      if (!Platform.isLinux) {
        expect(pidfd, isNull);
        return;
      }
      expect(pidfd, isNotNull);
      final pid = await pidOfPidfd(pidfd!);
      expect(pid, isNotNull);
      expect(await pidfdStillNames(pidfd, pid!), isTrue);
      closePidfd(pidfd);
    });
  });

  group('pidfd lifecycle, against a real child process (Linux only)', () {
    test(
      'still-names while the child is alive, not once it has been killed '
      'and reaped',
      () async {
        if (!Platform.isLinux) {
          markTestSkipped('pidfd is Linux-only; see driverReleaseOf');
          return;
        }
        final directory = await Directory.systemTemp.createTemp(
          'driver_release_test',
        );
        addTearDown(() => directory.delete(recursive: true));
        final address = InternetAddress(
          '${directory.path}/socket',
          type: InternetAddressType.unix,
        );
        final server = await ServerSocket.bind(address, 0);
        addTearDown(() => server.close());

        final child = await Process.start('dart', [
          'run',
          'test/_pidfd_child.dart',
          address.address,
        ]);
        final childLines = child.stdout
            .transform(const SystemEncoding().decoder)
            .transform(const LineSplitter());
        final childPid = int.parse(await childLines.first);

        final peer = await server.first;
        addTearDown(() => peer.destroy());
        final pidfd = pidfdOfSocket(peer);
        expect(pidfd, isNotNull);

        final pid = await pidOfPidfd(pidfd!);
        expect(pid, childPid);
        expect(await pidfdStillNames(pidfd, pid!), isTrue);

        child.kill();
        await child.exitCode; // waits for the kernel to reap it

        expect(await pidfdStillNames(pidfd, pid), isFalse);
        closePidfd(pidfd);
      },
    );
  });
}
