import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mishaps.dart';

/// What this device keeps from its last reads so it can still take orders when no backend answers (ADR 6,
/// capture-only mode): the menu, every dish's sizes and choices, the floor plan and the tax rates, each
/// with the time it was read. The backend stays the authority: a saved answer is used only when nothing
/// answers, and the status details show its age.
///
/// Each answer is a file of its own in a folder of the app's, with an index of what is saved and when. The
/// menu alone is a couple of hundred kilobytes and every dish's choices together over ten megabytes: far too
/// much for the preference store, which keeps everything in one plist or XML file and rewrites it whole on
/// every write (and did, once per dish, every time an order opened, before 2026-11-12). The dishes of a
/// menu revision are saved together ([saveItems]), and the revision is kept, so they are read from a backend
/// once per revision per device, not once per screen.
///
/// Saving is best effort. A disk that takes no write (full, read-only) costs the saved copy, never the read
/// it was a copy of: no save throws for it, the last copy that was saved stays the one read back, and the
/// next save is tried as if nothing had happened ([trouble] says what the disk said).
class ReadCache {
  ReadCache._(this.folder, this._now);

  /// The app's own cache, in its support folder.
  static Future<ReadCache> load() async =>
      open(Directory('${(await getApplicationSupportDirectory()).path}/read_cache'));

  /// The cache in [folder], made if it is not there. The index is read now, the answers on demand; the
  /// tax rates, which a check needs the moment it is drawn, are read now too ([peek]).
  static Future<ReadCache> open(Directory folder, {DateTime Function()? now}) async {
    final cache = ReadCache._(folder, now ?? DateTime.now);
    await cache._open();
    return cache;
  }

  /// The answers a screen needs without waiting on a file: kept in memory as well, for [peek]. The tax
  /// rates and the rule the cent is rounded by are what a check is estimated from while it is drawn, and
  /// `offers` is what the hub does for a check, by which it is laid out.
  static const inMemory = {'taxes', 'cent_rounding', 'offers'};

  static const _indexName = 'index.json';

  final Directory folder;
  final DateTime Function() _now;
  final Map<String, DateTime> _at = {}; // what is saved, and when
  final Map<String, int> _itemsRevision = {}; // channel:locale -> the menu revision whose dishes are all saved
  final Map<String, String> _memory = {}; // the in-memory answers, as their JSON text
  final Set<String> _unsaved = {}; // in-memory answers the disk refused: written again though unchanged
  Future<void>? _writes; // the index write in hand: the next one waits for it, whether or not it failed
  // The answers on their way to the disk without their reader waiting ([keepText]): the last one handed over
  // under each name, and the write in hand for it, which the next one waits for.
  final Map<String, _OnItsWay> _coming = {};
  final Map<String, Future<void>> _keeping = {};
  int _parts = 0; // names the files being written apart
  DateTime _indexAt = DateTime.fromMillisecondsSinceEpoch(0); // when the index was last written

  /// What the disk answered to the last write, when it refused it; null once a write works again.
  String? get trouble => _trouble;
  String? _trouble;

  Future<void> _open() async {
    await folder.create(recursive: true);
    await _clearPartial();
    try {
      final index = jsonDecode(await _file(_indexName).readAsString()) as Map<String, dynamic>;
      for (final MapEntry(key: name, value: at) in (index['saved'] as Map<String, dynamic>? ?? const {}).entries) {
        _at[name] = DateTime.fromMillisecondsSinceEpoch(at as int);
      }
      for (final MapEntry(key: menu, value: revision)
          in (index['items_revision'] as Map<String, dynamic>? ?? const {}).entries) {
        _itemsRevision[menu] = revision as int;
      }
    } on FileSystemException {
      // nothing saved yet
    } on FormatException {
      // a write that did not finish: this device starts over, as it would with nothing saved
    } on TypeError {
      // JSON, and not an index as this app writes one: it starts over just the same, with what was read of
      // the index so far forgotten. (Thrown where the app starts, this was a window that never drew.)
      _at.clear();
      _itemsRevision.clear();
    }
    for (final name in inMemory) {
      if (!_at.containsKey(name)) continue;
      final text = await _read(name);
      if (text != null) _memory[name] = text;
    }
  }

  /// The saved answer under `name`, or null when there is none (or the file did not get written whole).
  Future<Map<String, dynamic>?> get(String name) async {
    // An answer on its way to the disk ([keepText]) is the one to read back, from here: a hub that went
    // away the moment after it answered is no reason to say nothing was saved, or to wait for a file.
    if (_coming[name] case final coming?) return _object(coming.text);
    if (!_at.containsKey(name)) return null;
    final text = _memory[name] ?? await _read(name);
    if (text == null) return null;
    final answer = _object(text);
    if (answer == null) await _forget(name);
    return answer;
  }

  /// A saved answer kept in memory ([inMemory]), without waiting: the tax rates while a check is drawn.
  /// One that is damaged reads as none saved and is forgotten, as [get] does: every check asks for the tax
  /// rates as it is drawn, and a file cut short must not stop each of them, at every start.
  Map<String, dynamic>? peek(String name) {
    final text = _memory[name];
    if (text == null) return null;
    final answer = _object(text);
    if (answer == null) {
      _memory.remove(name);
      unawaited(_forget(name));
    }
    return answer;
  }

