import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:typed_data';

const _solSocket = 1;
// The asm-generic value, correct for the x86-64 and arm64 boxes this runs
// on; wrong on alpha, mips, parisc and sparc, which define their own.
const _soPeerPidfd = 77;

final int Function(int) _libcClose = ffi.DynamicLibrary.process()
    .lookupFunction<ffi.Int32 Function(ffi.Int32), int Function(int)>('close');

/// The pidfd of whoever is on the other end of [socket], via `SO_PEERPIDFD`
/// — a reference to the peer's task that the kernel keeps valid even once
/// the pid number itself is reused by something else. Null off Linux, or
/// where the socket option isn't readable (the peer is gone, or this isn't
/// actually a connected Unix-domain socket). The caller owns the returned
/// fd and must [closePidfd] it.
int? pidfdOfSocket(Socket socket) {
  if (!Platform.isLinux) return null;
  try {
    final bytes = socket.getRawOption(
      RawSocketOption(_solSocket, _soPeerPidfd, Uint8List(4)),
    );
    return ByteData.sublistView(bytes).getInt32(0, Endian.host);
  } on SocketException {
    return null;
  }
}

/// The pid [pidfd] currently names, read from its own fdinfo — not the pid
/// at the moment [pidfd] was taken, which the kernel blanks to -1 once that
/// task is gone (`pidfd_show_fdinfo`). Null once the task has exited and
/// been reaped, or the fdinfo line can't be read at all.
Future<int?> pidOfPidfd(int pidfd) async {
  try {
    for (final line in await File(
      '/proc/self/fdinfo/$pidfd',
    ).readAsLines()) {
      if (line.startsWith('Pid:')) {
        return int.tryParse(line.substring(4).trim());
      }
    }
  } on FileSystemException {
    return null;
  }
  return null;
}

/// Closes [pidfd]: every caller of [pidfdOfSocket] that got a non-null
/// value owns exactly one fd to close, whether or not it went on to read
/// anything through it.
void closePidfd(int pidfd) => _libcClose(pidfd);

/// Whether [pidfd] still names the same live process it did a moment ago,
/// re-reading [pidOfPidfd] and requiring the same positive pid both times
/// — the TOCTOU guard for "read something about this pid, then act on it":
/// the pid could have exited and been reaped between the two.
Future<bool> pidfdStillNames(int pidfd, int pid) async =>
    pid > 0 && await pidOfPidfd(pidfd) == pid;
