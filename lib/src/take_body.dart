import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';

import 'body_lines.dart';

/// Sixteen random bytes a driver's process mints once at start and names
/// in each take, so the logbook tells one process's takes from another's.
final class TakeNonce {
  const TakeNonce._(this.hex);

  static const length = 16;

  /// The nonce as [length] bytes in lowercase hex, the form it is written
  /// and compared in.
  final String hex;

  static final _hex = RegExp('^[0-9a-f]{${length * 2}}\$');

  /// A fresh nonce from [random], a secure one unless given.
  factory TakeNonce.generate([Random? random]) {
    final source = random ?? Random.secure();
    return TakeNonce._(
      List.generate(
        length,
        (_) => source.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join(),
    );
  }

  /// [s] as a nonce: [length] bytes in lowercase hex. Null otherwise.
  static TakeNonce? parse(String s) => _hex.hasMatch(s) ? TakeNonce._(s) : null;

  Uint8List get bytes => Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);

  @override
  bool operator ==(Object other) => other is TakeNonce && other.hex == hex;

  @override
  int get hashCode => hex.hashCode;

  @override
  String toString() => hex;
}

/// The body of the logbook's `take` entry: `user <uid>` and
/// `nonce <hex>`, and nothing else.
final class TakeBody {
  const TakeBody(this.user, this.nonce);

  /// The uid of the user taking, which the logbook checks against the
  /// writer's own.
  final UserId user;
  final TakeNonce nonce;

  static const _user = 'user ';
  static const _nonce = 'nonce ';

  /// [body] read back; null unless it is exactly the two lines.
  static TakeBody? parse(Uint8List body) {
    final (userLine, afterUser) = firstLine(body);
    final (nonceLine, afterNonce) = firstLine(afterUser);
    if (userLine == null ||
        nonceLine == null ||
        afterNonce.isNotEmpty ||
        !userLine.startsWith(_user) ||
        !nonceLine.startsWith(_nonce)) {
      return null;
    }
    final uid = naturalNumber(userLine.substring(_user.length));
    return switch ((
      uid == null ? null : UserId.parse(uid),
      TakeNonce.parse(nonceLine.substring(_nonce.length)),
    )) {
      (final user?, final nonce?) => TakeBody(user, nonce),
      _ => null,
    };
  }

  Uint8List encode() =>
      ascii.encode('$_user${user.number}\n$_nonce${nonce.hex}\n');
}
