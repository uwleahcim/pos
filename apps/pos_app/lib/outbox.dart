import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'queue_store.dart';
import 'session.dart' show Staff;
import 'settings.dart';

/// The version of the shape of an operation's `data` that this build writes: `v` on every operation the
/// outbox stamps (docs/op-versions.md). A hub reads this version and every one before it; what is newer than
/// it reads it refuses whole (409 `newer_op`), and the outbox keeps that and asks again. So this number is
/// raised only once the hubs read the new version: never past `pos.sync.oplog.OP_VERSION` of the same
/// commit, which backend/tests/test_op_versions.py holds. An operation stays of the version it was stamped
/// with, however long it waits; one an older build left waiting says none, and is of version 1.
const opVersion = 1;

/// A hybrid logical clock stamp, written the way the backend reads it: `wall_ms-counter-node`.
class Hlc {
  Hlc({required String node, int Function()? now}) : this.lazy(node: () => node, now: now);

  /// The node is read on every stamp, so a device renamed in settings stamps with its new name at once.
  Hlc.lazy({required this._node, int Function()? now}) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String Function() _node;
  String get node => _node();
  final int Function() _now;
  int _wall = 0;
  int _counter = 0;

  String next() => nextFor(node);

  /// The next stamp, written for [node]: an operation stamped again keeps the name of the device it was
  /// taken on, which is the name the backend checks its stamp against.
  String nextFor(String node) {
    final now = _now();
    if (now > _wall) {
      _wall = now;
      _counter = 0;
    } else {
      _counter += 1;
    }
    return '${_wall.toString().padLeft(13, '0')}-${_counter.toString().padLeft(4, '0')}-$node';
  }

  /// The wall time and the counter of a stamp, or null for what is not one.
  static (int, int)? read(Object? stamp) {
    if (stamp is! String) return null;
    final first = stamp.indexOf('-');
    final second = first < 0 ? -1 : stamp.indexOf('-', first + 1);
    if (second < 0) return null;
    final wall = int.tryParse(stamp.substring(0, first));
    final counter = int.tryParse(stamp.substring(first + 1, second));
    return wall == null || counter == null ? null : (wall, counter);
  }

  /// The later of two stamps' times.
  static (int, int) later((int, int) a, (int, int)? b) =>
      b == null || a.$1 > b.$1 || (a.$1 == b.$1 && a.$2 >= b.$2) ? a : b;

  /// Every stamp from now on is after [stamp]: one this device gave before (an operation still waiting from
  /// the last run), so what is rung in next sorts after it whatever the device's clock says by now.
  void after((int, int)? stamp) {
    final latest = later((_wall, _counter), stamp);
    _wall = latest.$1;
    _counter = latest.$2;
  }

  /// Starts again right after [stamp], which may be earlier than the last one given: for stamps a backend
  /// would not take because they were too far ahead of its clock. The caller stamps those again.
  void backTo((int, int) stamp) {
    _wall = stamp.$1;
    _counter = stamp.$2;
  }
}

/// Operations this device has stamped but the backend has not yet accepted.
///
/// Each op is written to disk before it is sent and removed only when a backend accepts it, so a crash or an
/// outage never loses an operator's tap. Sending the same op twice is harmless: the backend ignores duplicates.
///
/// The disk is [store]: on a device a [JournalStore], where a tap costs the same whether three operations
/// are waiting or three thousand (a service taken with no backend at all, ADR 6).
///
/// **What leaves the queue** (docs/outbox.md). An operation a backend accepted, or refused by one of its
/// rules (the answer names it, and the screen is told why). Nothing else: an answer that is not about the
/// operations (sign in again, too many requests, a proxy's page, anything that is not the hub's own word)
/// leaves them waiting, and they are asked again. What a hub says it can never take, of the operation
/// itself (a kind it does not know, a body it cannot read), is set aside in [aside], on disk, with the
/// reason: it blocks nothing, and it is not thrown away.
///
/// **What a rule refused is kept too** ([notAdded], in [notAddedLog]): every step of the answer, with the
/// hub's reason and what this device knew of the check, until somebody has read it and dismissed it. A
/// queue that drains after an outage can leave an evening's taps refused, on a check somebody voided at
/// another screen meanwhile: one passing line said the first of them, of no check, and a restart forgot it
/// (audit of 2026-12-24, part 3).
class Outbox extends ChangeNotifier {
  Outbox(
    this.api,
    this.settings, {
    required this.store,
    QueueStore? aside,
    QueueStore? notAddedLog,
    this.who,
    Random? random,
    int Function()? now,
  }) : aside = aside ?? MemoryStore(),
       notAddedLog = notAddedLog ?? MemoryStore(),
       _random = random ?? Random(),
       _now = now ?? api.nowMs,
       _clock = Hlc.lazy(node: () => settings.device, now: now ?? api.nowMs);

