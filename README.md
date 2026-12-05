# is_driver_release_check

Which release (commit sha, config digest, systemd unit) a connected driver
is actually running, read from the kernel's cgroup rather than trusted from
the driver's own say-so, and whether it matches what's expected.

Checking the sha alone would accept a reviewed binary started under an
unreviewed unit; `DriverRelease` carries both the code identity (`sha`) and
the config identity (`digest` — a hash over the unit, env and secrets) so a
caller can require both.

```dart
import 'dart:io';
import 'package:is_driver_release_check/is_driver_release_check.dart';

switch (driverReleaseOf(socket)) {
  case ReleaseRead(release: final release):
    if (expected != null && !release.matches(expected)) {
      // refuse: the peer is not running the release we expect
    }
  case Unsupported():
  case PeerGone():
  case PeerUnobservable():
  case NotAReleaseSlice():
    // refuse: no release was read; the case says why, for the log
}
```

`DriverRelease` itself is a pure value — no `dart:io`, no socket type in
its API — so a reader that only decodes or compares a release (such as
`is_logbook_format`'s `driver-release-expected` line) can depend on it
without pulling in socket-reading code. `sha`, `digest` and `unit` are
their own types (`CommitSha`, `ConfigDigest`, `UnitName`), not plain
`String`s that could be passed for each other.

`driverReleaseOf` and the lower-level `Pidfd` it's built from sit
alongside `DriverRelease` in the same package for whoever does need to
read a live connection's peer directly — `logbook`'s own "one live taker
per unit" check, for instance. `Pidfd.ofSocket(socket)` returns
`PeerPidfdOpened(pidfd)`, `PeerPidfdUnsupported()` (this machine or kernel
can't read a peer's pidfd) or `PeerPidfdUnreadable(error)`. A `Pidfd` owns
exactly one file descriptor: `close()` is idempotent, `state()` throws
`StateError` once closed, and a `Finalizer` closes it as a safety net if
it's never closed explicitly.

`Pidfd.state()` is synchronous and returns one of four states:

- `Running(pid)`: not exited, and visible here as `pid`.
- `Exited()`: exited but not yet reaped by its parent (a zombie), so its
  pid isn't free yet.
- `Reaped()`: its pid may already name something else.
- `Unobservable(cause)`: the kernel's answer couldn't be read or didn't
  pin the state down. Refuse on it; it is never evidence of a death.

Whether the peer has exited comes from `poll`'s `POLLIN` on the pidfd;
`/proc/self/fdinfo`'s `Pid:` line then tells a zombie (a real pid) from a
reaped process (`-1`). `Pid: 0` means the process is alive but outside
this pid namespace, and is `Unobservable`, not `Reaped`.

Only the release-reading half is Linux-only, and only on an architecture
`Pidfd.isSupported` has actually been checked against (`SO_PEERPIDFD`'s
numeric value isn't the same on every architecture), and on a kernel new
enough to have `SO_PEERPIDFD` (6.5): `driverReleaseOf` answers
`Unsupported` rather than guessing elsewhere.

`TakeBody` and `DriverReleaseExpectedBody` are the bodies of the
logbook's `take` and `driver-release-expected` entries:

```
user 1001
nonce 0123456789abcdef0123456789abcdef
```

```
pool web-request
release <40-hex sha>-<12-hex digest>
```

Each parses back only from exactly its two lines, each ending in a
newline. A take's `nonce` is sixteen random bytes (`TakeNonce`) that a
driver process mints once at start; the expected release never carries
a unit.

Shared by [intersyntactic/airlock](https://github.com/intersyntactic/airlock),
which checks a driver's release before dialling it, and
[intersyntactic/logbook](https://github.com/intersyntactic/logbook), which
checks a pool member's release before taking its connection.
