import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'camera.dart';
import 'queue_store.dart';
import 'session.dart';
import 'settings.dart';

/// The photo taken with each major action: captured at once, sent when a backend answers.
///
/// Kept on disk like the outbox, capped so a long outage cannot fill the device. A photo that never gets
/// taken (no camera, permission refused) is simply absent; the action itself is never blocked by it.
///
/// The disk is [store]: on a device a [FolderStore], a file per photo. In the preference store, where builds
/// before 2026-11-12 kept them, every photo taken or sent rewrote all the waiting ones (megabytes in an
/// outage), and so did every tap that touched the outbox beside them.
class PhotoQueue extends ChangeNotifier {
  PhotoQueue(
    this.api,
    this.settings,
    this.camera,
    this.session, {
    required this.store,
    this.keep = 50,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  /// Where builds before 2026-11-12 kept the queue in the preference store, and what names a photo.
  static const legacyKey = 'photos';
  static const idField = 'photo_id';

  final PosApi api;
  final Settings settings;
  final EventCamera camera;
  final Session session;
  final QueueStore store;
  final int keep;

  /// What is waiting, oldest first. A photo the disk holds is kept here without its picture (`jpeg_b64`),
  /// which is read from its file when its turn comes: fifty pictures are a megabyte and more that would sit
  /// in memory through an outage. Only a photo the disk would not take keeps its picture here.
  final List<Map<String, dynamic>> _pending = [];
  Future<void>? _inflight;
  Timer? _retry;
  int _holds = 0; // answers in a row that left a photo waiting
  int _named = 0; // goes into every photo's name
  bool _disposed = false;
  int taken = 0;

  int get pending => _pending.length;

  @visibleForTesting
  List<Map<String, dynamic>> get waiting => List.unmodifiable(_pending);

  /// The store read one photo at a time, when it can be ([FolderStore]).
  ItemReader? get _reader => switch (store) {
    final ItemReader reader => reader,
    _ => null,
  };

  static Map<String, dynamic> _head(Map<String, dynamic> photo) => {...photo}..remove('jpeg_b64');

  /// Takes up the queue as the last run left it. With [legacy], the preference store, photos a build before
  /// 2026-11-12 left there are taken over first and removed from it.
  Future<void> restore({SharedPreferences? legacy}) async {
    final kept = await restoreQueue(store, legacy: legacy, key: legacyKey, id: idField);
    _pending.addAll(_reader == null ? kept : kept.map(_head));
    if (_pending.isNotEmpty) unawaited(flush());
  }

  /// Snap the operator and queue the picture against `opId`. Never throws, never waits on the network.
  Future<void> capture(String event, {String? opId}) async {
    final bytes = await camera.snap();
    if (bytes == null || _disposed) return;
    taken += 1;
    final at = _clock();
    final photo = <String, dynamic>{
      // The time and a count of this run's photos: two taken within the clock's smallest step, or after
      // the clock was set back, are still two photos to the hub, which keeps one per name.
      'photo_id': '${settings.device}${at.microsecondsSinceEpoch.toRadixString(36)}-${(_named++).toRadixString(36)}',
      'device': settings.device,
      'event': event,
      'op_id': opId,
      'staff_id': session.staff?.staffId,
      'taken_at': at.millisecondsSinceEpoch / 1000,
      'jpeg_b64': base64Encode(bytes),
    };
    // In the queue whole until its file is written: a flush that comes to it first sends it from here.
    _pending.add(photo);
    final pushedOut = <Map<String, dynamic>>[];
    while (_pending.length > keep) {
      pushedOut.add(_pending.removeAt(0));
    }
    try {
      await store.add([photo]);
      if (_reader != null) {
        // On disk now: read from there when its turn comes. (Another map, not this one with the picture
        // taken out: a flush may be sending this one right now.)
        final at = _pending.indexWhere((waiting) => identical(waiting, photo));
        if (at >= 0) _pending[at] = _head(photo);
      }
      if (pushedOut.isNotEmpty) await store.remove(pushedOut, empty: false);
    } on FileSystemException {
      // A disk that takes no write: the photo stays in memory, whole, and goes from there.
    }
    if (_disposed) return;
    notifyListeners();
    unawaited(flush());
  }

  Future<void> flush() {
    if (_disposed) return Future.value();
    return _inflight ??= _flush().whenComplete(() => _inflight = null);
  }

  Future<void> _flush() async {
    _retry?.cancel();
    while (_pending.isNotEmpty && !_disposed) {
      final photo = _pending.first;
      final whole = photo.containsKey('jpeg_b64') ? photo : await _reader?.read(photo[idField]);
      if (_disposed) return;
      var gone = whole == null; // its file is no longer there, or cannot be read: nothing to send
      if (whole != null) {
        try {
          await api.putPhoto(whole);
        } on ApiException catch (err) {
          if (_disposed) return;
          final status = err.status;
          if (status == null || status >= 500) {
            _again(const Duration(seconds: 5));
            return;
          }
          // Let go of only when the hub says it of the photo itself (not a picture, too big). Any other
          // answer (sign in again, too many requests, a page that is not the hub's) leaves it waiting.
          if (!((status == 400 || status == 413 || status == 422) && (status == 413 || err.said != null))) {
            _holds += 1;
            _again(Duration(seconds: min(60, 5 << min(_holds - 1, 4))));
            return;
          }
        }
        if (_disposed) return;
        _holds = 0;
        gone = true;
      }
      if (!gone) continue;
      // By what it is, not where it was: a photo taken meanwhile may have pushed this one out already.
      _pending.removeWhere((waiting) => waiting[idField] == photo[idField]);
      try {
        await store.remove([photo], empty: _pending.isEmpty);
      } on FileSystemException {
        // still on disk: sent once more after a restart, which the hub ignores
      }
      if (_disposed) return;
      notifyListeners();
    }
  }

  void _again(Duration wait) {
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(wait, flush);
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }
}
