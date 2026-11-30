// What a screen keeps in files (audit of 2026-11-29, 3.3): the saved reads, the audit photos and the taps
// not sent yet. One write the disk refuses must not cost the writes after it, a replace cut short must
// leave a queue, and a file that is only ever added to must not grow for ever.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/queue_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'capture_only_test.dart' show harness;

/// A disk a test can make refuse writes, and that remembers how each file was written.
class Disk {
  /// The paths whose writes are refused, as a full disk refuses them.
  bool Function(String path) refuses = (_) => false;

  /// Every write asked for: the path, and whether it was to be on the disk before the call came back.
  final writes = <(String, bool)>[];

  Future<T> on<T>(Future<T> Function() body) =>
      IOOverrides.runZoned(body, createFile: (path) => _DiskFile(_real(path), this));

  static File _real(String path) => Zone.root.run(() => File(path));
}

class _DiskFile implements File {
  _DiskFile(this.real, this.disk);

  final File real;
  final Disk disk;

  @override
  String get path => real.path;
  @override
  Uri get uri => real.uri;
  @override
  Directory get parent => real.parent;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    disk.writes.add((path, flush));
    if (disk.refuses(path)) throw FileSystemException('No space left on device', path);
    await real.writeAsString(contents, mode: mode, encoding: encoding, flush: flush);
    return this;
  }

  @override
  Future<File> rename(String newPath) async {
    await real.rename(newPath);
    return _DiskFile(Disk._real(newPath), disk);
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) => real.readAsString(encoding: encoding);
  @override
  String readAsStringSync({Encoding encoding = utf8}) => real.readAsStringSync(encoding: encoding);
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) => real.delete(recursive: recursive);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<Directory> folder() async {
    final dir = await Directory.systemTemp.createTemp('pos_saved');
    addTearDown(() => dir.delete(recursive: true));
    return dir;
  }

  List<String> names(Directory dir) => [for (final f in dir.listSync()) f.uri.pathSegments.last]..sort();

  group('the saved reads', () {
    test('a read is not lost because its copy could not be saved', () async {
      final dir = await folder();
      final disk = Disk();
      await disk.on(() async {
        final cache = await ReadCache.open(dir);
        await cache.putText('menu:pos:en', '{"revision":1}');
        disk.refuses = (_) => true; // the disk fills
        // The hub answered: the menu on the screen is the new one whether or not a copy could be kept.
        await cache.putText('menu:pos:en', '{"revision":2}');
        await cache.put('taxes', {'tax_rate_pct': '7.00'});
        await cache.touch('menu:pos:en');
        expect(await cache.get('menu:pos:en'), {'revision': 1}, reason: 'the last copy that was saved');
        expect(cache.peek('taxes'), {'tax_rate_pct': '7.00'}, reason: 'a check is still drawn with its tax');
      });
    });

    test('a hub that answers still serves the menu, the floor and a check when the disk takes no write', () async {
      final disk = Disk()..refuses = (_) => true;
      await disk.on(() async {
        final (_, api, _, cache) = await harness();
        final (revision, menus) = await api.menus();
        expect(menus, isNotEmpty);
        await api.floor();
        await api.check('o1');
        expect(await api.prefetchItems(revision: revision), 0, reason: 'none of the dishes could be kept');
        expect(cache.hasMenu, isFalse);
        expect(cache.trouble, contains('No space left'));
      });
    });

    test('after a write the disk refused, the next ones are saved', () async {
      final dir = await folder();
      final disk = Disk()..refuses = (path) => path.contains('index.json');
      await disk.on(() async {
        final cache = await ReadCache.open(dir);
        try {
          await cache.putText('menu:pos:en', '{"revision":1}'); // its file is written, the list of files is not
        } on FileSystemException {
          // what a build before the audit answered
        }
        disk.refuses = (_) => false; // somebody made room
        await cache.putText('floor', '{"rooms":[]}');
        await cache.put('taxes', {'tax_rate_pct': '7.00'});
      });
      final again = await ReadCache.open(dir); // the app starts over
      expect(await again.get('floor'), {'rooms': <Object?>[]});
      expect(await again.get('menu:pos:en'), {'revision': 1});
      expect(again.peek('taxes'), {'tax_rate_pct': '7.00'});
    });

    test('tax rates the disk refused are saved the next time they come, changed or not', () async {
      final dir = await folder();
      final disk = Disk()..refuses = (_) => true;
      await disk.on(() async {
        final cache = await ReadCache.open(dir);
        await cache.put('taxes', {'tax_rate_pct': '7.00'});
        disk.refuses = (_) => false;
        await cache.put('taxes', {'tax_rate_pct': '7.00'}); // the same answer, two seconds later
      });
      expect((await ReadCache.open(dir)).peek('taxes'), {'tax_rate_pct': '7.00'});
    });

    test('two saves of the same answer at once both land, and the copy is one of them whole', () async {
      final dir = await folder();
      final cache = await ReadCache.open(dir);
      final one = jsonEncode({'revision': 1, 'pad': 'a' * 200000});
      final two = jsonEncode({'revision': 2, 'pad': 'b' * 200000});
      await Future.wait([cache.putText('menu:pos:en', one), cache.putText('menu:pos:en', two)]);
      final kept = File('${dir.path}/${ReadCache.fileName('menu:pos:en')}').readAsStringSync();
      expect(kept == one || kept == two, isTrue, reason: 'a copy made of two answers');
      expect(names(dir).where((n) => n.endsWith('.part')), isEmpty);
    });

    test('a copy is on the disk before it takes the place of the last one', () async {
      final dir = await folder();
      final disk = Disk();
      await disk.on(() async {
        final cache = await ReadCache.open(dir);
        await cache.putText('menu:pos:en', '{"revision":1}');
        await cache.saveItems({'item:J55|:en': '{"item":"J55"}'}, revision: 1);
      });
      expect(disk.writes, isNotEmpty);
      expect(
        [
          for (final (path, flushed) in disk.writes)
            if (!flushed) path,
        ],
        isEmpty,
        reason: 'moved over the old copy while still in the air: a power cut leaves an empty menu',
      );
    });

    test('what a write cut short left behind is cleared, at once or at the next start', () async {
      final dir = await folder();
      File('${dir.path}/${ReadCache.fileName('menu:pos:en')}.part').writeAsStringSync('{"revi'); // an older build's
      File('${dir.path}/${ReadCache.fileName('floor')}.3.part').writeAsStringSync('{"roo');
      final disk = Disk();
      await disk.on(() async {
        final cache = await ReadCache.open(dir);
        expect(names(dir).where((n) => n.endsWith('.part')), isEmpty, reason: 'left by a crash');
        await cache.putText('floor', '{"rooms":[]}');
        disk.refuses = (_) => true;
        await cache.putText('floor', '{"rooms":[1]}');
      });
      expect(names(dir).where((n) => n.endsWith('.part')), isEmpty, reason: 'left by the write that failed');
    });
  });

  group('the folder of photos', () {
    Map<String, dynamic> photo(String id, [String jpeg = 'AAAA']) => {'photo_id': id, 'jpeg_b64': jpeg};

    test('a replace that fails halfway leaves the queue as it was', () async {
      final dir = await folder();
      final store = FolderStore(dir, id: 'photo_id');
      final a = photo('a'), b = photo('b');
      await store.add([a, b]);
      final before = names(dir);
      await expectLater(
        store.replace([
          photo('c'),
          {'photo_id': 'd', 'jpeg_b64': Object()}, // cannot be written
        ]),
        throwsA(anything),
      );
      expect(names(dir), before, reason: 'the old photos went before the new ones were there');
      expect(await store.read('a'), a);
      expect(await FolderStore(dir, id: 'photo_id').load(), [a, b]);
    });

    test('a replace keeps the new order, and the old files go only after', () async {
      final dir = await folder();
      final store = FolderStore(dir, id: 'photo_id');
      final a = photo('a'), b = photo('b'), c = photo('c');
      await store.add([a, b]);
      await store.replace([c, b, a]);
      expect(await FolderStore(dir, id: 'photo_id').load(), [c, b, a]);
      expect(names(dir), hasLength(3));
      expect(await store.read('b'), b);
      await store.remove([c, b, a], empty: true);
      expect(names(dir), isEmpty);
    });

    test('a replace writes the queue as it was when asked, whatever its owner does with the list after', () async {
      final dir = await folder();
      final store = FolderStore(dir, id: 'photo_id');
      final a = photo('a'), b = photo('b'), c = photo('c');
      final queue = [a, b];
      final replaced = store.replace(queue);
      queue
        ..removeAt(0) // the front was sent meanwhile
        ..add(c); // and a new one came, which has a write of its own
      await replaced;
      expect(await FolderStore(dir, id: 'photo_id').load(), [a, b]);
    });

    test('a replace cut short by a crash reads back each photo once', () async {
      final dir = await folder();
      final a = photo('a'), b = photo('b');
      await FolderStore(dir, id: 'photo_id').add([a, b]);
      // The app died after writing the first file of the new queue: the old files are still there.
      File('${dir.path}/000000000003.json').writeAsStringSync(jsonEncode(a));
      final again = FolderStore(dir, id: 'photo_id');
      final read = await again.load();
      expect(read.map((p) => p['photo_id']).toList()..sort(), ['a', 'b'], reason: 'a photo sent twice over');
      expect(names(dir), hasLength(2));
      await again.remove(read, empty: true);
      expect(names(dir), isEmpty, reason: 'a file nothing names any more is never removed');
    });
  });

  group('the journal', () {
    Map<String, dynamic> op(int n) => {
      'op_id': 'op$n',
      'order_id': 'o1',
      'kind': 'add_line',
      'data': {'item': 'Crab Rangoon', 'qty': 1},
    };
    int tombstones(File file) =>
        const LineSplitter().convert(file.readAsStringSync()).where((l) => l.startsWith('-')).length;

    test('is written out as the queue alone when the app starts', () async {
      final file = File('${(await folder()).path}/outbox.log');
      final store = JournalStore(file, id: 'op_id');
      await store.add([op(1), op(2)]);
      await store.add([op(3)]);
      await store.remove([op(1)], empty: false);
      await store.remove([op(3)], empty: false);
      expect(tombstones(file), 2);
      final again = JournalStore(file, id: 'op_id');
      expect(await again.load(), [op(2)]);
      expect(file.readAsStringSync(), '${jsonEncode([op(2)])}\n', reason: 'what left is still spelled out');
      await again.add([op(4)]);
      expect(await JournalStore(file, id: 'op_id').load(), [op(2), op(4)]);
    });

    test('a file with nothing to cut is not written again at the start', () async {
      final file = File('${(await folder()).path}/outbox.log');
      await JournalStore(file, id: 'op_id').add([op(1), op(2)]);
      final text = file.readAsStringSync();
      final stamp = file.lastModifiedSync();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(await JournalStore(file, id: 'op_id').load(), [op(1), op(2)]);
      expect(file.readAsStringSync(), text);
      expect(file.lastModifiedSync(), stamp);
    });

    test('is still read at the start when the disk will not have it written out again', () async {
      final file = File('${(await folder()).path}/outbox.log');
      final store = JournalStore(file, id: 'op_id');
      await store.add([op(1), op(2)]);
      await store.remove([op(1)], empty: false); // a line to cut: the next start writes the file out again
      final disk = Disk()..refuses = (_) => true; // full, or mounted read-only
      await disk.on(() async {
        final again = JournalStore(file, id: 'op_id');
        expect(await again.load(), [op(2)], reason: 'the app did not start, with an order waiting in the file');
      });
      expect(await JournalStore(file, id: 'op_id').load(), [op(2)]);
    });

    test('a last line cut short is no reason not to start on a disk that takes no write', () async {
      final file = File('${(await folder()).path}/outbox.log');
      await JournalStore(file, id: 'op_id').add([op(1)]);
      file.writeAsStringSync('\n[{"op_id":"op2","ord', mode: FileMode.append); // the power went mid-write
      final disk = Disk()..refuses = (_) => true;
      await disk.on(() async {
        expect(await JournalStore(file, id: 'op_id').load(), [op(1)]);
      });
    });

    test('a queue an older build left stays where it was when the disk will not take it over', () async {
      SharedPreferences.setMockInitialValues({
        'outbox': [jsonEncode(op(1))],
      });
      final prefs = await SharedPreferences.getInstance();
      final file = File('${(await folder()).path}/outbox.log');
      Future<List<Map<String, dynamic>>> start() => restoreQueue(
        JournalStore(file, id: 'op_id'),
        legacy: prefs,
        key: 'outbox',
        id: 'op_id',
      );
      final disk = Disk()..refuses = (_) => true;
      await disk.on(() async {
        expect(await start(), [op(1)], reason: 'the app did not start');
      });
      expect(prefs.getStringList('outbox'), hasLength(1), reason: 'taken out of the only place it was kept');
      // somebody made room: it is taken over at the next start
      expect(await start(), [op(1)]);
      expect(prefs.getStringList('outbox'), isNull);
      expect(await JournalStore(file, id: 'op_id').load(), [op(1)]);
    });

    test('is written out as the queue was when that was asked, whatever is rung in meanwhile', () async {
      final file = File('${(await folder()).path}/outbox.log');
      final store = JournalStore(file, id: 'op_id');
      final queue = [op(1), op(2)];
      final writes = [
        store.add([op(0)]),
      ]; // a write still going
      writes.add(store.replace(queue)); // the whole queue, written when its turn comes
      queue.add(op(3)); // a tap meanwhile: in its owner's list at once, and in the file by a write of its own
      writes.add(store.add([op(3)]));
      await Future.wait(writes);
      expect(await JournalStore(file, id: 'op_id').load(), [op(1), op(2), op(3)], reason: 'the tap is there twice');
    });

    test('does not grow for ever while the queue never empties', () async {
      // What the hub did not take (the set-aside pile) and a queue held through a long outage never empty:
      // one in at the back, one out at the front, tap after tap.
      final file = File('${(await folder()).path}/outbox_refused.log');
      final store = JournalStore(file, id: 'op_id');
      await store.add([for (var n = 0; n < 20; n++) op(n)]);
      var most = 0;
      for (var n = 20; n < 1520; n++) {
        await store.add([op(n)]);
        await store.remove([op(n - 20)], empty: false);
        if (n % 100 == 0 && file.lengthSync() > most) most = file.lengthSync();
      }
      expect(tombstones(file), lessThanOrEqualTo(500), reason: 'a line for every step that ever left');
      expect(most, lessThan(120 * 1024), reason: 'the file at its largest');
      final back = await JournalStore(file, id: 'op_id').load();
      expect(back, [for (var n = 1500; n < 1520; n++) op(n)]);
    });
  });
}
