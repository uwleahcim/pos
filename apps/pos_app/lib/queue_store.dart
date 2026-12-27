import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Where a queue (the outbox, the audit photos) keeps what it holds between runs of the app.
///
/// Both queues send from the front and add at the back, and both must cost the same per tap however long
/// they are: a terminal that takes orders through a whole service with no backend (ADR 6) queues a couple of
/// thousand operations. Builds before 2026-11-12 kept each queue as one list in the preference store, which
/// encoded and rewrote the whole list on every tap: 13 ms of the UI thread per tap at 2,000 operations on a
/// fast machine, a multiple on a tablet, and megabytes rewritten once photos were waiting too.
abstract interface class QueueStore {
  /// What was kept, oldest first.
  Future<List<Map<String, dynamic>>> load();

  /// Items joined the back of the queue, as one batch: after a crash all of them are there, or none.
  Future<void> add(List<Map<String, dynamic>> items);

  /// Items left the queue (sent, refused, or pushed out by newer ones); [empty] says nothing is left.
  Future<void> remove(List<Map<String, dynamic>> items, {required bool empty});

  /// The queue is exactly [items] from now on.
  Future<void> replace(List<Map<String, dynamic>> items);
}

/// A store that reads back one item without the others: a queue of large items (the audit photos) keeps
/// only what names them in memory, and reads each one when its turn comes.
abstract interface class ItemReader {
  /// The item named [id] as it was kept, or null when it is not there or cannot be read.
  Future<Map<String, dynamic>?> read(Object? id);
}

/// A store that says what it found in its file and could not read ([JournalStore], where it is asked to).
abstract interface class SaysUnread {
  /// The lines the last [QueueStore.load] could not read as items, as they stood in the file: a line that
  /// is no record, and a last line that was cut short. They are in the file still. Whoever owns the queue
  /// keeps them elsewhere first and then writes the queue anew ([QueueStore.replace]), which is what takes
  /// them out of it.
  List<String> get unread;
}

/// Keeps nothing between runs: for tests, and for a queue that may forget.
class MemoryStore implements QueueStore {
  final items = <Map<String, dynamic>>[];

  @override
  Future<List<Map<String, dynamic>>> load() async => [...items];

  @override
  Future<void> add(List<Map<String, dynamic>> added) async => items.addAll(added);

  @override
  Future<void> remove(List<Map<String, dynamic>> removed, {required bool empty}) async =>
      items.removeWhere((item) => removed.any((r) => identical(r, item)));

  @override
  Future<void> replace(List<Map<String, dynamic>> all) async => items
    ..clear()
    ..addAll(all);
}

/// A queue of small items in one file that is only ever added to: a line per batch added (a JSON list), a
/// line per batch removed (`-` and the ids that went), and the file is cut back to nothing whenever the queue
/// empties, which with a backend answering is after every tap. Adding and removing therefore cost the size
/// of what is added or removed, never the size of the queue.
///
/// A line counts once its newline is on disk. A crash or a full disk in the middle of a write leaves a line
/// without one: it is ignored when the file is read, and every record starts on a new line, so what is
/// written next is never glued to it. Removals name ids, not positions, so a record that went missing cannot
/// make a later removal take the wrong items.
///
/// A queue that never empties (what a hub did not take, kept aside; a queue held through a long outage with
/// its oldest pushed out) would grow the file for ever: every item that ever left stays spelled out, with a
/// line saying it left. So the file is written out as the queue alone when it is read at the start, if it
/// holds anything else, and again whenever [compactAfter] items have left since. Written out, every item is a
/// line of its own: a byte that goes bad on the disk costs the one item it is in, not the queue.
///
/// A line that cannot be read (a block of zeroes where a record was, a record cut short by a power cut) is
/// left out of the queue. With [saysUnread] it is not thrown away with that: the file is left as it is, and
/// [unread] hands those lines to the queue's owner, which keeps them and says so (the outbox does:
/// docs/outbox.md, "What could not be read back"). Until the shift test of 2026-12-25 they went without a
/// word at the next start, and a dish and its send to the kitchen with them.
class JournalStore implements QueueStore, SaysUnread {
  JournalStore(this.file, {required this.id, this.saysUnread = false});

