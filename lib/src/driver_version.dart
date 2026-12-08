/// A git commit's own sha1, as named by `intersyntactic/infra`'s
/// per-version systemd slice and its `lib/release_deploy.dart`: 40 lowercase hex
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

/// The first 12 hex digits of a SHA-256 over a version's *config* (its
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

/// A systemd service unit's whole name, as its cgroup leaf and a sender
/// table write it: `<name>.service`, or `<name>@<instance>.service` for a
/// template's instance, each part lowercase letters, digits and hyphens.
final class UnitName {
  const UnitName._(this.value);

  final String value;

  static const _pattern = r'[a-z0-9-]+(?:@[a-z0-9-]+)?\.service';
  static final _shape = RegExp('^$_pattern\$');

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
/// a live process's cgroup, or null for a version built by
/// [parseExpected], which names no unit at all.
///
/// Not a pubspec version: no number, only which commit and config.
///
/// A pure value: no `dart:io`, no socket type, in its own public API —
/// [driverVersionOf] (this package's own `driver_version_of.dart`) is what
/// reads one off a live connection; a reader that only needs to compare or
/// decode a version depends on this file alone.
final class DriverVersion {
  const DriverVersion._(this.sha, this.digest, this.unit);

  final CommitSha sha;
  final ConfigDigest digest;
  final UnitName? unit;

  /// The version slice sits directly under one of the two top-level slices
  /// only PID 1 places services in, and its stem names that parent (`\1`).
  /// A slice anywhere deeper could be made by a user's own systemd.
  static final _shape = RegExp(
    r'^0::/(system|intersyntactic)\.slice/'
    r'\1-version_([0-9a-f]{40})_([0-9a-f]{12})\.slice/'
    '(${UnitName._pattern})\$',
  );

  /// Parses a `/proc/<pid>/cgroup` file's contents (the unified, `0::`,
  /// hierarchy line) into the version it names, or null if no line is
  /// shaped like a per-version slice at all — a process not started this
  /// way, not this file's own format changing underfoot. The slice is
  /// `system.slice/system-version_<sha>_<digest>.slice` or
  /// `intersyntactic.slice/intersyntactic-version_<sha>_<digest>.slice`,
  /// and the unit directly inside it is a service. The path is relative to
  /// the reader's cgroup namespace, so a reader must run in the host's root
  /// cgroup namespace for `/system.slice` to mean the host's own.
  static DriverVersion? parse(String cgroupFileContents) {
    for (final line in cgroupFileContents.split('\n')) {
      final match = _shape.firstMatch(line.trim());
      if (match != null) {
        // The outer regex already constrains each group to exactly the
        // shape its own type's parse checks again, so this can't fail.
        return DriverVersion._(
          CommitSha.parse(match.group(2)!)!,
          ConfigDigest.parse(match.group(3)!)!,
          UnitName.parse(match.group(4)!)!,
        );
      }
    }
    return null;
  }

  static final _expectedShape = RegExp(r'^([0-9a-f]{40})-([0-9a-f]{12})$');

  /// Parses infra's own id format (`sha` followed by the first 12 hex
  /// digits of `digest`, joined with a dash; `intersyntactic/infra`
  /// `lib/release_deploy.dart`): what an env var names as the one version
  /// a driver is expected to be running. Null if [versionId] isn't shaped
  /// that way.
  static DriverVersion? parseExpected(String versionId) {
    final match = _expectedShape.firstMatch(versionId);
    return match == null
        ? null
        : DriverVersion._(
            CommitSha.parse(match.group(1)!)!,
            ConfigDigest.parse(match.group(2)!)!,
            null,
          );
  }

  /// Whether [other] names the same sha and digest as this one. Never
  /// compares [unit]: a version built by [parseExpected] carries no unit
  /// to compare.
  bool matches(DriverVersion other) =>
      sha == other.sha && digest == other.digest;

  /// This version with no [unit]: what [parseExpected] would read back.
  DriverVersion get withoutUnit =>
      unit == null ? this : DriverVersion._(sha, digest, null);

  /// Equal when sha, digest and [unit] all are; [matches] is the comparison
  /// that ignores [unit].
  @override
  bool operator ==(Object other) =>
      other is DriverVersion &&
      other.sha == sha &&
      other.digest == digest &&
      other.unit == unit;

  @override
  int get hashCode => Object.hash(sha, digest, unit);

  @override
  String toString() => switch (unit) {
    null => '$sha-$digest',
    final unit => '$sha-$digest in $unit',
  };
}
