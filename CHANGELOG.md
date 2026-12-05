## 0.1.0

- Initial release: `DriverRelease` (pure value, parse/parseExpected/matches),
  `driverReleaseOf` (reads a connected socket's peer release via its
  cgroup), and the `pidfd.dart` primitives (`pidfdOfSocket`, `pidOfPidfd`,
  `pidfdStillNames`, `closePidfd`) it's built from. Extracted from
  `intersyntactic/airlock`'s `lib/src/driver_release.dart` so the logbook
  can read a pool member's release the same way.