  /// How many items may leave before the file is written out as what is left.
  static const compactAfter = 500;

  final File file;

  /// The field that names an item (`op_id`).
  final String id;

  /// Whether the lines that cannot be read are kept for the queue's owner ([unread]) and not dropped.
  final bool saysUnread;

  @override
  List<String> unread = const [];

  Future<void> _writes = Future.value(); // one write after another, in the order they were asked for
  bool _made = false; // the folder is there
  int _gone = 0; // items that left since the file was last the queue alone

  @override
  Future<List<Map<String, dynamic>>> load() => _next(() async {
    final (text, items, spare, lost) = await _read();
    unread = saysUnread ? lost : const [];
    // What could not be read stays in the file until its owner has kept it elsewhere ([SaysUnread]).
    if (unread.isNotEmpty) return items;
    // Whatever is not the queue goes for good: a last line cut short (so the queue read now is the queue
    // read next time too), and the items that left with the lines that say so. A disk that refuses (full,
    // or read-only) leaves the file as it is, which reads as the same queue: the app starts all the same.
    if (text != null && (spare || (text.isNotEmpty && !text.endsWith('\n')))) {
      try {
        await _rewrite(items);
      } on FileSystemException {
        // tried again at the next start
      }
    }
    return items;
  });

  /// The file's text (null when there is no file), the queue it describes, whether it spells out more
  /// than that queue, and the lines of it that could not be read.
  Future<(String?, List<Map<String, dynamic>>, bool, List<String>)> _read() async {
    final List<int> bytes;
    try {
      bytes = await file.readAsBytes();
    } on FileSystemException {
      return (null, <Map<String, dynamic>>[], false, const <String>[]); // nothing kept yet
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final (items, spare, lost) = _parse(text, id);
    return (text, items, spare, lost);
  }

  /// The queue a journal's text describes.
  static List<Map<String, dynamic>> read(String text, String id) => _parse(text, id).$1;

  /// The queue [text] describes, whether it spells out more than that queue, and what of it is no record:
  /// the lines that could not be read as items joining the queue, and a last line that was not written
  /// whole. (A line saying what left is not one of them: left unread, its items are sent once more, which
  /// a backend ignores.)
  static (List<Map<String, dynamic>>, bool, List<String>) _parse(String text, String id) {
    final items = <Map<String, dynamic>>[];
    final lost = <String>[];
    var spare = false; // a line that is not an item still waiting
    final whole = text.lastIndexOf('\n'); // what follows the last newline did not get written whole
    for (final line in const LineSplitter().convert(whole < 0 ? '' : text.substring(0, whole))) {
      if (line.isEmpty) continue;
      try {
        if (line.startsWith('-')) {
          spare = true;
          final gone = (jsonDecode(line.substring(1)) as List).toSet();
          items.removeWhere((item) => gone.contains(item[id]));
        } else {
          // (read whole before any of it joins: a line is one tap, and is there whole or not at all)
          items.addAll([for (final item in jsonDecode(line) as List) (item as Map).cast<String, dynamic>()]);
        }
      } on FormatException {
        spare = true; // a line that is not a record: left out
        if (!line.startsWith('-')) lost.add(line);
      } on TypeError {
        spare = true; // the same
        if (!line.startsWith('-')) lost.add(line);
      }
    }
    final cut = text.substring(whole + 1);
    if (cut.trim().isNotEmpty && !cut.startsWith('-')) lost.add(cut);
    return (items, spare, lost);
  }

  @override
  Future<void> add(List<Map<String, dynamic>> items) =>
      items.isEmpty ? Future.value() : _append('\n${jsonEncode(items)}\n');

  @override
  Future<void> remove(List<Map<String, dynamic>> items, {required bool empty}) {
    if (empty) {
      // Nothing left: the file starts over. Cut short, it is whole or empty; whole, the items are sent once
      // more, which a backend ignores.
      return _next(() async {
        await _make();
        await file.writeAsString('', flush: true);
        _gone = 0;
      });
    }
    if (items.isEmpty) return Future.value();
    return _next(() async {
      await _make();
      await file.writeAsString(
        '\n-${jsonEncode([for (final item in items) item[id]])}\n',
        mode: FileMode.append,
        flush: true,
      );
      _gone += items.length;
      if (_gone < compactAfter) return;
      // Enough has left: the file becomes what is left. It costs the size of the file once in [compactAfter]
      // items, not per tap. A disk that refuses leaves the file as it is, which reads as the same queue.
      _gone = 0;
      try {
        final (text, left, _, _) = await _read();
        if (text != null) await _rewrite(left);
      } on FileSystemException {
        // tried again after as many more
      }
    });
  }

  /// The queue as it is at this call: the write may run later, behind the writes before it, and whatever
  /// joins the owner's list meanwhile gets a write of its own.
  @override
  Future<void> replace(List<Map<String, dynamic>> items) {
    final now = List.of(items);
    return _next(() => _rewrite(now));
  }

  /// Written beside the file, then moved over it: a crash leaves the old queue or the new one.
  Future<void> _rewrite(List<Map<String, dynamic>> items) async {
    await _make();
    final partial = File('${file.path}.part');
    await partial.writeAsString(
      [
        for (final item in items) '${jsonEncode([item])}\n',
      ].join(),
      flush: true,
    );
    await partial.rename(file.path);
    _gone = 0;
  }

  Future<void> _append(String text) => _next(() async {
    await _make();
    await file.writeAsString(text, mode: FileMode.append, flush: true);
  });

  Future<void> _make() async {
    if (_made) return;
    await file.parent.create(recursive: true);
    _made = true;
  }

  /// Runs [write] after the writes before it, whether or not they failed.
  Future<T> _next<T>(Future<T> Function() write) {
    final done = _writes.then((_) => write());
    _writes = done.then<void>((_) {}, onError: (_) {});
    return done;
  }
}

/// A queue of large items (a photo each), one file per item in a folder of its own, numbered in the order
/// they were added: adding writes one file, removing deletes one, and nothing else is touched.
class FolderStore implements QueueStore, ItemReader {
  FolderStore(this.folder, {required this.id});

