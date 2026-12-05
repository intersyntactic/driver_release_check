import 'dart:convert';
import 'dart:typed_data';

/// The first line of [bytes] without its newline, and what follows it; a
/// null line when [bytes] has no newline or the line is not ASCII.
(String?, Uint8List) firstLine(Uint8List bytes) {
  final newline = bytes.indexOf(0x0a);
  if (newline < 0) return (null, bytes);
  final line = Uint8List.sublistView(bytes, 0, newline);
  if (line.any((b) => b > 0x7f)) return (null, bytes);
  return (ascii.decode(line), Uint8List.sublistView(bytes, newline + 1));
}

final _natural = RegExp(r'^(0|[1-9][0-9]{0,15})$');

/// [s] as a non-negative integer written one way only: digits, no sign, no
/// leading zero, at most 16 of them so it fits a Dart int. Null otherwise.
int? naturalNumber(String s) => _natural.hasMatch(s) ? int.parse(s) : null;
