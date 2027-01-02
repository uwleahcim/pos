import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'print_log.dart' show printerTrouble;
import 'settings.dart';
import 'why_not.dart';

/// Writes a print job's bytes to a printer on the LAN. Replaceable in tests.
typedef RawSender = Future<void> Function(String address, Uint8List data);

/// The host and the port (9100 unless it says another) of a printer's address as it is typed under
/// Location › Printers: `10.27.1.50`, `10.27.1.50:9101`, `kitchen.local`, and for IPv6 `[fe80::1]:9101`,
/// `[fe80::1]` or the bare address, which has no port in it. Throws a [FormatException] for anything else,
/// which the relay reports as the job's failure.
(String, int) printerAddress(String address) {
  final text = address.trim();
  final String host;
  final String? port;
  if (text.startsWith('[')) {
    final end = text.indexOf(']');
    final rest = end < 0 ? '' : text.substring(end + 1);
    if (end < 0 || (rest.isNotEmpty && !rest.startsWith(':'))) {
      throw FormatException('not a printer address', address);
    }
    host = text.substring(1, end);
    port = rest.isEmpty ? null : rest.substring(1);
  } else if (':'.allMatches(text).length > 1) {
    host = text; // an IPv6 address written bare: every colon is the address's own
    port = null;
  } else {
    final colon = text.indexOf(':');
    host = colon < 0 ? text : text.substring(0, colon);
    port = colon < 0 ? null : text.substring(colon + 1);
  }
  final number = port == null ? 9100 : int.tryParse(port);
  if (host.isEmpty || number == null || number < 1 || number > 65535) {
    throw FormatException('not a printer address', address);
  }
  return (host, number);
}

/// Open the raw port, send, half-close, drain the printer's status bytes, close: a reset would lose the job.
///
/// Every step has its time. A printer that has stopped (out of paper, its cover open) still takes the
/// connection and then takes no bytes: the write is given [writeTimeout] (three times [timeout] and a
/// second for every 64 KB, unless said), and then fails with a [TimeoutException] like a printer that
/// cannot be reached. Without it the send waited for ever, and the relay with it.
Future<void> sendRaw(
  String address,
  Uint8List data, {
  Duration timeout = const Duration(seconds: 4),
  Duration? writeTimeout,
}) async {
  final (host, port) = printerAddress(address);
  final writing = writeTimeout ?? timeout * 3 + Duration(seconds: data.length >> 16);
  final socket = await Socket.connect(host, port, timeout: timeout);
  socket.done.ignore(); // a printer that resets the connection fails the step in hand, and only that
  try {
    socket.add(data);
    await socket.flush().timeout(writing);
    await socket.close().timeout(writing); // our side is done writing; the printer may still answer
    await socket.drain<void>().timeout(const Duration(seconds: 2), onTimeout: () {});
  } finally {
    socket.destroy();
  }
}

/// The relay path: when the backend cannot reach a printer itself (the cloud never can, a hub when the
/// printer's path is down), this terminal claims queued jobs for the printers it knows and prints them.
///
/// It polls while enabled; a job that fails goes back to the queue at once for another relay.
class PrintRelay extends ChangeNotifier {
  PrintRelay(this.api, this.settings, {RawSender? send, this.interval = const Duration(seconds: 2)})
    : _send = send ?? sendRaw;

  final PosApi api;
  final Settings settings;
  final RawSender _send;
  final Duration interval;

  Timer? _timer;
  bool _busy = false;
  bool _disposed = false;
  List<String> _printers = const [];
  DateTime _printersAt = DateTime.fromMillisecondsSinceEpoch(0);

  int printed = 0;
  int failed = 0;

  /// What went wrong last, in the staff's words; null once a job is printed after it.
  String? lastError;
  bool get running => _timer != null;

  /// Follow the setting: start polling when relay mode is on, stop when it is off.
  void bind() {
    settings.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (settings.printRelay && _timer == null) {
      _timer = Timer.periodic(interval, (_) => unawaited(poll()));
      notifyListeners();
    } else if (!settings.printRelay && _timer != null) {
      _timer!.cancel();
      _timer = null;
      notifyListeners();
    }
  }

  /// One round: refresh the printer list now and then, claim one job, print it, report. Never throws.
  Future<bool> poll() async {
    if (_busy || _disposed) return false;
    _busy = true;
    try {
      if (DateTime.now().difference(_printersAt) > const Duration(minutes: 1)) {
        _printers = [for (final printer in await api.printers()) printer.address];
        _printersAt = DateTime.now();
      }
      // Closed while the hub was asked: it claims no job. (One already claimed is still printed and
      // reported below, so that it does not sit claimed until the hub gives up on this relay.)
      if (_disposed || _printers.isEmpty) return false;
      final job = await api.claimPrintJob(relay: settings.device, printers: _printers);
      if (job == null) return false;
      try {
        await _send(job.printer, job.bytes);
      } catch (err) {
        failed += 1;
        lastError = printerTrouble('$err');
        await api.printJobFailed(job.id, by: settings.device, error: '$err');
        _tell();
        return false;
      }
      await api.printJobDone(job.id, by: settings.device);
      printed += 1;
      lastError = null;
      _tell();
      return true;
    } catch (err) {
      lastError = err is ApiException ? whyNot(err) : '$err';
      _tell();
      return false;
    } finally {
      _busy = false;
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(_sync);
    _timer?.cancel();
    super.dispose();
  }
}
