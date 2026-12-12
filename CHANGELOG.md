## 0.6.0

- Depends on `is_logbook_format` `^0.6.0`, so it resolves beside
  `is_logbook` 0.13.0. No change to this package's API or checks.

## 0.5.0

Breaking.

- `DriverVersion.parse` also reads a suit driver: a version slice directly
  under `intersyntactic.slice`
  (`intersyntactic.slice/intersyntactic-version_<sha>_<digest>.slice`), as
  well as under `system.slice`. The slice's stem must name its parent, and
  both parents are top-level; a version slice anywhere deeper, which a
  user's own systemd could make, is refused.
- `UnitName` is the whole service name, template instance included
  (`file-driver@suit-3.service`, `intersyntactic-web-driver.service`), not
  the stem after `intersyntactic-`. `UnitName.parse` reads that same
  string, so a sender table's unit compares to `DriverVersion.unit` with
  `==`.
- `DriverVersion.toString` is `<sha>-<digest> in <unit>`, since a unit name
  can now hold `@`.

## 0.4.0

- Renamed from `is_driver_release_check`: "release" also meant a pubspec
  release, so the commit-and-config identity is now a version.
  `DriverRelease` → `DriverVersion`, `DriverReleaseRead` →
  `DriverVersionRead`, `ReleaseRead(release)` → `VersionRead(version)`,
  `NotAReleaseSlice` → `NotAVersionSlice`, `driverReleaseOf` →
  `driverVersionOf`, `DriverReleaseExpectedBody` →
  `DriverVersionExpectedBody` (field `version`).
- The cgroup slice read is now `system-version_<sha>_<digest>.slice`; a
  driver still in a `system-release_…` slice reads as `NotAVersionSlice`.
- The expected body is `driver <name>` and `version <sha>-<digest>`, for
  the logbook's `driver-version-expected` entry, and its field `pool` is
  `driver`. A `pool <name>` first line is refused.
- `is_logbook_format` moves to `^0.5.0`, which names that entry and calls
  a pool a driver. Only `DriverName` (formerly `DriverPoolName`) is used
  from it.

## 0.3.2

- `is_logbook_format` moves to `^0.3.0`. Only `DriverPoolName` is used
  from it, and it is unchanged in 0.3.0.

## 0.3.1

- `TakeBody` (with `TakeNonce`) and `DriverReleaseExpectedBody`, the
  bodies of the logbook's `take` and `driver-release-expected` entries.
  Each encodes to exactly two lines and parses back only from exactly
  those two lines. A `DriverReleaseExpectedBody` drops its release's unit
  when built (via the new `DriverRelease.withoutUnit`), and both bodies
  have value `==` and `hashCode`, so a body always equals what it parses
  back as. `TakeNonce.generate()` always reads `Random.secure()` and
  takes no other source, so no nonce can be predicted. They
  live here rather than in `is_logbook_format`, which as a leaf can't
  depend on this package or on `is_unix_socket_user_check`.
- New dependencies: `is_logbook_format` (`DriverPoolName`) and
  `is_unix_socket_user_check` (`UserId`).

## 0.3.0

Cage-match round 1 (Maxwell, Noether, Carnot; Tesla dark) on 0.2.0's pidfd
primitives found six real defects, all fixed here:

- Breaking: the bare `int` pidfd is now `Pidfd`, a class owning exactly
  one fd. `close()` is idempotent; every other method throws
  [StateError] once closed; a `Finalizer` closes it as a safety net if
  never closed explicitly. Fixes reuse-after-close and the silent
  double-close `closePidfd` had. `Pidfd` is `Finalizable`, so a
  `SendPort` refuses it and no second isolate can own the same fd.
