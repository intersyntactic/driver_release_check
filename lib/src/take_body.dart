import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';

import 'body_lines.dart';

/// Sixteen random bytes a driver's process mints once at start and names
/// in each take, so the logbook tells one process's takes from another's.
final class TakeNonce {
  TakeNonce._(Uint8List bytes) : _bytes = Uint8List.fromList(bytes);

  static const length = 16;

  final Uint8List _bytes;

  static final _hex = RegExp(r'^[0-9a-f]{32}$');

  /// A fresh nonce from [random], a secure one unless given.
  factory TakeNonce.generate([Random? random]) {
    final source = random ?? Random.secure();
    return TakeNonce._(
      Uint8List.fromList(List.generate(length, (_) => source.nextInt(256))),
    );
  }

  /// [s] as a nonce: [length] bytes in lowercase hex. Null otherwise.
  static TakeNonce? parse(String s) {
    if (!_hex.hasMatch(s)) return null;
    return TakeNonce._(
      Uint8List.fromList([
        for (var i = 0; i < s.length; i += 2)
          int.parse(s.substring(i, i + 2), radix: 16),
      ]),
    );
  }

  /// A copy of the nonce's bytes.
  Uint8List get bytes => Uint8List.fromList(_bytes);

  String get hex =>
      _bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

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
