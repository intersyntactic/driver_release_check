/// Which release a connected driver is actually running, read from the
/// kernel rather than trusted from the driver's own say-so; and the bodies
/// of the logbook's `take` and `driver-release-expected` entries.
library;

export 'src/driver_release.dart';
export 'src/driver_release_expected_body.dart';
export 'src/driver_release_of.dart';
export 'src/peer_state.dart' hide peerStateFromKernel;
export 'src/pidfd.dart';
export 'src/take_body.dart';
