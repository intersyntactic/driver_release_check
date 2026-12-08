# is_driver_version_check

Which version (commit sha, config digest, systemd unit) a connected driver
is actually running, read from the kernel's cgroup rather than trusted from
the driver's own say-so, and whether it matches what's expected. A
`DriverVersion` is which commit and config, not a pubspec number.

Checking the sha alone would accept a reviewed binary started under an
unreviewed unit; `DriverVersion` carries both the code identity (`sha`) and
the config identity (`digest` — a hash over the unit, env and secrets) so a
caller can require both.

A version is read only from a cgroup shaped
`0::/<P>.slice/<P>-version_<sha>_<digest>.slice/<unit>.service`, where `<P>`
is `system` or `intersyntactic` and `<unit>` may be a template instance
(`file-driver@suit-3`). Only PID 1 places services in those top-level
slices; one deeper in the tree, which a user's own systemd could make, is
never read as a version.

```dart
import 'dart:io';
import 'package:is_driver_version_check/is_driver_version_check.dart';

// Only when a version is expected: with none configured, don't check at all.
switch (driverVersionOf(socket)) {
  case VersionRead(version: final version) when version.matches(expected):
    // accept
  case VersionRead():
    // refuse: the peer is not running the version we expect
  case Unsupported():
  case PeerGone():
  case PeerUnobservable():
  case NotAVersionSlice():
    // refuse: no version was read; the case says why, for the log
}
```

`DriverVersion` itself is a pure value — no `dart:io`, no socket type in
its API — so decoding or comparing one (as the `driver-version-expected`
body below does) never touches a socket, though the package as a whole
still depends on `dart:io` and `ffi`. `sha`, `digest` and `unit` are
their own types (`CommitSha`, `ConfigDigest`, `UnitName`), not plain
`String`s that could be passed for each other.

`driverVersionOf` and the lower-level `Pidfd` it's built from sit
alongside `DriverVersion` in the same package for whoever does need to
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

Only the version-reading half is Linux-only, and only on an architecture
`Pidfd.isSupported` has actually been checked against (`SO_PEERPIDFD`'s
numeric value isn't the same on every architecture), and on a kernel new
enough to have `SO_PEERPIDFD` (6.5): `driverVersionOf` answers
`Unsupported` rather than guessing elsewhere.

`TakeBody` and `DriverVersionExpectedBody` are the bodies of the
logbook's `take` and `driver-version-expected` entries:

```
user 1001
nonce 0123456789abcdef0123456789abcdef
```

```
driver web-request
version <40-hex sha>-<12-hex digest>
```

Each parses back only from exactly its two lines, each ending in a
newline. A take's `nonce` is sixteen random bytes (`TakeNonce`) that a
driver process mints once at start; the expected version never carries
a unit.

Shared by [intersyntactic/airlock](https://github.com/intersyntactic/airlock),
which checks a driver's version before dialling it, and
[intersyntactic/logbook](https://github.com/intersyntactic/logbook), which
checks a driver process's version before taking its connection.