- Breaking: liveness comes from `poll`'s own `POLLIN` on the pidfd, not
  from `/proc/self/fdinfo`'s `Pid:` line alone — that line still names
  the real pid for a zombie (exited, not yet reaped), so reading it
  without polling read a zombie as alive. `Pidfd.state()` is synchronous
  and returns a sealed `PeerState`: `Running(pid)`, `Exited()` (a
  zombie), `Reaped()` (only for `Pid: -1` after `POLLIN`), or
  `Unobservable(cause)` for a failed `poll` or fdinfo read, `Pid: 0` (a
  process outside this pid namespace), a missing `Pid:` line, or readings
  that disagree. None of those is ever read as a death. `Running`'s
  constructor is private, so it always holds a positive pid.
- Breaking: `Pidfd.ofSocket` returns a sealed `PeerPidfd`:
  `PeerPidfdOpened(pidfd)`, `PeerPidfdUnsupported()` (`isSupported` is
  false, or the kernel answers `ENOPROTOOPT`), or
  `PeerPidfdUnreadable(error)`. It checks `isSupported` itself, and a
  failed `getsockopt`'s `OSError` no longer escapes as an exception.
- Fixed: a reaped process's `Pid:` line reads `-1`, which
  `int.tryParse` happily parsed as a real (negative) pid instead of
  "gone" — `pidOfPidfd` (now folded into `Pidfd.state()`) silently
  relied on the following `/proc/-1/cgroup` read failing instead of
  checking for this directly.
- Breaking: `driverReleaseOf` is synchronous and returns a sealed
  `DriverReleaseRead`: `ReleaseRead(release)`, `Unsupported` (off Linux,
  an architecture `Pidfd.isSupported` hasn't verified `SO_PEERPIDFD`'s
  value against, or a kernel without it), `PeerGone` (only what an opened
  pidfd observed), `PeerUnobservable` (the pidfd couldn't be opened, or
  the peer's state or cgroup couldn't be read), or `NotAReleaseSlice`.
  Not a single null merging "couldn't check" with "checked and failed".
  A caller refuses on every case but `ReleaseRead`. The pidfd is
  re-checked before the cgroup read is classified, so a peer whose pid
  was recycled comes out `PeerGone`, never `NotAReleaseSlice`.
- Breaking: `sha`, `digest` and `unit` are typed (`CommitSha`,
  `ConfigDigest`, `UnitName`), not plain `String`s that could be passed
  for each other. `DriverRelease` has value `==` and `hashCode` over all
  three; `matches` remains the comparison that ignores `unit`.
- `Pidfd.isSupported` refuses on an architecture `SO_PEERPIDFD`'s
  hardcoded value (77) hasn't been checked against, rather than
  silently trusting it everywhere Linux runs.
- Real tests: a lifecycle test that never observes `Running` again once
  killed and asserts the final state is `Reaped`, reporting any zombie
  window along the way as `Exited`; a `close()` idempotency and
  post-close `StateError` test. The old tests asserted `isNull` in both
  branches of an `if/else`, so they could never fail. The Linux-only
  tests fail rather than skip on Linux, `isSupported` is asserted true on
  the linux_x64 runner, and fdinfo's `Pid:` cases (`-1`, `0`, missing)
  are unit-tested on every platform.

## 0.2.0

- Breaking: `DriverRelease.unit` is `String?`, null for a release with no
  unit (one built by `parseExpected`), rather than `''` standing in for
  "none" — the empty string couldn't round-trip through `toString`, which
  always treated a non-empty unit as present (logbook-format-2a, reviewing
  `is_logbook_format`'s own `driver-release-expected` encoding).

## 0.1.0

- Initial release: `DriverRelease` (pure value, parse/parseExpected/matches),
  `driverReleaseOf` (reads a connected socket's peer release via its
  cgroup), and the `pidfd.dart` primitives (`pidfdOfSocket`, `pidOfPidfd`,
  `pidfdStillNames`, `closePidfd`) it's built from. Extracted from
  `intersyntactic/airlock`'s `lib/src/driver_release.dart` so the logbook
  can read a pool member's release the same way.
