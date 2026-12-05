/// The commit and config identity of a driver process. [sha] names which
/// code is running; [digest] names the systemd unit, env and secrets it's
/// running under — the release's config identity (`enspyrco/infra`#408's
/// per-release systemd slice and `scripts/lib/release_deploy.dart`'s own
/// naming: `system-release_<sha>_<digest>.slice/intersyntactic-<unit>.service`,
/// where `digest` is a SHA-256 over the release's *config*, not a hash of
/// the code — so the same commit can carry a different digest if deployed
/// under a changed unit, user or secret). [unit] is the systemd service
/// name read off a live process's cgroup, or null for a release built by
/// [parseExpected], which names no unit at all — never an empty string
/// standing in for "none", which [toString] could not then read back as
/// its own output.
///
/// A pure value: no `dart:io`, no socket type, in its own public API —
/// [driverReleaseOf] (this package's own `driver_release_of.dart`) is what
/// reads one off a live connection; a reader that only needs to compare or
/// decode a release depends on this file alone.
final class DriverRelease {
  const DriverRelease._(this.sha, this.digest, this.unit);

  final String sha;
  final String digest;
  final String? unit;

  static final _shape = RegExp(
    r'^0::/system\.slice/system-release_([0-9a-f]{40})_([0-9a-f]{12})\.slice/'
    r'intersyntactic-([a-z0-9-]+)\.service$',
  );

  /// Parses a `/proc/<pid>/cgroup` file's contents (the unified, `0::`,
  /// hierarchy line) into the release it names, or null if no line is
  /// shaped like a per-release slice at all — a process not started this
  /// way, not this file's own format changing underfoot.
  static DriverRelease? parse(String cgroupFileContents) {
    for (final line in cgroupFileContents.split('\n')) {
      final match = _shape.firstMatch(line.trim());
      if (match != null) {
        return DriverRelease._(
          match.group(1)!,
          match.group(2)!,
          match.group(3)!,
        );
      }
    }
    return null;
  }

  static final _expectedShape = RegExp(r'^([0-9a-f]{40})-([0-9a-f]{12})$');

  /// Parses infra's own `releaseId(sha, digest)` format (`sha` followed by
  /// the first 12 hex digits of `digest`, joined with a dash;
  /// `enspyrco/infra` `scripts/lib/release_deploy.dart`):
  /// what an env var names as the one release a driver is expected to be
  /// running. Null if [releaseId] isn't shaped that way.
  static DriverRelease? parseExpected(String releaseId) {
    final match = _expectedShape.firstMatch(releaseId);
    return match == null
        ? null
        : DriverRelease._(match.group(1)!, match.group(2)!, null);
  }

  /// Whether [other] names the same sha and digest as this one. Never
  /// compares [unit]: a release built by [parseExpected] carries no unit
  /// to compare.
  bool matches(DriverRelease other) =>
      sha == other.sha && digest == other.digest;

  @override
  String toString() => switch (unit) {
    null => '$sha-$digest',
    final unit => '$unit@$sha-$digest',
  };
}