  final Directory folder;

  /// The field that names an item (`photo_id`).
  final String id;

  final Map<Object?, String> _files = {}; // item id -> its file's name
  int _last = 0; // the highest number given out
  Future<void> _writes = Future.value();

  static final _name = RegExp(r'^(\d+)\.json$');

  @override
  Future<List<Map<String, dynamic>>> load() => _next(() async {
    await folder.create(recursive: true);
    final names = <(int, String)>[];
    await for (final entry in folder.list()) {
      final name = entry.uri.pathSegments.last;
      final match = _name.firstMatch(name);
      if (entry is! File) continue;
      if (match == null) {
        if (name.endsWith('.part')) await _delete(name); // a write that did not finish
        continue;
      }
      names.add((int.parse(match.group(1)!), name));
    }
    names.sort((a, b) => a.$1.compareTo(b.$1));
    final items = <Map<String, dynamic>>[];
    _files.clear();
    for (final (number, name) in names) {
      if (number > _last) _last = number;
      try {
        final item = (jsonDecode(await File('${folder.path}/$name').readAsString()) as Map).cast<String, dynamic>();
        // An item in two files is a [replace] the app did not live to finish: the file written last is the
        // one that counts, and the older one goes now, since nothing would name it to remove it later.
        final older = _files[item[id]];
        if (older != null) {
          items.removeWhere((other) => other[id] == item[id]);
          await _delete(older);
        }
        _files[item[id]] = name;
        items.add(item);
      } on FormatException {
        await _delete(name);
      } on FileSystemException {
        await _delete(name);
      } on TypeError {
        await _delete(name);
      }
    }
    return items;
  });

