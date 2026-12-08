import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:isolate';

import 'package:is_driver_version_check/is_driver_version_check.dart';
import 'package:is_driver_version_check/src/peer_state.dart'
    show peerStateFromKernel;
import 'package:test/test.dart';

Matcher _running(int pid) =>
    isA<Running>().having((running) => running.pid, 'pid', pid);

/// Skips only off Linux, never on an unsupported Linux: there these tests
/// fail, so a broken [Pidfd.isSupported] can't quietly turn them into skips.
bool _skipOffLinux() {
  if (Platform.isLinux) return false;
  markTestSkipped('Pidfd is Linux-only');
  return true;
}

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

  group('DriverVersion.parse', () {
    test('reads sha, digest and unit from a per-version cgroup line', () {
      final version = DriverVersion.parse(
        '0::/system.slice/system-version_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      );
      expect(version, isNotNull);
      expect(version!.sha, CommitSha.parse('a' * 40));
      expect(version.digest, ConfigDigest.parse('b' * 12));
      expect(
        version.unit,
        UnitName.parse('intersyntactic-file-driver.service'),
      );
    });

    test('reads a template instance under intersyntactic.slice', () {
      // A running suit unit's own line, with release_ renamed to version_.
      final version = DriverVersion.parse(
        '0::/intersyntactic.slice/intersyntactic-version_'
        'f10244e117b652508637b28b2dd557283e10b00f_d349bdda88bc.slice/'
        'file-driver@suit-1.service\n',
      );
      expect(version, isNotNull);
      expect(
        version!.sha,
        CommitSha.parse('f10244e117b652508637b28b2dd557283e10b00f'),
      );
      expect(version.digest, ConfigDigest.parse('d349bdda88bc'));
      expect(version.unit, UnitName.parse('file-driver@suit-1.service'));
    });

    test('null for a cgroup with no per-version slice line', () {
      expect(DriverVersion.parse('0::/user.slice/user-1000.slice\n'), isNull);
    });

    test('null for a slice not directly under system or intersyntactic, '
        'a stem that is not its parent, or a unit not directly inside', () {
      final v = 'version_${'a' * 40}_${'b' * 12}.slice';
      for (final bad in [
        '0::/system.slice/system-release_${'a' * 40}_${'b' * 12}.slice/'
            'intersyntactic-file-driver.service',
        '0::/intersyntactic.slice/intersyntactic-release_'
            '${'a' * 40}_${'b' * 12}.slice/file-driver@suit-1.service',
        '0::/system.slice/intersyntactic-$v/file-driver@suit-1.service',
        '0::/intersyntactic.slice/system-$v/file-driver@suit-1.service',
        '0::/user.slice/user-$v/x.service',
        '0::/user.slice/user-1001.slice/user@1001.service/app.slice/'
            'app-$v/x.service',
        '0::/user.slice/user-1001.slice/user@1001.service/system.slice/'
            'system-$v/x.service',
        '0::/x.slice/system.slice/system-$v/x.service',
        '0::/system.slice/system-$v/x.service/sub',
        '0::/system.slice/system-$v/x.scope',
        '0::/system.slice/system-$v/file-driver@.service',
        '0::/system.slice/system-$v/a@b@c.service',
        '0::/system.slice/system-$v/File-Driver.service',
      ]) {
        expect(DriverVersion.parse('$bad\n'), isNull, reason: bad);
      }
    });
  });

  group('UnitName.parse', () {
    test('reads a plain service and a template instance, whole', () {
      for (final good in [
        'intersyntactic-web-driver.service',
        'file-driver@suit-3.service',
      ]) {
        expect(UnitName.parse(good)?.value, good);
      }
    });

    test('null without .service, with an empty instance, or other chars', () {
      for (final bad in [
        'file-driver',
        'file-driver@suit-3',
        'file-driver@.service',
        'file-driver@suit-3.service\n',
        'File-driver.service',
        'a_b.service',
        'x.slice',
        '',
      ]) {
        expect(UnitName.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('DriverVersion.parseExpected', () {
    test('reads sha and digest, with no unit', () {
      final version = DriverVersion.parseExpected('${'c' * 40}-${'d' * 12}');
      expect(version, isNotNull);
      expect(version!.sha, CommitSha.parse('c' * 40));
      expect(version.digest, ConfigDigest.parse('d' * 12));
      expect(version.unit, isNull);
    });

    test('null for a value not shaped sha-digest', () {
      expect(DriverVersion.parseExpected('not-a-version'), isNull);
    });
  });

  group('DriverVersion ==', () {
    final cgroup =
        '0::/system.slice/system-version_${'a' * 40}_${'b' * 12}'
        '.slice/intersyntactic-file-driver.service\n';

    test('two parses of the same text are equal, with equal hashes', () {
      final one = DriverVersion.parse(cgroup)!;
      final two = DriverVersion.parse(cgroup)!;
      expect(one, two);
      expect(one.hashCode, two.hashCode);
      expect({one, two}, hasLength(1));
    });

    test('compares unit, unlike matches', () {
      final withUnit = DriverVersion.parse(cgroup)!;
      final withoutUnit = DriverVersion.parseExpected(
        '${'a' * 40}-${'b' * 12}',
      )!;
      expect(withUnit.matches(withoutUnit), isTrue);
      expect(withUnit, isNot(withoutUnit));
    });
  });

  group('DriverVersion.matches', () {
    test('true for the same sha and digest, regardless of unit', () {
      final fromCgroup = DriverVersion.parse(
        '0::/system.slice/system-version_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      )!;
      final expected = DriverVersion.parseExpected('${'a' * 40}-${'b' * 12}')!;
      expect(fromCgroup.matches(expected), isTrue);
      expect(expected.matches(fromCgroup), isTrue);
    });

    test('false when the sha or digest differs', () {
      final one = DriverVersion.parseExpected('${'a' * 40}-${'b' * 12}')!;
      final otherSha = DriverVersion.parseExpected('${'e' * 40}-${'b' * 12}')!;
      final otherDigest = DriverVersion.parseExpected(
        '${'a' * 40}-${'f' * 12}',
      )!;
      expect(one.matches(otherSha), isFalse);
      expect(one.matches(otherDigest), isFalse);
    });
  });

  group('DriverVersion.toString', () {
    test('names the unit when it has one', () {
      final version = DriverVersion.parse(
        '0::/system.slice/system-version_'
        '${'a' * 40}_${'b' * 12}.slice/intersyntactic-file-driver.service\n',
      )!;
      expect(
        version.toString(),
        '${'a' * 40}-${'b' * 12} in intersyntactic-file-driver.service',
      );
    });

    test('omits the unit when it has none', () {
      final version = DriverVersion.parseExpected('${'a' * 40}-${'b' * 12}')!;
      expect(version.toString(), '${'a' * 40}-${'b' * 12}');
    });
  });

  group('Pidfd.isSupported', () {
    test('false off Linux', () {
      if (!Platform.isLinux) expect(Pidfd.isSupported, isFalse);
    });
    test('true on linux_x64, the CI runner', () {
      if (Abi.current() == Abi.linuxX64) expect(Pidfd.isSupported, isTrue);
    });
  });

  group('peerStateFromKernel', () {
    String fdinfo(String pidLine) =>
        'pos:\t0\nflags:\t02000002\nmnt_id:\t15\nino:\t1234\n'
        '$pidLine\nNSpid:\t42\n';

    test('Running(pid) for a positive pid without POLLIN', () {
      expect(
        peerStateFromKernel(exited: false, fdinfo: fdinfo('Pid:\t42')),
        _running(42),
      );
    });
    test('Exited for a positive pid with POLLIN (a zombie)', () {
      expect(
        peerStateFromKernel(exited: true, fdinfo: fdinfo('Pid:\t42')),
        isA<Exited>(),
      );
    });
    test('Reaped only for Pid -1 with POLLIN', () {
      expect(
        peerStateFromKernel(exited: true, fdinfo: fdinfo('Pid:\t-1')),
        isA<Reaped>(),
      );
    });
    test('Pid -1 without POLLIN is inconsistent, never Reaped', () {
      expect(
        peerStateFromKernel(exited: false, fdinfo: fdinfo('Pid:\t-1')),
        const Unobservable(UnobservableCause.inconsistentReadings),
      );
    });
    test('Pid 0 is outside this pid namespace, never Reaped', () {
      for (final exited in [false, true]) {
        expect(
          peerStateFromKernel(exited: exited, fdinfo: fdinfo('Pid:\t0')),
          const Unobservable(UnobservableCause.outsidePidNamespace),
        );
      }
    });
    test('a missing or unparseable Pid line is never Reaped', () {
      for (final exited in [false, true]) {
        expect(
          peerStateFromKernel(exited: exited, fdinfo: fdinfo('')),
          const Unobservable(UnobservableCause.pidLineMissing),
        );
        expect(
          peerStateFromKernel(exited: exited, fdinfo: fdinfo('Pid:\tx')),
          const Unobservable(UnobservableCause.pidLineMissing),
        );
      }
    });
    test('a negative pid other than -1 is inconsistent', () {
      expect(
        peerStateFromKernel(exited: true, fdinfo: fdinfo('Pid:\t-2')),
        const Unobservable(UnobservableCause.inconsistentReadings),
      );
    });
  });

  group('driverVersionOf, over a real Unix domain socket', () {
    test(
      'Unsupported off Linux; NotAVersionSlice for this test process\' '
      'own cgroup on Linux (not a per-version slice under `dart test`)',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'driver_version_test',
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
        final read = driverVersionOf(client);
        if (!Platform.isLinux) {
          expect(read, isA<Unsupported>());
          return;
        }
        expect(read, isA<NotAVersionSlice>());
      },
    );
  });

  group('Pidfd lifecycle, against a real child process (Linux only)', () {
    test('Running(childPid) while alive; strictly Exited (a real zombie, '
        'never Reaped) once killed while its parent is still alive and '
        'never reaps it; Reaped only once that parent is gone too', () async {
      if (_skipOffLinux()) return;
      final directory = await Directory.systemTemp.createTemp(
        'driver_version_test',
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
      // The socket path goes in as $1, never into the script text, so a
      // space or shell metacharacter in TMPDIR stays part of the path.
      final shell = await Process.start('sh', [
        '-c',
        r'dart run test/_pidfd_child.dart "$1" & exec sleep 60',
        'sh',
        address.address,
      ]);
      addTearDown(() => shell.kill(ProcessSignal.sigkill));

      final childLines = shell.stdout
          .transform(const SystemEncoding().decoder)
          .transform(const LineSplitter());
      final childPid = int.parse(await childLines.first);

      final peer = await server.first;
      addTearDown(() => peer.destroy());
      final opened = Pidfd.ofSocket(peer);
      if (opened is! PeerPidfdOpened) fail('ofSocket gave $opened');
      final pidfd = opened.pidfd;
      addTearDown(pidfd.close);

      expect(pidfd.state(), _running(childPid));

      Process.killPid(childPid, ProcessSignal.sigkill);

      // sleep is still alive and never reaps its background job, so
      // this must land on Exited and stay there — never Reaped, which
      // would mean POLLIN handling is lying about who reaped it.
      PeerState state = pidfd.state();
      final exitedDeadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(exitedDeadline)) {
        state = pidfd.state();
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
        finalState = pidfd.state();
        if (finalState is Reaped) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(finalState, isA<Reaped>());
    });

    test('close() is idempotent, and every method throws StateError '
        'after close', () async {
      if (_skipOffLinux()) return;
      final directory = await Directory.systemTemp.createTemp(
        'driver_version_test',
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
      final opened = Pidfd.ofSocket(client);
      if (opened is! PeerPidfdOpened) fail('ofSocket gave $opened');
      final pidfd = opened.pidfd;
      pidfd.close();
      pidfd.close(); // idempotent: must not throw
      expect(pidfd.state, throwsStateError);
    });

    test(
      'a SendPort refuses a Pidfd, so no other isolate can own its fd',
      () async {
        if (_skipOffLinux()) return;
        final directory = await Directory.systemTemp.createTemp(
          'driver_version_test',
        );
        addTearDown(() => directory.delete(recursive: true));
        final address = InternetAddress(
          '${directory.path}/socket',
          type: InternetAddressType.unix,
        );
        final server = await ServerSocket.bind(address, 0);
        final client = await Socket.connect(address, 0);
        final port = ReceivePort();
        addTearDown(() async {
          port.close();
          client.destroy();
          await server.close();
        });
        final opened = Pidfd.ofSocket(client);
        if (opened is! PeerPidfdOpened) fail('ofSocket gave $opened');
        final pidfd = opened.pidfd;
        addTearDown(pidfd.close);
        expect(() => port.sendPort.send(pidfd), throwsArgumentError);
      },
    );
  });
}