  /// Where builds before 2026-11-12 kept the queue in the preference store, and what names an operation.
  static const legacyKey = 'outbox';
  static const idField = 'op_id';

  /// The most operations a backend takes in one call (`OPS_MOST` in `pos.api.limits`): a check with more
  /// waiting goes in several calls.
  static const most = 2000;

  /// How many accepted operations are held for the reads that began before they were accepted, and for how
  /// long: a read is over in seconds, and a check no screen reads again must not be held for ever.
  static const acceptedMost = 500;
  static const acceptedFor = Duration(minutes: 2);

  /// How many operations set aside are kept: the oldest go first. And the file they are kept in on a
  /// device, beside the queue's.
  static const asideMost = 2000;
  static const asideFile = 'outbox_refused.log';

  /// How many steps a hub refused by a rule are kept for the status card ([notAdded]): the oldest go
  /// first. And the file they are kept in on a device, beside the queue's.
  static const notAddedMost = 500;
  static const notAddedFile = 'outbox_not_added.log';

  /// What of a check goes with a step that was refused, so the status card can name the check
  /// (`whereWords` in lib/not_added.dart): nothing else of the check is kept there.
  static const checkKeys = ['table', 'order_no', 'customer_name', 'order_type', 'tab'];

  final PosApi api;
  final Settings settings;
  final QueueStore store;

  /// Where what a backend can never take is kept (on a device, a file beside the queue's).
  final QueueStore aside;

  /// Where what a backend refused by one of its rules is kept until somebody has read it (a third file).
  final QueueStore notAddedLog;

  /// Who is signed in at this screen, or null when nobody is. Every operation says who did it (`by`,
  /// `by_id`), so a check's history can name them (docs/check-history.md); one that already names somebody
  /// keeps its own word.
  final Staff? Function()? who;
  final Random _random;

  /// The time by the backend's clock as near as this device knows it ([PosApi.nowMs]): what operations are
  /// stamped with. A backend refuses a stamp more than five minutes ahead of its own clock.
  final int Function() _now;
  final Hlc _clock;
  final List<Map<String, dynamic>> _pending = [];
  final List<Map<String, dynamic>> _aside = [];
  final List<Map<String, dynamic>> _notAdded = [];
  final List<Map<String, dynamic>> _news = []; // refused or set aside in this run, and said by no screen yet
  // (acceptance number, when, op) until a read shows it
  final List<(int, int, Map<String, dynamic>)> _accepted = [];
  int _acceptances = 0;
  (int, int) _taken = (0, 0); // the latest stamp a backend accepted in this run
  int _cut = most; // how many operations go in one call just now
  int _holds = 0; // answers in a row that left the queue waiting
  bool _disposed = false;
  Future<void>? _inflight;
  Timer? _retry;

  // The checks a screen is about to open, by order id ([willOpen]), and the ones of them the hub would not
  // open because their table has a check: the check the table has, and the `create` as it was sent.
  final Set<String> _opening = {};
  final Map<String, (String, Map<String, dynamic>)> _elsewhere = {};

  int get pending => _pending.length;
  List<Map<String, dynamic>> get pendingOps => List.unmodifiable(_pending);

  /// What a backend said it can never take, oldest first, each as it was rung in with `refused` beside it:
  /// when (`at_ms`), the answer's status and the `reason`. Kept until [sendAgain].
  List<Map<String, dynamic>> get setAside => List.unmodifiable(_aside);

  /// What a backend refused by one of its rules, oldest first: each step as it was rung in, with `refused`
  /// beside it (when, `at_ms`, and the hub's `reason`) and `check`, what this device knew of the check then
  /// ([checkKeys]). Kept, across restarts, until [dismiss]. In words: lib/not_added.dart.
  List<Map<String, dynamic>> get notAdded => List.unmodifiable(_notAdded);

