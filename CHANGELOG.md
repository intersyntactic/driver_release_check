## 0.3.0

Cage-match round 1 (Maxwell, Noether, Carnot; Tesla dark) on 0.2.0's pidfd
primitives found six real defects, all fixed here:

- Breaking: the bare `int` pidfd is now `Pidfd`, a class owning exactly
  one fd. `close()` is idempotent; every other method throws
  [StateError] once closed; a `Finalizer` closes it as a safety net if
  never closed explicitly. Fixes reuse-after-close and the silent
  double-close `closePidfd` had.
- Breaking: liveness comes from `poll`'s own `POLLIN` on the pidfd, not
  from `/proc/self/fdinfo`'s `Pid:` line alone — that line still names
  the real pid for a zombie (exited, not yet reaped), so reading it
  without polling read a zombie as alive. `Pidfd.state()` returns a
  sealed `PeerState`: `Running(pid)`, `Exited()` (a zombie), or
  `Reaped()`.
- Fixed: a reaped process's `Pid:` line reads `-1`, which
  `int.tryParse` happily parsed as a real (negative) pid instead of
  "gone" — `pidOfPidfd` (now folded into `Pidfd.state()`) silently
  relied on the following `/proc/-1/cgroup` read failing instead of
  checking for this directly.
- Breaking: `driverReleaseOf` returns a sealed `DriverReleaseRead` —
  `ReleaseRead(release)`, `Unsupported` (can't check: off Linux, or an
  architecture `Pidfd.isSupported` hasn't verified `SO_PEERPIDFD`'s
  value against), `PeerGone` (checked, and the peer or its cgroup
  wasn't readable), or `NotAReleaseSlice` (checked, read a cgroup, but
  it isn't shaped like a per-release slice) — not a single null
  merging "couldn't check" with "checked and failed".
- Breaking: `sha`, `digest` and `unit` are typed (`CommitSha`,
  `ConfigDigest`, `UnitName`), not plain `String`s that could be passed
  for each other.
- `Pidfd.isSupported` refuses on an architecture `SO_PEERPIDFD`'s
  hardcoded value (77) hasn't been checked against, rather than
  silently trusting it everywhere Linux runs.
- Real tests: a lifecycle test that never observes `Running` again once
  killed and asserts the final state is `Reaped`, reporting any zombie
  window along the way as `Exited`; a `close()` idempotency and
  post-close `StateError` test. The old tests asserted `isNull` in both
  branches of an `if/else`, so they could never fail.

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
