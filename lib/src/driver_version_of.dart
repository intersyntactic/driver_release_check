import 'dart:io';

import 'driver_version.dart';
import 'peer_state.dart';
import 'pidfd.dart';

/// What reading a driver's version off a connected socket found:
/// [VersionRead] on success, or one of four reasons it wasn't. A caller
/// refuses on every one of the four; which one it got is for the log.
sealed class DriverVersionRead {
  const DriverVersionRead();
}

final class VersionRead extends DriverVersionRead {
  const VersionRead(this.version);
  final DriverVersion version;
}

/// This machine can't check at all: off Linux, on an ABI
/// [Pidfd.isSupported] hasn't been checked against, or on a kernel without
/// `SO_PEERPIDFD`.
final class Unsupported extends DriverVersionRead {
  const Unsupported();
}

/// Checked, and the peer's opened pidfd says it is gone: it had exited or
/// been reaped, or it exited between the cgroup read and the re-check that
/// follows it (when its pid may already name something else).
final class PeerGone extends DriverVersionRead {
  const PeerGone();
}

/// Checked, but the kernel's answer couldn't be read: the peer's pidfd
/// couldn't be opened (the fd table full, no peer credentials, and so on),
/// its state was [Unobservable], or it was still running but its cgroup
/// file couldn't be read. Not evidence the peer is gone.
final class PeerUnobservable extends DriverVersionRead {
  const PeerUnobservable();
}

/// Checked, read the cgroup of a peer still running after the read, but
/// it isn't shaped like a per-version slice: a process not started that
/// way, not a parsing failure to retry.
final class NotAVersionSlice extends DriverVersionRead {
  const NotAVersionSlice();
}

/// The version of whoever is on the other end of [socket], read from its
/// cgroup via `SO_PEERPIDFD`. Synchronous, like [Pidfd.state], so the
/// pidfd stays open and unshared between its reads.
DriverVersionRead driverVersionOf(Socket socket) {
  final Pidfd pidfd;
  switch (Pidfd.ofSocket(socket)) {
    case PeerPidfdUnsupported():
      return const Unsupported();
    case PeerPidfdUnreadable():
      return const PeerUnobservable();
    case PeerPidfdOpened(pidfd: final opened):
      pidfd = opened;
  }
  try {
    final int pid;
    switch (pidfd.state()) {
      case Running(pid: final running):
        pid = running;
      case Exited() || Reaped():
        return const PeerGone();
      case Unobservable():
        return const PeerUnobservable();
    }
    String? cgroup;
    try {
      cgroup = File('/proc/$pid/cgroup').readAsStringSync();
    } on FileSystemException {
      cgroup = null;
    }
    // Nothing read above counts until the pidfd confirms the same process
    // still holds that pid: it could have exited, and the pid been reused,
    // in between.
    switch (pidfd.state()) {
      case Running(pid: final still) when still == pid:
        break;
      case Running() || Exited() || Reaped():
        return const PeerGone();
      case Unobservable():
        return const PeerUnobservable();
    }
    if (cgroup == null) return const PeerUnobservable();
    final version = DriverVersion.parse(cgroup);
    return version == null ? const NotAVersionSlice() : VersionRead(version);
  } finally {
    pidfd.close();
  }
}