  @override
  Future<Map<String, dynamic>?> read(Object? id) => _next(() async {
    final name = _files[id];
    if (name == null) return null;
    try {
      return (jsonDecode(await File('${folder.path}/$name').readAsString()) as Map).cast<String, dynamic>();
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    } on TypeError {
      return null;
    }
  });

  @override
  Future<void> add(List<Map<String, dynamic>> items) => _next(() async {
    if (items.isEmpty) return;
    await folder.create(recursive: true);
    for (final item in items) {
      _files[item[id]] = await _put(item);
    }
  });

  /// Writes an item to the next file in line, whole or not at all; the file's name.
  Future<String> _put(Map<String, dynamic> item) async {
    final name = '${(++_last).toString().padLeft(12, '0')}.json';
    final partial = File('${folder.path}/$name.part');
    await partial.writeAsString(jsonEncode(item), flush: true);
    await partial.rename('${folder.path}/$name');
    return name;
  }

  @override
  Future<void> remove(List<Map<String, dynamic>> items, {required bool empty}) => _next(() async {
    for (final item in items) {
      final name = _files.remove(item[id]);
      if (name != null) await _delete(name);
    }
  });

  /// The new queue is written first, after the old one in the numbering, and the old files go only once all
  /// of it is there, in one turn that no other write gets into. Before the audit of 2026-11-29 the old files
  /// went first: an app closed in between, or a new item that could not be written, left no queue at all.
  /// Cut short now, the folder holds the old queue with some of the new one, or the new one with some of the
  /// old, and [load] takes each item once. The queue written is the one at this call, whatever its owner does
  /// with the list while the files are written.
  @override
  Future<void> replace(List<Map<String, dynamic>> all) {
    final items = List.of(all);
    return _next(() => _replace(items));
  }

  Future<void> _replace(List<Map<String, dynamic>> items) async {
    await folder.create(recursive: true);
    final old = _files.values.toList();
    final written = <Object?, String>{};
    try {
      for (final item in items) {
        written[item[id]] = await _put(item);
      }
    } catch (_) {
      for (final name in written.values) {
        await _delete(name); // the queue stays as it was
      }
      rethrow;
    }
    _files
      ..clear()
      ..addAll(written);
    for (final name in old) {
      await _delete(name);
    }
  }

  Future<void> _delete(String name) async {
    try {
      await File('${folder.path}/$name').delete();
    } on FileSystemException {
      // already gone
    }
  }

  Future<T> _next<T>(Future<T> Function() write) {
    final done = _writes.then((_) => write());
    _writes = done.then<void>((_) {}, onError: (_) {});
    return done;
  }
}

/// The queue [store] holds, with what a build before 2026-11-12 left in the preference store under [key] (a
/// list of JSON strings) taken over first: those items go in front of the store's own (they are older), each
/// once by [id], and the key is removed. Safe to run on every start, and to be cut short: the store is
/// written before the key is removed, and an item found in both places is taken once. A store that cannot
/// be written to does not stop the start: the items are answered, and stay under the key until it can.
Future<List<Map<String, dynamic>>> restoreQueue(
  QueueStore store, {
  required SharedPreferences? legacy,
  required String key,
  required String id,
}) async {
  final kept = await store.load();
  final texts = legacy?.getStringList(key);
  if (legacy == null || texts == null) return kept;
  final known = {for (final item in kept) item[id]};
  final old = <Map<String, dynamic>>[];
  for (final text in texts) {
    try {
      final item = (jsonDecode(text) as Map).cast<String, dynamic>();
      if (known.add(item[id])) old.add(item);
    } on FormatException {
      // not an item: nothing to keep
    } on TypeError {
      // the same
    }
  }
  final all = [...old, ...kept];
  if (old.isNotEmpty) {
    try {
      await store.replace(all);
    } on FileSystemException {
      return all; // a disk that takes no write: they stay under the key, and are taken over at the next start
    }
  }
  await legacy.remove(key);
  return all;
}
