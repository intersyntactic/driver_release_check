import 'dart:io';

import 'driver_release.dart';
import 'pidfd.dart';

/// What reading a driver's release off a connected socket found:
/// [ReleaseRead] on success, or one of three distinct reasons it wasn't —
/// never merged into a single null, which couldn't tell "this machine
/// can't check" ([Unsupported]) apart from "checked, and the peer or its
/// cgroup wasn't readable" ([PeerGone]) or "checked, and the peer's
/// cgroup isn't shaped like a per-release slice at all" ([NotAReleaseSlice]).
/// A caller refuses in all three non-[ReleaseRead] cases, but a logbook
/// wanting to tell a misconfigured machine apart from a gone peer reads
/// which one it got.
sealed class DriverReleaseRead {
  const DriverReleaseRead();
}

final class ReleaseRead extends DriverReleaseRead {
  const ReleaseRead(this.release);
  final DriverRelease release;
}

/// This machine can't check at all: off Linux, or on a Linux architecture
/// [Pidfd.isSupported] hasn't been verified against.
final class Unsupported extends DriverReleaseRead {
  const Unsupported();
}

/// Checked, and failed: the peer's pidfd couldn't be read, the peer had
/// already exited or been reaped by the time its cgroup was checked, or
/// it exited between the cgroup read and the pidfd re-check (the TOCTOU
/// guard — the pid could have been recycled for something else in that
/// window).
final class PeerGone extends DriverReleaseRead {
  const PeerGone();
}

/// Checked, read a cgroup, but it isn't shaped like a per-release slice —
/// a process not started that way, not a parsing failure to retry.
final class NotAReleaseSlice extends DriverReleaseRead {
  const NotAReleaseSlice();
}

/// The release of whoever is on the other end of [socket], read from its
/// cgroup via `SO_PEERPIDFD`.
Future<DriverReleaseRead> driverReleaseOf(Socket socket) async {
  if (!Pidfd.isSupported) return const Unsupported();
  final pidfd = Pidfd.ofSocket(socket);
  if (pidfd == null) return const PeerGone();
  try {
    final pid = switch (await pidfd.state()) {
      Running(:final pid) => pid,
      Exited() || Reaped() => null,
    };
    if (pid == null) return const PeerGone();
    final DriverRelease? release;
    try {
      final cgroup = await File('/proc/$pid/cgroup').readAsString();
      release = DriverRelease.parse(cgroup);
    } on FileSystemException {
      return const PeerGone();
    }
    if (release == null) return const NotAReleaseSlice();
    // TOCTOU guard: the peer could have exited and its pid been recycled
    // between the cgroup read above and here.
    final still = switch (await pidfd.state()) {
      Running(pid: final p) => p == pid,
      Exited() || Reaped() => false,
    };
    return still ? ReleaseRead(release) : const PeerGone();
  } finally {
    pidfd.close();
  }
}
