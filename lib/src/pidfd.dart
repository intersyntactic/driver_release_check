import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

const _solSocket = 1;
// The asm-generic value, correct for the x86-64 and arm64 boxes this runs
// on; wrong on alpha, mips, parisc and sparc, which define their own —
// [pidfdOfSocket] refuses rather than guessing on an architecture this
// hasn't been checked against.
const _soPeerPidfd = 77;
const _knownArches = {'x64', 'arm64', 'riscv64'};

final int Function(int) _libcClose = ffi.DynamicLibrary.process()
    .lookupFunction<ffi.Int32 Function(ffi.Int32), int Function(int)>('close');

final class _Pollfd extends ffi.Struct {
  @ffi.Int32()
  external int fd;

  @ffi.Int16()
  external int events;

  @ffi.Int16()
  external int revents;
}

const _pollin = 0x0001;

final int Function(ffi.Pointer<_Pollfd>, int, int) _poll = ffi.DynamicLibrary
    .process()
    .lookupFunction<
      ffi.Int32 Function(ffi.Pointer<_Pollfd>, ffi.IntPtr, ffi.Int32),
      int Function(ffi.Pointer<_Pollfd>, int, int)
    >('poll');

/// What a [Pidfd] says about the process it names: [Running] while the
/// kernel has not yet delivered its exit (`poll`'s own `POLLIN` on the
/// pidfd, never fdinfo's `Pid:` line alone — that line still names the
/// real pid for a zombie, a process that has exited but not yet been
/// reaped by its parent, so reading it without also polling would read a
/// zombie as alive); [Exited] once `POLLIN` fires but the task is still
/// unreaped (fdinfo's `Pid:` is still a real number); [Reaped] once the
/// pid has been recycled (fdinfo's `Pid:` reads `-1`).
sealed class PeerState {
  const PeerState();
}

/// The peer is running, as this process's own pid.
final class Running extends PeerState {
  const Running(this.pid);
  final int pid;

  @override
  bool operator ==(Object other) => other is Running && other.pid == pid;

  @override
  int get hashCode => pid.hashCode;

  @override
  String toString() => 'Running($pid)';
}

/// The peer has exited but not yet been reaped by its parent (a zombie):
/// gone for the purpose of "is it still doing work", but its pid is not
/// yet free for the kernel to hand to something else.
final class Exited extends PeerState {
  const Exited();

  @override
  String toString() => 'Exited()';
}

/// The peer has been reaped: its pid may already name a different
/// process entirely. Never treat this [Pidfd] as naming anything from
/// here on.
final class Reaped extends PeerState {
  const Reaped();

  @override
  String toString() => 'Reaped()';
}

/// A `pidfd`: a kernel reference to one process's task that stays valid
/// even once its pid number is reused by something else, read off a
/// connected socket's peer via `SO_PEERPIDFD`. Owns exactly one file
/// descriptor; [close] is idempotent, and every other method throws
/// [StateError] once closed. A [Pidfd] never closed explicitly is closed
/// by its own [Finalizer] when garbage collected — a safety net, not a
/// substitute for calling [close].
final class Pidfd {
  Pidfd._(int fd) : _fd = fd {
    _finalizer.attach(this, fd, detach: this);
  }

  int? _fd;

  static final _finalizer = Finalizer<int>(_libcClose);

  /// Whether this platform and architecture are ones [ofSocket] has
  /// actually been checked against — never Linux on an architecture this
  /// hasn't been verified on, which would otherwise read `_soPeerPidfd`'s
  /// hardcoded value against a kernel that assigns it differently. A
  /// caller that wants "couldn't check" (this is false) kept apart from
  /// "checked and the peer is gone" (`ofSocket` returned null despite
  /// this being true) checks this first.
  static bool get isSupported =>
      Platform.isLinux &&
      _knownArches.contains(ffi.Abi.current().toString().split('_').last);

  /// The pidfd of whoever is on the other end of [socket], via
  /// `SO_PEERPIDFD`. Null when the socket option isn't readable (the peer
  /// is gone, or this isn't a connected Unix-domain socket at all) —
  /// meaningful only when [isSupported] is true; a caller on a platform
  /// [isSupported] refuses should check that first; this never checks it
  /// itself, so a null here always means "checked and failed," not "could
  /// not check."
  static Pidfd? ofSocket(Socket socket) {
    try {
      final bytes = socket.getRawOption(
        RawSocketOption(_solSocket, _soPeerPidfd, Uint8List(4)),
      );
      return Pidfd._(ByteData.sublistView(bytes).getInt32(0, Endian.host));
    } on SocketException {
      return null;
    }
  }

  /// This pidfd's own state, read fresh each call: [Running] with the
  /// pid it currently names, [Exited] for a zombie, or [Reaped] once
  /// that pid has been recycled.
  Future<PeerState> state() async {
    final fd = _checkOpen();
    final exited = await _polledForExit(fd);
    final pid = await _pidFromFdinfo(fd);
    if (pid == null) return const Reaped();
    return exited ? const Exited() : Running(pid);
  }

  Future<bool> _polledForExit(int fd) async {
    final pollfds = pkg_ffi.calloc<_Pollfd>();
    try {
      pollfds.ref.fd = fd;
      pollfds.ref.events = _pollin;
      final result = _poll(pollfds, 1, 0); // timeout 0: never blocks
      return result > 0 && (pollfds.ref.revents & _pollin) != 0;
    } finally {
      pkg_ffi.calloc.free(pollfds);
    }
  }

  Future<int?> _pidFromFdinfo(int fd) async {
    try {
      for (final line in await File('/proc/self/fdinfo/$fd').readAsLines()) {
        if (line.startsWith('Pid:')) {
          final pid = int.tryParse(line.substring(4).trim());
          return pid == null || pid < 0 ? null : pid;
        }
      }
    } on FileSystemException {
      return null;
    }
    return null;
  }

  /// Closes the underlying fd. Calling this more than once, or after the
  /// finalizer has already run, does nothing the second time.
  void close() {
    final fd = _fd;
    if (fd == null) return;
    _fd = null;
    _finalizer.detach(this);
    _libcClose(fd);
  }

  int _checkOpen() {
    final fd = _fd;
    if (fd == null) {
      throw StateError('this Pidfd is already closed');
    }
    return fd;
  }
}