  /// Why what is waiting has not gone although a backend answers (it asked for a sign-in, it is busy), or
  /// null. Nothing was refused: it is asked again by itself.
  String? holdup;

  /// What went wrong writing the queue to this device's disk, until a write works again. What is waiting
  /// is still sent, from memory; it would be lost if the app closed first.
  String? diskTrouble;

  @visibleForTesting
  int get acceptedKept => _accepted.length;

  /// Takes up the queue as the last run left it. With [legacy], the preference store, a queue a build before
  /// 2026-11-12 left there is taken over first and removed from it.
  Future<void> restore({SharedPreferences? legacy}) async {
    _pending.addAll(await restoreQueue(store, legacy: legacy, key: legacyKey, id: idField));
    final waiting = {for (final op in _pending) op[idField]};
    // An operation in both places was being sent again when the app closed: it is waiting, and only that. It
    // leaves the pile's file now, or it would be back in the pile at the next start, sent and taken or not.
    final both = <Map<String, dynamic>>[];
    for (final op in await aside.load()) {
      (waiting.contains(op[idField]) ? both : _aside).add(op);
    }
    if (both.isNotEmpty) await _write(() => aside.remove(both, empty: _aside.isEmpty));
    // The same of a step a rule refused: found waiting, it is sent again, and listed by what is said then.
    final again = <Map<String, dynamic>>[];
    for (final op in await notAddedLog.load()) {
      (waiting.contains(op[idField]) ? again : _notAdded).add(op);
    }
    if (again.isNotEmpty) await _write(() => notAddedLog.remove(again, empty: _notAdded.isEmpty));
    // what is rung in from now on is stamped after everything still waiting, whatever the clock says today
    for (final op in _pending) {
      _clock.after(Hlc.read(op['hlc']));
    }
    if (_pending.isNotEmpty) unawaited(flush());
  }

  String newId() {
    final rand = _random.nextInt(1 << 30).toRadixString(36);
    return '${settings.device}${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$rand';
  }

  /// Stamps and queues one operation, then tries to send everything queued. Returns the op id.
  Future<String> add(String orderId, String kind, [Map<String, dynamic> data = const {}]) async =>
      (await addAll(orderId, [(kind, data)])).single;

  /// Stamps and queues several operations that belong together (a change: void, add, fire), so they reach
  /// the backend in one batch and the kitchen gets one ticket. Returns the op ids.
  Future<List<String>> addAll(String orderId, List<(String, Map<String, dynamic>)> ops) async {
    final added = <Map<String, dynamic>>[];
    // Taken while no backend answered (ADR 6): the backend heads the kitchen ticket "late" and the day's
    // report lists it.
    final offline = api.connection.value.capturing;
    final staff = who?.call();
    for (final (kind, data) in ops) {
      // A discount names who put it on as `applied_by`; everything else as `by`.
      final named = data.containsKey('by') || data.containsKey('applied_by');
      added.add({
        'op_id': newId(),
        'order_id': orderId,
        'hlc': _clock.next(),
        'device': settings.device,
        'kind': kind,
        'v': opVersion,
        'data': {
          ...data,
          if (staff != null && !named) 'by': staff.name,
          if (staff != null && !named && !data.containsKey('by_id')) 'by_id': staff.staffId,
          if (offline) 'offline': true,
        },
      });
    }
    final ids = [for (final op in added) op['op_id'] as String];
    // Something is rung in on a check the hub did not open, since its table has one ([tableHas]): it is a
    // check after all, the table's second, and it is opened ahead of what was rung in (as it was stamped).
    final unopened = _elsewhere.remove(orderId);
    if (unopened != null) added.insert(0, _asked(unopened.$2));
    _pending.addAll(added);
    // The check draws from this queue, so the screens are told now and not a disk write later: a dish used
    // to show one flushed write after its tap, behind the write that took the last tap's off the file
    // (audit of 2026-12-24, part 4). Told once this call has handed back, never inside it: a check that is
    // closing queues what was said of it while the widgets are being taken down, and no screen is to be
    // told to draw then.
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
    final trouble = diskTrouble;
    // A disk that takes no write is no reason to lose the tap: it is in the queue and goes from there.
    await _write(() => store.add(added));
    if (_disposed) return ids;
    if (diskTrouble != trouble) notifyListeners(); // what the status icon says of the disk changed
    unawaited(flush());
    return ids;
  }

