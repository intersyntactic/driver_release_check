// A child process for the pidfd lifecycle test: connects to the Unix socket
// named by argv[0], prints its own pid so the test can cross-check what
// pidOfPidfd reads, then blocks until the parent kills it — so the test
// controls exactly when this process exits, to test "alive" vs "reaped".
import 'dart:io';

Future<void> main(List<String> args) async {
  final socket = await Socket.connect(
    InternetAddress(args[0], type: InternetAddressType.unix),
    0,
  );
  stdout.writeln(pid);
  await stdin.first; // blocks until the parent closes stdin or kills us
  socket.destroy();
}
