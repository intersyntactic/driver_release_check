/// What a pidfd says about the process it names, from the kernel alone.
///
/// Two kernel readings decide it: whether `poll` reports `POLLIN` on the
/// pidfd (the process has exited), and the `Pid:` line of the pidfd's
/// `/proc/self/fdinfo` entry. That line reads the process's pid in this
/// pid namespace while its task exists (a zombie included), `0` while it
/// exists but is not visible from this namespace, and `-1` once it has
/// been reaped. Anything that doesn't pin one of [Running], [Exited] or
/// [Reaped] down exactly is [Unobservable].
sealed class PeerState {
  const PeerState();
}

/// The peer has not exited, and is visible here as [pid] (always positive).
final class Running extends PeerState {
  const Running._(this.pid);
  final int pid;

  @override
  bool operator ==(Object other) => other is Running && other.pid == pid;

  @override
  int get hashCode => pid.hashCode;

  @override
  String toString() => 'Running($pid)';
}

/// The peer has exited but not yet been reaped by its parent (a zombie):
/// gone for the purpose of "is it still doing work", but its pid is not
/// yet free for the kernel to hand to something else.
final class Exited extends PeerState {
  const Exited();

  @override
  String toString() => 'Exited()';
}

/// The peer has exited and been reaped: its pid may already name a
/// different process entirely.
final class Reaped extends PeerState {
  const Reaped();

  @override
  String toString() => 'Reaped()';
}

/// The kernel's answer couldn't be read, or didn't pin the state down.
/// Never a death: a caller refuses on this, the same as on any other
/// failed check, and never reads it as "the previous holder is gone".
final class Unobservable extends PeerState {
  const Unobservable(this.cause);
  final UnobservableCause cause;

  @override
  bool operator ==(Object other) =>
      other is Unobservable && other.cause == cause;

  @override
  int get hashCode => cause.hashCode;

  @override
  String toString() => 'Unobservable(${cause.name})';
}

enum UnobservableCause {
  /// `poll` on the pidfd failed on every attempt.
  pollFailed,

  /// `/proc/self/fdinfo/<fd>` couldn't be read (`/proc` not mounted, the
  /// fd table full, and so on).
  fdinfoUnreadable,

  /// fdinfo has no `Pid:` line, or one that isn't a number.
  pidLineMissing,

  /// `Pid: 0`: the process exists but is outside this pid namespace, so
  /// it has no pid here to read its cgroup by.
  outsidePidNamespace,

  /// `poll` and fdinfo disagree (`Pid: -1` without `POLLIN`), or `Pid:` is
  /// a negative number other than `-1`. The process can exit and be
  /// reaped between the two reads; the next call settles it.
  inconsistentReadings,
}

/// The [PeerState] that `poll`'s answer ([exited]: `POLLIN` was set) and
/// the pidfd's fdinfo text ([fdinfo]) together describe.
PeerState peerStateFromKernel({required bool exited, required String fdinfo}) {
  final pid = _pidLine(fdinfo);
  return switch ((exited, pid)) {
    (_, null) => const Unobservable(UnobservableCause.pidLineMissing),
    (_, 0) => const Unobservable(UnobservableCause.outsidePidNamespace),
    (false, final int pid) when pid > 0 => Running._(pid),
    (true, final int pid) when pid > 0 => const Exited(),
    (true, -1) => const Reaped(),
    (_, _) => const Unobservable(UnobservableCause.inconsistentReadings),
  };
}

int? _pidLine(String fdinfo) {
  for (final line in fdinfo.split('\n')) {
    if (line.startsWith('Pid:')) return int.tryParse(line.substring(4).trim());
  }
  return null;
}