  /// The object a saved text holds, or null when it holds none: cut short, or JSON of another shape.
  static Map<String, dynamic>? _object(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Whether an answer is saved under `name`, or on its way to the disk ([keepText]): [get] hands it over
  /// either way.
  bool has(String name) => _at.containsKey(name) || _coming.containsKey(name);

  /// When `name` was last saved, or handed over to be.
  DateTime? readAt(String name) => _coming[name]?.at ?? _at[name];

  /// The names saved under a prefix, e.g. every size of one dish.
  Iterable<String> names(String prefix) => _coming.isEmpty
      ? _at.keys.where((k) => k.startsWith(prefix))
      : {..._at.keys, ..._coming.keys}.where((k) => k.startsWith(prefix));

  /// Saves an answer. One kept in memory that has not changed is not written again (the tax rates come with
  /// every check read, every two seconds while an order is open), so [readAt] says when the answer last changed.
  Future<void> put(String name, Map<String, dynamic> json) async {
    final text = jsonEncode(json);
    if (inMemory.contains(name)) {
      if (_memory[name] == text && !_unsaved.contains(name)) return;
      _memory[name] = text;
    }
    if (!await _saved(() => _write(fileName(name), text))) {
      if (inMemory.contains(name)) _unsaved.add(name);
      return;
    }
    _unsaved.remove(name);
    _at[name] = _now();
    await _saved(_saveIndex);
  }

  /// Saves an answer as the JSON text it came as from a backend, so the menu (a couple of hundred kilobytes)
  /// is not encoded again on the UI thread just to be written. The text must be a JSON object: [get] decodes
  /// it. For the answers kept in memory use [put].
  Future<void> putText(String name, String text) async {
    assert(!inMemory.contains(name), 'put() keeps $name in memory');
    if (!await _saved(() => _write(fileName(name), text))) return;
    _at[name] = _now();
    await _saved(_saveIndex);
  }

  /// [putText] for a read that hands its answer to the screen first: nobody waits for the disk (two flushed
  /// files, the answer and the index, used to stand between a hub's answer and the screen that asked:
  /// audit of 2026-12-24, part 4). Until the disk has it the answer counts as saved and is read back from
  /// here ([has], [get]); one the disk refuses is let go of, and the copy saved before it stands. Saves of
  /// one name are written in the order they came, and one that fails is not in the way of the next: no
  /// save here ever ends in an error (nobody waits for it to hear one).
  void keepText(String name, String text) {
    assert(!inMemory.contains(name), 'put() keeps $name in memory');
    final mine = _OnItsWay(text, _now());
    _coming[name] = mine;
    final before = _keeping[name];
    late final Future<void> written;
    written = () async {
      try {
        await before;
        await putText(name, text);
      } on Object catch (err, trace) {
        // Not a disk that refused (that is [trouble]): something nobody wrote for. The copy is lost, the
        // read stands, and it is kept for whoever looks under Settings.
        Mishaps.shared.record(err, trace, where: 'saving what a hub answered');
      } finally {
        if (identical(_coming[name], mine)) _coming.remove(name);
        if (identical(_keeping[name], written)) unawaited(_keeping.remove(name)); // (itself: nothing to wait for)
      }
    }();
    _keeping[name] = written;
  }

  /// Done when every answer handed to [keepText] so far is on the disk, or was refused by it.
  Future<void> settled() async {
    while (_keeping.isNotEmpty) {
      await _keeping.values.first;
    }
  }

  /// How long the index may run behind the times in memory: see [touch].
  static const indexEvery = Duration(minutes: 5);

  /// A backend just said the saved answer under `name` is still the one it would give: it counts as read
  /// now ([readAt], the age the status details show). The floor is confirmed every two seconds while its
  /// screen is up, so the time is kept in memory and the index written at most every [indexEvery]: a device
  /// that loses power may think its copies up to that much older than they are.
  Future<void> touch(String name) async {
    if (!_at.containsKey(name)) return;
    final now = _now();
    _at[name] = now;
    if (now.difference(_indexAt).abs() >= indexEvery) await _saved(_saveIndex);
  }

  /// Every dish of a menu at `revision`, already as JSON text (encoded off the UI thread), under the names
  /// [PosApi] reads them back by. Dishes saved for that menu and language before, and no longer on it, go.
  /// False when the disk refused: the revision is then not kept, so the dishes are asked for again.
  Future<bool> saveItems(
    Map<String, String> encoded, {
    required int revision,
    String channel = 'pos',
    String locale = 'en',
  }) => _saved(() async {
    final stale = [
      for (final name in names('item:'))
        if (name.endsWith(':$locale') && !encoded.containsKey(name)) name,
    ];
    for (final MapEntry(key: name, value: text) in encoded.entries) {
      await _write(fileName(name), text);
    }
    final when = _now();
    for (final name in encoded.keys) {
      _at[name] = when;
    }
    for (final name in stale) {
      _at.remove(name);
      await _delete(name);
    }
    _itemsRevision['$channel:$locale'] = revision;
    await _saveIndex();
  });

  /// The menu revision whose dishes are all saved for this channel and language, or null for none yet.
  int? itemsRevision({String channel = 'pos', String locale = 'en'}) => _itemsRevision['$channel:$locale'];

  /// A menu is saved: this device can take orders against it while nothing answers.
  bool get hasMenu => names('menu:').isNotEmpty;

  /// When the menu was last read from a backend (the oldest of the saved menus, to be safe).
  DateTime? get menuAt {
    DateTime? oldest;
    for (final name in names('menu:')) {
      final at = readAt(name)!;
      if (oldest == null || at.isBefore(oldest)) oldest = at;
    }
    return oldest;
  }

  /// Removes what builds before 2026-11-12 saved in the preference store (`read:…` and `read_at:…`), one
  /// key at a time with a [pause] between, so the store, which rewrites itself on every change, shrinks back
  /// to the settings and the outbox without holding up the screen. How many keys went.
  static Future<int> forgetLegacy(SharedPreferences prefs, {Duration pause = const Duration(milliseconds: 50)}) async {
    final legacy = prefs.getKeys().where((k) => k.startsWith('read:') || k.startsWith('read_at:')).toList();
    for (final key in legacy) {
      await prefs.remove(key);
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
    return legacy.length;
  }

  // Files ------------------------------------------------------------------------------------------------

  File _file(String fileName) => File('${folder.path}/$fileName');

  /// The file an answer is kept in: its name with every character outside letters, digits, `_` and `-`
  /// written as `%XX`, so `menu:pos:en` and `item:J55|dinner/sushi:en` are plain file names in one folder.
  static String fileName(String name) {
    final out = StringBuffer();
    for (final unit in utf8.encode(name)) {
      final c = String.fromCharCode(unit);
      final plain = (unit >= 0x30 && unit <= 0x39) || (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A);
      if (plain || c == '_' || c == '-') {
        out.write(c);
      } else {
        out.write('%${unit.toRadixString(16).padLeft(2, '0').toUpperCase()}');
      }
    }
    return '$out.json';
  }

  Future<String?> _read(String name) async {
    try {
      return await _file(fileName(name)).readAsString();
    } on FileSystemException {
      await _forget(name);
      return null;
    }
  }

  /// Written beside the file it replaces, on the disk before it is moved over it, so a crash or a power cut
  /// leaves the old answer or the new one whole. Each write has a file of its own to write to: two saves of
  /// one answer at once (two screens reading the floor) used to share one, and one of them failed.
  Future<void> _write(String fileName, String text) async {
    final file = _file(fileName);
    final partial = File('${file.path}.${_parts++}$_partial');
    try {
      await partial.writeAsString(text, flush: true);
      await partial.rename(file.path);
    } on FileSystemException {
      try {
        await partial.delete();
      } on FileSystemException {
        // never made, or the disk will not even take that
      }
      rethrow;
    }
  }

  static const _partial = '.part';

  /// Removes what a write cut short left (the app was closed, the power went): nothing reads those files.
  Future<void> _clearPartial() async {
    try {
      await for (final entry in folder.list()) {
        if (entry is File && entry.path.endsWith(_partial)) await entry.delete();
      }
    } on FileSystemException {
      // they are in nobody's way
    }
  }

  /// Runs a save; false, with [trouble] set, when the disk refused it.
  Future<bool> _saved(Future<void> Function() save) async {
    try {
      await save();
      _trouble = null;
      return true;
    } on FileSystemException catch (err) {
      _trouble = err.osError?.message ?? err.message;
      debugPrint('read cache: $err');
      return false;
    }
  }

  Future<void> _delete(String name) async {
    try {
      await _file(fileName(name)).delete();
    } on FileSystemException {
      // already gone
    }
  }

  /// An answer that is not there after all (its file gone, or not written whole) is dropped from the index.
  Future<void> _forget(String name) async {
    _at.remove(name);
    _memory.remove(name);
    await _saved(_saveIndex);
  }

  /// Writes the index as it stands when its turn comes, after the index write in hand. One that failed is
  /// not in the way of the next: the chain used to keep the first error and answer it to every save after,
  /// so one refused write stopped every read that wanted its copy kept until the app was started again.
  Future<void> _saveIndex() async {
    final before = _writes;
    final mine = Completer<void>();
    _writes = mine.future;
    _indexAt = _now();
    try {
      if (before != null) await before;
      await _write(
        _indexName,
        jsonEncode({
          'saved': {for (final MapEntry(key: name, value: at) in _at.entries) name: at.millisecondsSinceEpoch},
          'items_revision': _itemsRevision,
        }),
      );
    } finally {
      if (identical(_writes, mine.future)) _writes = null;
      mine.complete();
    }
  }
}

/// An answer handed to [ReadCache.keepText] that the disk does not have yet: as it came, and when.
class _OnItsWay {
  _OnItsWay(this.text, this.at);
  final String text;
  final DateTime at;
}
