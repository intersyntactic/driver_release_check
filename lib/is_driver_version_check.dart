/// Which version (commit and config) a connected driver is actually
/// running, read from the kernel rather than trusted from the driver's own
/// say-so; and the bodies of the logbook's `take` and
/// `driver-version-expected` entries.
library;

export 'src/driver_version.dart';
export 'src/driver_version_expected_body.dart';
export 'src/driver_version_of.dart';
export 'src/peer_state.dart' hide peerStateFromKernel;
export 'src/pidfd.dart';
export 'src/take_body.dart';
