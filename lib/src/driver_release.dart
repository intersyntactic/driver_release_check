/// A git commit's own sha1, as named by `enspyrco/infra`'s per-release
/// systemd slice and `scripts/lib/release_deploy.dart`: 40 lowercase hex
/// digits. Never confused with a [ConfigDigest] — both are hex strings,
/// but of different lengths and meaning, so keeping them as plain
/// `String`s would let one be passed where the other belongs.
final class CommitSha {
  const CommitSha._(this.value);

  final String value;

  static final _shape = RegExp(r'^[0-9a-f]{40}$');

  static CommitSha? parse(String value) =>
      _shape.hasMatch(value) ? CommitSha._(value) : null;

  @override
  bool operator ==(Object other) => other is CommitSha && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// The first 12 hex digits of a SHA-256 over a release's *config* (its
/// systemd unit, env and secrets) — not a hash of the code, so the same
/// [CommitSha] can carry a different [ConfigDigest] if deployed under a
/// changed unit, user or secret.
final class ConfigDigest {
  const ConfigDigest._(this.value);

  final String value;

  static final _shape = RegExp(r'^[0-9a-f]{12}$');

  static ConfigDigest? parse(String value) =>
      _shape.hasMatch(value) ? ConfigDigest._(value) : null;

  @override
  bool operator ==(Object other) =>
      other is ConfigDigest && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// A systemd unit's own name (`intersyntactic-<name>.service`'s `<name>`),
/// lowercase letters, digits and hyphens.
final class UnitName {
  const UnitName._(this.value);

  final String value;

  static final _shape = RegExp(r'^[a-z0-9-]+$');

  static UnitName? parse(String value) =>
      _shape.hasMatch(value) ? UnitName._(value) : null;

  @override
  bool operator ==(Object other) => other is UnitName && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// The commit and config identity of a driver process: [sha] names which
/// code is running, [digest] names the config it's running under (see
/// [ConfigDigest]'s own doc). [unit] is the systemd service name read off
/// a live process's cgroup, or null for a release built by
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

  final CommitSha sha;
  final ConfigDigest digest;
  final UnitName? unit;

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
        // The outer regex already constrains each group to exactly the
        // shape its own type's parse checks again, so this can't fail.
        return DriverRelease._(
          CommitSha.parse(match.group(1)!)!,
          ConfigDigest.parse(match.group(2)!)!,
          UnitName.parse(match.group(3)!)!,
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
        : DriverRelease._(
            CommitSha.parse(match.group(1)!)!,
            ConfigDigest.parse(match.group(2)!)!,
            null,
          );
  }

  /// Whether [other] names the same sha and digest as this one. Never
  /// compares [unit]: a release built by [parseExpected] carries no unit
  /// to compare.
  bool matches(DriverRelease other) =>
      sha == other.sha && digest == other.digest;

  /// This release with no [unit]: what [parseExpected] would read back.
  DriverRelease get withoutUnit =>
      unit == null ? this : DriverRelease._(sha, digest, null);

  /// Equal when sha, digest and [unit] all are; [matches] is the comparison
  /// that ignores [unit].
  @override
  bool operator ==(Object other) =>
      other is DriverRelease &&
      other.sha == sha &&
      other.digest == digest &&
      other.unit == unit;

  @override
  int get hashCode => Object.hash(sha, digest, unit);

  @override
  String toString() => switch (unit) {
    null => '$sha-$digest',
    final unit => '$unit@$sha-$digest',
  };
}
