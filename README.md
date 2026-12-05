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

switch (await driverReleaseOf(socket)) {
  case ReleaseRead(release: final release):
    if (expected != null && !release.matches(expected)) {
      // refuse: the peer is not running the release we expect
    }
  case Unsupported():
    // can't check at all here — a misconfigured machine, not an attack
  case PeerGone():
  case NotAReleaseSlice():
    // refuse: checked, and it didn't check out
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
per unit" check, for instance. `Pidfd.ofSocket(socket)` owns exactly one
file descriptor: `close()` is idempotent, every other method throws
`StateError` once closed, and a `Finalizer` closes it as a safety net if
it's never closed explicitly. `Pidfd.state()` tells `Running(pid)` apart
from `Exited()` (the peer has exited but not yet been reaped by its
parent — a zombie, gone for the purpose of "is it still doing work" but
not yet safe to assume its pid has been freed) and `Reaped()` (its pid
may already name something else entirely) — liveness comes from the
kernel's own exit notification (`poll`'s `POLLIN` on the pidfd), not from
`/proc/self/fdinfo`'s `Pid:` line alone, which still shows a real pid for
a zombie and reads `-1` only once reaped.

Only the release-reading half is Linux-only, and only on an architecture
`Pidfd.isSupported` has actually been checked against (`SO_PEERPIDFD`'s
numeric value isn't the same on every architecture): `driverReleaseOf`
answers `Unsupported` rather than guessing elsewhere.

Shared by [intersyntactic/airlock](https://github.com/intersyntactic/airlock),
which checks a driver's release before dialling it, and
[intersyntactic/logbook](https://github.com/intersyntactic/logbook), which
checks a pool member's release before taking its connection.
