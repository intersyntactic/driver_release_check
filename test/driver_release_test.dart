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
      'Running(childPid) while alive; strictly Exited (a real zombie, '
      'never Reaped) once killed while its parent is still alive and '
      'never reaps it; Reaped only once that parent is gone too',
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

        // Dart's own process manager reaps a direct child on SIGCHLD
        // whether or not anything awaits its exitCode, so a direct
        // `Process.start` child can never be observed as a zombie — the
        // reap always wins the race. `sh` backgrounds the real peer, then
        // execs into `sleep`, which never calls wait() on anything it
        // didn't start waiting for: once the peer is killed, it stays a
        // zombie under `sleep` until `sleep` itself is killed.
        final shell = await Process.start('sh', [
          '-c',
          'dart run test/_pidfd_child.dart ${address.address} & '
              'exec sleep 60',
        ]);
        addTearDown(() => shell.kill(ProcessSignal.sigkill));

        final childLines = shell.stdout
            .transform(const SystemEncoding().decoder)
            .transform(const LineSplitter());
        final childPid = int.parse(await childLines.first);

        final peer = await server.first;
        addTearDown(() => peer.destroy());
        final pidfd = Pidfd.ofSocket(peer);
        expect(pidfd, isNotNull);
        addTearDown(() => pidfd!.close());

        expect(await pidfd!.state(), Running(childPid));

        Process.killPid(childPid, ProcessSignal.sigkill);

        // sleep is still alive and never reaps its background job, so
        // this must land on Exited and stay there — never Reaped, which
        // would mean POLLIN handling is lying about who reaped it.
        PeerState state = const Running(-1);
        final exitedDeadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(exitedDeadline)) {
          state = await pidfd.state();
          if (state is Exited) break;
          expect(
            state,
            isNot(isA<Reaped>()),
            reason: 'sleep never reaps; this pid cannot be gone-for-good yet',
          );
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(state, isA<Exited>());

        // Kill sleep too: the zombie is orphaned and reparented to
        // whichever subreaper (ultimately init) reaps stray children,
        // which should happen promptly.
        shell.kill(ProcessSignal.sigkill);
        await shell.exitCode;

        PeerState finalState = state;
        final reapedDeadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(reapedDeadline)) {
          finalState = await pidfd.state();
          if (finalState is Reaped) break;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(finalState, isA<Reaped>());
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