  /// Sends queued operations in order, one order at a time, stopping at the first failure to reach a backend.
  Future<void> flush() {
    if (_disposed) return Future.value();
    return _inflight ??= _flush().whenComplete(() => _inflight = null);
  }

  Future<void> _flush() async {
    _retry?.cancel();
    var stampedAgain = false;
    while (_pending.isNotEmpty && !_disposed) {
      final orderId = _pending.first['order_id'] as String;
      final batch = _pending.takeWhile((op) => op['order_id'] == orderId).take(_cut).toList();
      final AppendResult result;
      try {
        result = await api.appendOps(orderId, batch);
      } on ApiException catch (err) {
        if (_disposed) return;
        final status = err.status;
        if (status == null || status >= 500) {
          // No backend read it: asked again shortly, as long as it takes.
          _again(const Duration(seconds: 3));
          return;
        }
        final ahead = status == 422 && err.word == Refusal.clockDrift;
        if (ahead && !stampedAgain) {
          // Stamped further ahead than the backend takes: this device's clock was wrong when they were
          // rung in. The answer said the backend's time, so they are stamped again by it, once.
          stampedAgain = true;
          await _stampAgain(err.detail?['op_id']);
          continue;
        }
        if (status == 413 && batch.length > 1) {
          // More than one call carries: the same operations, in the same order, in smaller calls.
          final told = err.detail?['most'];
          _cut = told is int && told >= 1 && told < batch.length ? told : batch.length ~/ 2;
          continue;
        }
        if (!ahead && _ofTheOperations(err)) {
          // The backend read them and can never take them: set aside, so they block nothing and are kept.
          final named = _named(err, batch);
          await _setAside(named.isEmpty ? batch : named, err);
          continue;
        }
        // Anything else is not about the operations (sign in again, too many requests, a page that is
        // not the hub's, a clock still ahead after stamping again): they wait, and are asked again, less
        // and less often.
        _holds += 1;
        holdup = ahead ? 'This device\'s clock is ahead of the hub\'s.' : _why(err);
        notifyListeners();
        _again(Duration(seconds: min(60, 5 << min(_holds - 1, 4))));
        return;
      }
      if (_disposed) return;
      // A check opened by a tap on a table that has one already (docs/one-tap-one-check.md): the hub named
      // the table's check. With something rung in on the new one meanwhile, it is a check after all, and
      // is sent again as one that was asked for. Otherwise it never was one, and the screen that is about
      // to show it shows the table's check ([tableHas]); where no screen is, it is said like any refusal.
      final theirs = result.elsewhere[batch.first[idField]];
      var shown = false;
      if (theirs != null && batch.length == 1 && batch.first['kind'] == 'create') {
        if (_pending.skip(1).any((op) => op['order_id'] == orderId)) {
          _pending[0] = _asked(batch.first);
          await _write(() => store.replace(_pending));
          if (_disposed) return;
          continue;
        }
        shown = _opening.remove(orderId);
        if (shown) {
          _elsewhere[orderId] = (theirs, batch.first);
          if (_elsewhere.length > 50) _elsewhere.remove(_elsewhere.keys.first);
        }
      }
      _acceptances++;
      final at = _now();
      // What a rule refused, every step of it with its own reason, and the check as this device knows it.
      final refused = <Map<String, dynamic>>[
        if (!shown)
          for (final op in batch)
            if (result.refused[op[idField]] case final reason?)
              {
                ...op,
                'refused': {'at_ms': at, 'reason': reason},
                'check': _checkOf(orderId, batch),
              },
      ];
      if (refused.isNotEmpty) lastRefusal = result.refused.values.first;
      for (final op in batch) {
        if (result.refused.containsKey(op['op_id'])) continue;
        _accepted.add((_acceptances, at, op));
        _taken = Hlc.later(_taken, Hlc.read(op['hlc']));
      }
      _forgetAccepted(at);
      _holds = 0;
      holdup = null;
      _pending.removeRange(0, batch.length);
      final (gone, kept) = _keep(refused);
      // Written where it is kept before it leaves the queue's file: a crash between the two leaves it in
      // both, and it is taken as waiting (`restore`).
      await _write(() async {
        if (gone.isNotEmpty) await notAddedLog.remove(gone, empty: false);
        if (kept.isNotEmpty) await notAddedLog.add(kept);
        await store.remove(batch, empty: _pending.isEmpty);
      });
      if (_disposed) return;
      notifyListeners();
    }
    if (_pending.isEmpty) _cut = most;
  }

