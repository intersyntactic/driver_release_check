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
