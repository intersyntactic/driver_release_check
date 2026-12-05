import 'dart:convert';
import 'dart:io';

import 'package:is_driver_release_check/is_driver_release_check.dart';
import 'package:test/test.dart';

void main() {
  group('CommitSha.parse', () {
    test('reads 40 lowercase hex digits', () {
      expect(CommitSha.parse('a' * 40), isNotNull);
    });
    test('null for the wrong length or non-hex characters', () {
      expect(CommitSha.parse('a' * 39), isNull);
      expect(CommitSha.parse('g' * 40), isNull);
    });
  });

  group('ConfigDigest.parse', () {
    test('reads 12 lowercase hex digits', () {
      expect(ConfigDigest.parse('b' * 12), isNotNull);
    });
    test('null for the wrong length or non-hex characters', () {
      expect(ConfigDigest.parse('b' * 11), isNull);
      expect(ConfigDigest.parse('g' * 12), isNull);
    });
  });

  group('DriverRelease.parse', () {
    test('reads sha, digest and unit from a per-release cgroup line', () {
      final release = DriverRelease.parse(
        '0::/system.slice/system-release_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      );
      expect(release, isNotNull);
      expect(release!.sha, CommitSha.parse('a' * 40));
      expect(release.digest, ConfigDigest.parse('b' * 12));
      expect(release.unit, UnitName.parse('file-driver'));
    });

    test('null for a cgroup with no per-release slice line', () {
      expect(DriverRelease.parse('0::/user.slice/user-1000.slice\n'), isNull);
    });
  });

  group('DriverRelease.parseExpected', () {
    test('reads sha and digest, with no unit', () {
      final release = DriverRelease.parseExpected('${'c' * 40}-${'d' * 12}');
      expect(release, isNotNull);
      expect(release!.sha, CommitSha.parse('c' * 40));
      expect(release.digest, ConfigDigest.parse('d' * 12));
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

  group('Pidfd.isSupported', () {
    test('false off Linux', () {
      if (!Platform.isLinux) expect(Pidfd.isSupported, isFalse);
    });
  });

  group('driverReleaseOf, over a real Unix domain socket', () {
    test(
      'Unsupported off Linux; NotAReleaseSlice for this test process\' '
      'own cgroup on Linux (not a per-release slice under `dart test`)',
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
        final read = await driverReleaseOf(client);
        if (!Platform.isLinux) {
          expect(read, isA<Unsupported>());
          return;
        }
        expect(read, isA<NotAReleaseSlice>());
      },
    );
  });

  group('Pidfd lifecycle, against a real child process (Linux only)', () {
    test(
      'Running(childPid) while alive, never Running again once killed, '
      'settling at Reaped once the kernel has recycled its pid '
      '(reporting any zombie window along the way as Exited, not '
      'Running or Reaped)',
      () async {
        if (!Platform.isLinux || !Pidfd.isSupported) {
          markTestSkipped('Pidfd is Linux-only; see Pidfd.isSupported');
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
        final pidfd = Pidfd.ofSocket(peer);
        expect(pidfd, isNotNull);
        addTearDown(() => pidfd!.close());

        expect(await pidfd!.state(), Running(childPid));

        child.kill();
        final exitCode = child.exitCode; // not awaited yet: don't force a reap

        final seen = <PeerState>[];
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          final state = await pidfd.state();
          seen.add(state);
          if (state is Reaped) break;
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await exitCode; // now let the kernel finish reaping, for cleanup

        expect(seen, isNotEmpty);
        expect(seen.last, isA<Reaped>());
        for (final state in seen) {
          expect(
            state,
            anyOf(equals(Running(childPid)), isA<Exited>(), isA<Reaped>()),
            reason: 'never a different pid, never a crash',
          );
        }
        // Once gone, never reported as running again.
        final firstGone = seen.indexWhere((s) => s is! Running);
        if (firstGone != -1) {
          expect(
            seen.skip(firstGone).any((s) => s is Running),
            isFalse,
            reason: 'no flapping back to Running once exited or reaped',
          );
        }
      },
    );

    test(
      'close() is idempotent, and every method throws StateError '
      'after close',
      () async {
        if (!Platform.isLinux || !Pidfd.isSupported) {
          markTestSkipped('Pidfd is Linux-only; see Pidfd.isSupported');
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
        final client = await Socket.connect(address, 0);
        addTearDown(() async {
          client.destroy();
          await server.close();
        });
        final pidfd = Pidfd.ofSocket(client)!;
        pidfd.close();
        pidfd.close(); // idempotent: must not throw
        await expectLater(pidfd.state(), throwsStateError);
      },
    );
  });
}