  void _again(Duration wait) {
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(wait, flush);
  }

  /// What this device knows of the check [orderId], for the words that name it beside a step a rule
  /// refused ([checkKeys]): as a backend last answered it here, or as the list of checks had it, or as it
  /// was opened on this device (in this call, or in one a backend took a moment ago). Nothing where it
  /// knows nothing: the step is listed all the same.
  Map<String, dynamic> _checkOf(String orderId, List<Map<String, dynamic>> batch) {
    var fields = api.orderHeld(orderId)?.fields;
    if (fields == null) {
      for (final order in api.ordersHeld(status: 'open') ?? const <Order>[]) {
        if (order.orderId == orderId) fields = order.fields;
      }
    }
    if (fields == null) {
      for (final op in [for (final (_, _, op) in _accepted) op, ...batch]) {
        final data = op['data'];
        if (op['order_id'] == orderId && op['kind'] == 'create' && data is Map) fields = data.cast<String, dynamic>();
      }
    }
    return {
      for (final key in checkKeys)
        if (fields?[key] != null) key: fields![key],
    };
  }

  /// Puts [refused] on the list of what was not added, and among what no screen has said yet. The list
  /// holds the newest [notAddedMost]. What left it to make room and was in its file, and what of [refused]
  /// is on it now: the two changes its file is due.
  (List<Map<String, dynamic>>, List<Map<String, dynamic>>) _keep(List<Map<String, dynamic>> refused) {
    if (refused.isEmpty) return (const [], const []);
    final over = _notAdded.length + refused.length - notAddedMost;
    final old = over.clamp(0, _notAdded.length);
    final gone = _notAdded.sublist(0, old);
    _notAdded.removeRange(0, old);
    final kept = refused.sublist((over - old).clamp(0, refused.length));
    _notAdded.addAll(kept);
    _tell(kept);
    return (gone, kept);
  }

  /// [entries] were refused or set aside just now: news, until a screen says them ([takeNews]). The newest
  /// [notAddedMost] of it: on a device where no screen ever does (a kitchen screen has no cloud) it does
  /// not pile up.
  void _tell(List<Map<String, dynamic>> entries) {
    _news.addAll(entries);
    if (_news.length > notAddedMost) _news.removeRange(0, _news.length - notAddedMost);
  }

  /// Somebody has read what was not added and dismissed it: the steps named [ids] leave the list, and its
  /// file. Screens are told at the tap, not a disk write later.
  Future<void> dismiss(Iterable<Object?> ids) async {
    final named = ids.toSet();
    final gone = _notAdded.where((op) => named.contains(op[idField])).toList();
    if (gone.isEmpty || _disposed) return;
    _notAdded.removeWhere(gone.contains);
    _news.removeWhere(gone.contains);
    notifyListeners();
    final trouble = diskTrouble;
    await _write(() => notAddedLog.remove(gone, empty: _notAdded.isEmpty));
    if (!_disposed && diskTrouble != trouble) notifyListeners();
  }

  /// What was refused by a rule or set aside in this run and no screen has said yet, oldest first. It is
  /// said from now on: one line is said of a refusal however many screens are up, and what was refused
  /// with none up that could say it (the PIN pad) waits here for the next that can.
  List<Map<String, dynamic>> takeNews() {
    final news = List.of(_news);
    _news.clear();
    return news;
  }

  /// Whether an answer under 500 is the backend's own word that it cannot take these operations, ever: a
  /// 400 or a 422 with the `detail` its API writes, or a single operation too big for any call. A status
  /// alone is never enough: a proxy, a sign-in page or another server at the address answer 4xx too.
  static bool _ofTheOperations(ApiException err) =>
      err.status == 413 || ((err.status == 400 || err.status == 422) && err.said != null);

