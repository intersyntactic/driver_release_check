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

final release = await driverReleaseOf(socket); // null off Linux
if (release != null && expected != null && !release.matches(expected)) {
  // refuse: the peer is not running the release we expect
}
```

`DriverRelease` itself is a pure value — no `dart:io`, no socket type in
its API — so a reader that only decodes or compares a release (such as
`is_logbook_format`'s `driver-release-expected` line) can depend on it
without pulling in socket-reading code. `driverReleaseOf` and the lower-level
`pidfd.dart` primitives (`pidfdOfSocket`, `pidOfPidfd`, `pidfdStillNames`,
`closePidfd`) sit alongside it in the same package for whoever does need to
read a live connection's peer.

Only the release-reading half is Linux-only: `SO_PEERPIDFD` and `/proc`
don't exist on macOS, so `driverReleaseOf`/`pidfdOfSocket` are no-ops
(null) off Linux rather than a failure.

Shared by [intersyntactic/airlock](https://github.com/intersyntactic/airlock),
which checks a driver's release before dialling it, and
[intersyntactic/logbook](https://github.com/intersyntactic/logbook), which
checks a pool member's release before taking its connection.
