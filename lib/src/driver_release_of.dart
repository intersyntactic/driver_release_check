import 'dart:io';

import 'driver_release.dart';
import 'pidfd.dart';

/// The release of whoever is on the other end of [socket], read from its
/// cgroup via `SO_PEERPIDFD`. Null off Linux, or where the kernel calls
/// this needs aren't available (no `SO_PEERPIDFD`, an unreadable `/proc`
/// entry, or a peer process whose cgroup isn't a per-release slice).
Future<DriverRelease?> driverReleaseOf(Socket socket) async {
  final pidfd = pidfdOfSocket(socket);
  if (pidfd == null) return null;
  try {
    final pid = await pidOfPidfd(pidfd);
    if (pid == null) return null;
    final DriverRelease? release;
    try {
      final cgroup = await File('/proc/$pid/cgroup').readAsString();
      release = DriverRelease.parse(cgroup);
    } on FileSystemException {
      return null;
    }
    // TOCTOU guard: the pid could have exited and been reaped between the
    // cgroup read above and here.
    return await pidfdStillNames(pidfd, pid) ? release : null;
  } finally {
    closePidfd(pidfd);
  }
}
