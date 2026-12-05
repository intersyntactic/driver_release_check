import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart' as pkg_ffi;

import 'peer_state.dart';

const _solSocket = 1;
// SO_PEERPIDFD and ENOPROTOOPT take their asm-generic values, which hold on
// every ABI in _supportedAbis; alpha, mips, parisc and sparc define their
// own, so Pidfd.isSupported refuses rather than guessing there.
const _soPeerPidfd = 77;
const _enoprotoopt = 92;
const _supportedAbis = {
  ffi.Abi.linuxX64,
  ffi.Abi.linuxArm64,
  ffi.Abi.linuxRiscv64,
};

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
const _pollAttempts = 3;

final int Function(ffi.Pointer<_Pollfd>, int, int) _poll =
    ffi.DynamicLibrary.process().lookupFunction<
      ffi.Int32 Function(ffi.Pointer<_Pollfd>, ffi.IntPtr, ffi.Int32),
      int Function(ffi.Pointer<_Pollfd>, int, int)
    >('poll');

/// What [Pidfd.ofSocket] got from a socket's peer.
sealed class PeerPidfd {
  const PeerPidfd();
}

final class PeerPidfdOpened extends PeerPidfd {
  const PeerPidfdOpened(this.pidfd);
  final Pidfd pidfd;
}

/// This machine can't read a peer's pidfd at all: off Linux, on an ABI
/// [Pidfd.isSupported] hasn't been checked against, or on a kernel older
/// than `SO_PEERPIDFD` (6.5), which answers `ENOPROTOOPT`.
final class PeerPidfdUnsupported extends PeerPidfd {
  const PeerPidfdUnsupported();
}

/// The kernel supports `SO_PEERPIDFD` but refused this socket: the peer
/// is gone, this isn't a connected Unix-domain socket, the fd table is
/// full, and so on. [error] says which.
final class PeerPidfdUnreadable extends PeerPidfd {
  const PeerPidfdUnreadable(this.error);
  final OSError error;
}

/// A `pidfd`: a kernel reference to one process's task that stays valid
/// even once its pid number is reused by something else, read off a
/// connected socket's peer via `SO_PEERPIDFD`. Owns exactly one file
/// descriptor; [close] is idempotent, and [state] throws [StateError] once
/// closed. A [Pidfd] never closed explicitly is closed by its own
/// [Finalizer] when garbage collected, a safety net rather than a
/// substitute for calling [close]. [ffi.Finalizable], so `SendPort.send`
/// refuses it: a copy in another isolate would own the same fd number.
final class Pidfd implements ffi.Finalizable {
  Pidfd._(int fd) : _fd = fd {
    _finalizer.attach(this, fd, detach: this);
  }

  int? _fd;

  static final _finalizer = Finalizer<int>(_libcClose);

  /// Whether this is Linux on an ABI whose `SO_PEERPIDFD` value has been
  /// checked. [ofSocket] checks this itself.
  static bool get isSupported =>
      Platform.isLinux && _supportedAbis.contains(ffi.Abi.current());

  /// The pidfd of whoever is on the other end of [socket].
  static PeerPidfd ofSocket(Socket socket) {
    if (!isSupported) return const PeerPidfdUnsupported();
    final OSError error;
    try {
      final bytes = socket.getRawOption(
        RawSocketOption(_solSocket, _soPeerPidfd, Uint8List(4)),
      );
      return PeerPidfdOpened(
        Pidfd._(ByteData.sublistView(bytes).getInt32(0, Endian.host)),
      );
    } on OSError catch (e) {
      error = e;
    } on SocketException catch (e) {
      error = e.osError ?? OSError(e.message);
    }
    return error.errorCode == _enoprotoopt
        ? const PeerPidfdUnsupported()
        : PeerPidfdUnreadable(error);
  }

  /// This pidfd's state, read fresh each call. Synchronous, so nothing can
  /// close this [Pidfd] (and free its fd number for reuse) between the
  /// `poll` and the fdinfo read.
  PeerState state() {
    final fd = _checkOpen();
    final exited = _polledForExit(fd);
    if (exited == null) {
      return const Unobservable(UnobservableCause.pollFailed);
    }
    final String fdinfo;
    try {
      fdinfo = File('/proc/self/fdinfo/$fd').readAsStringSync();
    } on FileSystemException {
      return const Unobservable(UnobservableCause.fdinfoUnreadable);
    }
    return peerStateFromKernel(exited: exited, fdinfo: fdinfo);
  }

  /// Whether `poll` sets `POLLIN` on the pidfd (the process has exited),
  /// or null if `poll` failed on every attempt. Even with a zero timeout,
  /// `poll` fails with `EINTR` when a signal (a `SIGCHLD`, say) is pending
  /// and the pidfd isn't ready, so a failure is retried. Every failure is
  /// retried alike, since Dart can't read errno reliably across an FFI
  /// call; one that persists makes [state] [Unobservable].
  bool? _polledForExit(int fd) {
    final pollfd = pkg_ffi.calloc<_Pollfd>();
    try {
      for (var attempt = 0; attempt < _pollAttempts; attempt++) {
        pollfd.ref
          ..fd = fd
          ..events = _pollin
          ..revents = 0;
        final result = _poll(pollfd, 1, 0);
        if (result >= 0) {
          return result > 0 && (pollfd.ref.revents & _pollin) != 0;
        }
      }
      return null;
    } finally {
      pkg_ffi.calloc.free(pollfd);
    }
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