  /// The operations of [batch] an answer names: by id (`op_id`), or by their place in the body (the
  /// `loc` of each thing the API could not read). None when it names none.
  static List<Map<String, dynamic>> _named(ApiException err, List<Map<String, dynamic>> batch) {
    final id = err.detail?['op_id'];
    if (id != null) {
      return [
        for (final op in batch)
          if (op['op_id'] == id) op,
      ];
    }
    final said = err.said;
    if (said is! List) return const [];
    final places = <int>{};
    for (final problem in said) {
      final loc = problem is Map ? problem['loc'] : null;
      if (loc is List && loc.length > 1 && loc[0] == 'body' && loc[1] is int) places.add(loc[1] as int);
    }
    return [
      for (final place in places.toList()..sort())
        if (place >= 0 && place < batch.length) batch[place],
    ];
  }

  static String _reason(ApiException err) {
    final words = err.detail?['message'];
    if (words is String && words.isNotEmpty) return words;
    final said = err.said;
    if (said is List && said.isNotEmpty) {
      final first = said.first;
      return 'the hub could not read it${first is Map && first['msg'] != null ? ' (${first['msg']})' : ''}';
    }
    return err.message;
  }

  static String _why(ApiException err) {
    final words = err.detail?['message'];
    if (words is String && words.isNotEmpty) return words;
    if (err.message == hubUnreadable) return '$hubUnreadable.';
    return switch (err.status) {
      401 => 'The hub asks for a sign-in: sign in again.',
      408 => 'The hub did not get it in time.',
      429 => 'The hub is busy.',
      final status => 'The hub answered $status.',
    };
  }

  /// Takes [ops] out of the queue and keeps them, as they were rung in, with why the backend refused them.
  Future<void> _setAside(List<Map<String, dynamic>> ops, ApiException err) async {
    final reason = _reason(err);
    final refused = {'at_ms': _now(), 'status': err.status, 'reason': reason};
    final ids = {for (final op in ops) op[idField]};
    final kept = [
      for (final op in ops) {...op, 'refused': refused},
    ];
    final again = _aside.where((op) => ids.contains(op[idField])).toList(); // refused once more
    _aside
      ..removeWhere((op) => ids.contains(op[idField]))
      ..addAll(kept);
    final over = _aside.length > asideMost
        ? _aside.sublist(0, _aside.length - asideMost)
        : const <Map<String, dynamic>>[];
    if (over.isNotEmpty) _aside.removeRange(0, over.length);
    _pending.removeWhere((op) => ids.contains(op[idField]));
    lastRefusal = reason;
    _tell(kept);
    // Written where it is kept before it leaves the queue's file: a crash between the two leaves it in both,
    // and it is taken as waiting (`restore`).
    await _write(() async {
      if (again.isNotEmpty || over.isNotEmpty) await aside.remove([...again, ...over], empty: false);
      await aside.add(kept);
      await store.remove(ops, empty: _pending.isEmpty);
    });
    if (!_disposed) notifyListeners();
  }

  /// Puts what was set aside back at the front of the queue, as it was rung in, and sends: after a hub was
  /// updated, say, and now knows what it did not. What a backend refuses once more is set aside once more.
  ///
  /// Putting back and the send after it are one turn, like a send ([flush]): a send that began while the two
  /// files were still being written (a tap, the retry coming due) set the operation aside again, and the
  /// write that emptied the pile's file then took it out of the only place it was kept.
  Future<void> sendAgain() async {
    while (_inflight != null) {
      await _inflight;
    }
    if (_aside.isEmpty || _disposed) return;
    _retry?.cancel();
    final back = _putBack();
    _inflight = back.then((_) => _flush()).whenComplete(() => _inflight = null);
    await back;
  }

  Future<void> _putBack() async {
    final taken = List.of(_aside);
    final again = [
      for (final op in taken) {...op}..remove('refused'),
    ];
    _aside.clear();
    _news.removeWhere(taken.contains); // on their way again: what is said of them is said then
    _pending.insertAll(0, again);
    lastRefusal = null;
    // In the queue's file before it leaves the pile's: a crash between the two leaves it in both, and it is
    // taken as waiting (`restore`). Only what was put back leaves the pile's file.
    await _write(() async {
      await store.replace(_pending);
      await aside.remove(taken, empty: _aside.isEmpty);
    });
    if (!_disposed) notifyListeners();
  }

  /// Stamps again the operation named [opId] and everything waiting behind it, by the backend's clock as
  /// its answer told it: the same operations, in the same order, each still after everything this device
  /// had accepted and everything waiting ahead of it. A backend that already took one under its first stamp
  /// keeps that one: it knows the operation by its id.
  Future<void> _stampAgain(Object? opId) async {
    var from = _pending.indexWhere((op) => op[idField] == opId);
    if (from < 0) from = 0;
    var floor = _taken;
    for (final op in _pending.take(from)) {
      floor = Hlc.later(floor, Hlc.read(op['hlc']));
    }
    _clock.backTo(floor);
    for (final op in _pending.skip(from)) {
      op['hlc'] = _clock.nextFor(op['device'] as String? ?? settings.device);
    }
    await _write(() => store.replace(_pending));
    if (!_disposed) notifyListeners();
  }

  /// A write to this device's disk. One that fails is said ([diskTrouble]) and stops nothing: the queue is
  /// in memory and goes from there.
  Future<void> _write(Future<void> Function() write) async {
    try {
      await write();
      diskTrouble = null;
    } on FileSystemException catch (err) {
      diskTrouble = err.osError?.message ?? err.message;
    }
  }

  /// Lets go of accepted operations no read will ask for any more: the ones accepted longer ago than
  /// [acceptedFor], and the oldest past [acceptedMost].
  void _forgetAccepted(int now) {
    final since = now - acceptedFor.inMilliseconds;
    _accepted.removeWhere((entry) => entry.$2 < since);
    if (_accepted.length > acceptedMost) _accepted.removeRange(0, _accepted.length - acceptedMost);
  }

  /// This device's operations on one order that a read from the backend may not show yet: what was accepted
  /// after the last read began, then everything still queued. A screen lays them over what it read.
  List<Map<String, dynamic>> localOps(String orderId) => [
    for (final (_, _, op) in _accepted)
      if (op['order_id'] == orderId) op,
    for (final op in _pending)
      if (op['order_id'] == orderId) op,
  ];

  /// How many of an order's [localOps] a backend has accepted: they come first in it. They are laid over a
  /// read like the rest, since a read that began before the answer may not show them. But nothing of them
  /// is still on its way, so a screen that marks what waits to be sent does not mark them.
  int accepted(String orderId) => _accepted.where((entry) => entry.$3['order_id'] == orderId).length;

  /// Call before reading an order; pass the result to [seen] once the read is back.
  int get readMark => _acceptances;

  /// A read that began at [mark] shows every operation accepted before it, so those stop being local.
  /// Whether any did: the screen then shows the order without them laid on top, so it has to redraw.
  bool seen(String orderId, int mark) {
    final before = _accepted.length;
    _accepted.removeWhere((entry) => entry.$1 <= mark && entry.$3['order_id'] == orderId);
    return _accepted.length != before;
  }

  /// A screen is about to show the new check [orderId], which it opened by a tap on a table its map showed
  /// free: should the hub say the table has a check already, the screen shows that one ([tableHas]), and
  /// nothing is said of a refusal. Said before the check's `create` is queued.
  void willOpen(String orderId) => _opening.add(orderId);

  /// The check the hub says is at the table the new check [orderId] was opened for, or null: the hub did
  /// not open [orderId], and whoever tapped the table is shown this one in its place. Null again once
  /// something is rung in on [orderId] all the same: it is the table's second check then.
  String? tableHas(String orderId) => _elsewhere[orderId]?.$1;

  /// The new check [orderId] is opened although its table has one ([tableHas]): somebody is at work on it
  /// already. It is sent again as a check that was asked for, the table's second. Nothing happens for a
  /// check the hub said no such thing of.
  Future<void> openAfterAll(String orderId) async {
    if (_elsewhere.containsKey(orderId)) await addAll(orderId, const []);
  }

  /// A `create` without the word that its table looked free: a check somebody asked for.
  static Map<String, dynamic> _asked(Map<String, dynamic> create) => {
    ...create,
    'data': {...create['data'] as Map<String, dynamic>}..remove('free'),
  };

  /// Why a backend last refused an operation in this run: the reason of the first step of that answer.
  /// The whole of it is in [notAdded] and [setAside].
  String? lastRefusal;

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }
}
