import 'dart:async';
import 'dart:convert';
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
///
/// **One check does not hold the others** (shift test of 2026-12-25, finding 4). A hub that is there and
/// fails on one check's steps (it answers 500 for them) is passed over for that check in the same turn, and
/// the other checks go. The check's own steps stay where they are, in order, and are sent again: after
/// [soon] at first, and once the hub has failed on them [asideAfter] times in a row the check is set aside
/// ([held]): said in the status card like a step a rule refused, and sent again every [asideRetry] by
/// itself, or at a tap ([tryAgain]). A step that passes a dish between two checks waits while either of
/// them waits, so a dish never ends up on both.
///
/// **What cannot be read back is kept too** ([unreadable], finding 7): a record of the queue's file that is
/// no operation any more, a line that is no record, a line cut short. It goes into [aside]'s file as the
/// text it was and is said, and what is behind it goes. One such record used to stop the sending for good.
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

  /// Where an operation that adds a dish carries what this device knew of the dish ([known]). It is for this
  /// device's own screens, on its disk with the rest, and is not sent ([_sent]).
  static const knownField = 'known';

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

  /// How many times in a row a hub may fail on one check's steps (500, while it answers its health) before
  /// the check is set aside ([held]). Until then nothing is said of it: the other checks go meanwhile all
  /// the same, and a hub that failed once often takes the same steps at the next try.
  static const asideAfter = 3;

  /// How long a check a hub failed on waits before its steps are sent again by themselves: [soon] until
  /// it is set aside, every [asideRetry] from then on.
  static const soon = Duration(seconds: 3);
  static const asideRetry = Duration(seconds: 30);

  /// Why nothing goes although the hub answers what is read: its order log takes no write just now
  /// ([Refusal.notWritten]). Said in the status card ([holdup]).
  static const notWriting = 'The hub cannot write anything down just now.';

  /// Why something is in [unreadable], as the status card says it.
  static const unreadReason = "It was damaged on this screen's disk and could not be read back.";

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
  final List<Map<String, dynamic>> _unread = []; // what could not be read back, dismissed or not ([unreadable])
  final Map<String, _Failing> _failing = {}; // the checks a hub failed on at their last try, by order id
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

  /// What could not be read back from this screen's disk when the app started and nobody has dismissed
  /// yet, oldest first: each with `damaged`, the text as it stood in the queue's file (a record that is no
  /// operation, a line that is no record, a line cut short), and `refused` (when, `at_ms`, and the
  /// `reason`). Nothing of it was sent. It is kept in [aside]'s file, also once it is dismissed
  /// ([dismissUnreadable]).
  List<Map<String, dynamic>> get unreadable => [
    for (final entry in _unread)
      if (!_dismissed(entry)) entry,
  ];

  static bool _dismissed(Map<String, dynamic> entry) => switch (entry['refused']) {
    {'read': true} => true,
    _ => false,
  };

  /// The checks whose waiting steps are not being sent just now, in the order the first such step was rung
  /// in: the ones a hub failed on [asideAfter] times in a row, and the ones that wait for one of those
  /// because a dish goes between the two. Each is sent again by itself ([asideRetry]) and at [tryAgain].
  List<HeldBack> get held {
    final behind = <String, String?>{
      for (final MapEntry(:key, :value) in _failing.entries)
        if (value.tries >= asideAfter) key: null,
    };
    if (behind.isEmpty) return const [];
    final steps = <String, List<Map<String, dynamic>>>{};
    for (final op in _pending) {
      final id = op['order_id'] as String;
      if (!behind.containsKey(id)) {
        final other = _otherCheck(op);
        if (other == null || !behind.containsKey(other)) continue;
        behind[id] = other;
      }
      steps.putIfAbsent(id, () => []).add(op);
    }
    return [
      for (final MapEntry(key: id, value: ops) in steps.entries)
        HeldBack(orderId: id, check: _checkOf(id, _pending), steps: ops, behind: behind[id]),
    ];
  }

  /// How many waiting steps are held back with their checks ([held]): what is not on its way just now.
  int get heldBack => held.fold(0, (count, check) => count + check.steps.length);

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
    final kept = await restoreQueue(store, legacy: legacy, key: legacyKey, id: idField);
    // Only what is an operation waits to be sent. The rest was damaged on the disk: it is set aside as the
    // text it is, with the lines the file could not be read at all, and what is behind it goes.
    _pending.addAll(kept.where(isOperation));
    final damaged = [
      for (final item in kept)
        if (!isOperation(item)) jsonEncode(item),
      if (store case final SaysUnread says) ...says.unread,
    ];
    final waiting = {for (final op in _pending) op[idField]};
    // An operation in both places was being sent again when the app closed: it is waiting, and only that. It
    // leaves the pile's file now, or it would be back in the pile at the next start, sent and taken or not.
    final both = <Map<String, dynamic>>[];
    for (final op in await aside.load()) {
      if (op['damaged'] is String) {
        _unread.add(op);
      } else {
        (waiting.contains(op[idField]) ? both : _aside).add(op);
      }
    }
    if (both.isNotEmpty) await _write(() => aside.remove(both, empty: _aside.isEmpty && _unread.isEmpty));
    if (damaged.isNotEmpty) await _setUnread(damaged);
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

  /// Whether [item] is an operation as this app queues one: named, on a check, of a kind, stamped. What the
  /// queue's file holds and is not one was damaged there (a byte went bad, and `order_id` reads `order_ie`):
  /// sending stopped at it for good, on an error of the program's own (shift test of 2026-12-25, finding 7).
  static bool isOperation(Map<String, dynamic> item) =>
      item[idField] is String &&
      item['order_id'] is String &&
      item['kind'] is String &&
      item['hlc'] is String &&
      (item['device'] == null || item['device'] is String) &&
      (item['data'] == null || item['data'] is Map<String, dynamic>);

  /// Keeps [texts], which the queue's file held and which are no operations, in the pile's file, and tells
  /// the screens. In the pile's file before it leaves the queue's: a start cut short between the two finds
  /// it in both, and it is kept once (by its text).
  Future<void> _setUnread(List<String> texts) async {
    final known = {for (final entry in _unread) entry['damaged']};
    final at = _now();
    final fresh = <Map<String, dynamic>>[
      for (final text in texts)
        if (known.add(text))
          {
            idField: newId(),
            'damaged': text,
            'refused': {'at_ms': at, 'reason': unreadReason},
          },
    ];
    _unread.addAll(fresh);
    final over = _unread.length > asideMost
        ? _unread.sublist(0, _unread.length - asideMost)
        : const <Map<String, dynamic>>[];
    if (over.isNotEmpty) _unread.removeRange(0, over.length);
    _tell(fresh.where(_unread.contains).toList());
    await _write(() async {
      if (over.isNotEmpty) await aside.remove(over, empty: false);
      await aside.add(fresh);
      await store.replace(_pending);
    });
  }

  /// Somebody has read that something could not be read back ([unreadable]) and dismissed it: it is said
  /// no more. It stays in the pile's file, marked as read: nothing a person rang in is deleted here.
  Future<void> dismissUnreadable() async {
    final was = unreadable;
    if (was.isEmpty || _disposed) return;
    final read = <Map<String, dynamic>>[
      for (final entry in was)
        {
          ...entry,
          'refused': {...?_mapOf(entry['refused']), 'read': true},
        },
    ];
    for (var i = 0; i < was.length; i++) {
      _unread[_unread.indexOf(was[i])] = read[i];
    }
    _news.removeWhere(was.contains);
    notifyListeners();
    final trouble = diskTrouble;
    await _write(() async {
      await aside.remove(was, empty: false);
      await aside.add(read);
    });
    if (!_disposed && diskTrouble != trouble) notifyListeners();
  }

  static Map<String, dynamic>? _mapOf(Object? value) => value is Map ? value.cast<String, dynamic>() : null;

  String newId() {
    final rand = _random.nextInt(1 << 30).toRadixString(36);
    return '${settings.device}${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$rand';
  }

  /// Stamps and queues one operation, then tries to send everything queued. Returns the op id.
  Future<String> add(String orderId, String kind, [Map<String, dynamic> data = const {}]) async =>
      (await addAll(orderId, [(kind, data)])).single;

  /// Stamps and queues several operations that belong together (a change: void, add, fire), so they reach
  /// the backend in one batch and the kitchen gets one ticket. Returns the op ids. [known] is what this device
  /// knows of the dishes they add, by line id: it stays beside the operation until a read shows the dish
  /// ([Outbox.known]).
  Future<List<String>> addAll(
    String orderId,
    List<(String, Map<String, dynamic>)> ops, {
    Map<String, Map<String, dynamic>> known = const {},
  }) async {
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
        if (kind == 'add_line') knownField: ?known[data['line_id']],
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
  /// A check a hub that is there fails on is passed over, and the others go ([held]).
  Future<void> flush() {
    if (_disposed) return Future.value();
    return _inflight ??= _flush().whenComplete(() => _inflight = null);
  }

  Future<void> _flush() async {
    _retry?.cancel();
    // The checks a hub failed on in this turn. They are passed over for the rest of it, and each waits for
    // its own time from the end of the turn on, so none comes due again while the turn still runs.
    final passed = <String>{};
    try {
      await _turn(passed);
    } finally {
      if (!_disposed) {
        for (final orderId in passed) {
          _failing[orderId]?.waitFor(_failing[orderId]!.tries >= asideAfter ? asideRetry : soon, flush);
        }
      }
    }
  }

  Future<void> _turn(Set<String> passed) async {
    var stampedAgain = false;
    while (!_disposed) {
      final batch = _nextBatch(passed);
      if (batch.isEmpty) break;
      final orderId = batch.first['order_id'] as String;
      final AppendResult result;
      try {
        result = await api.appendOps(orderId, [for (final op in batch) _sent(op)]);
      } on ApiException catch (err) {
        if (_disposed) return;
        if (err.faulted) {
          // A hub that is there read these steps and failed on them: this check's trouble, not the
          // queue's. Its steps stay where they are, and the next check goes.
          passed.add(orderId);
          _failedOn(orderId);
          continue;
        }
        final status = err.status;
        if (status == null || status >= 500) {
          // No backend read it, or the one that is there takes nothing down just now, whatever check it is
          // of (and then the status card says that): asked again shortly, as long as it takes.
          _waitsFor(err.word == Refusal.notWritten ? notWriting : null);
          _again(soon);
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
        if (_pending.any((op) => !identical(op, batch.first) && op['order_id'] == orderId)) {
          final at = _pending.indexWhere((op) => identical(op, batch.first));
          if (at >= 0) _pending[at] = _asked(batch.first);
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
      // (not always the front of the queue: a check that is passed over keeps its place there)
      final sent = Set<Map<String, dynamic>>.identity()..addAll(batch);
      _pending.removeWhere(sent.contains);
      _went(orderId);
      final (gone, kept) = _keep(refused);
      // A check that was closed, and that the hub opened again for what this call put on it: news, and nothing
      // to keep. It is back on the floor map with what is owed (docs/outbox.md, "A check that opened again").
      // So is one that was closed on an earlier day, which has it now and stays closed.
      _tell([
        for (final (what, checks) in [('reopened', result.reopened), ('stays_closed', result.staysClosed)])
          for (final MapEntry(key: id, value: message) in checks.entries)
            {
              'order_id': id,
              what: {'at_ms': at, 'message': message},
              'check': _checkOf(id, batch),
            },
      ]);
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

  /// [op] as a backend is sent it: what this device knew of the dish stays here. The backend prices it itself.
  static Map<String, dynamic> _sent(Map<String, dynamic> op) =>
      op.containsKey(knownField) ? ({...op}..remove(knownField)) : op;

  /// The steps that go in the next call: the first that may go, and what follows it of the same check up
  /// to the next step of another, as they were rung in. A check in [passed], and one a hub failed on whose
  /// time to be sent again has not come, is passed over with all its steps: one check's steps go in order
  /// or not at all. So is a check from the step on that passes a dish to or from a check that is passed
  /// over ([_otherCheck]): the hub takes the two halves of a move in the order they were rung in, and
  /// refuses the second where the first has not arrived (`pos.orders.moves`).
  List<Map<String, dynamic>> _nextBatch(Set<String> passed) {
    final over = <String>{
      ...passed,
      for (final MapEntry(:key, :value) in _failing.entries)
        if (value.waits) key,
    };
    final batch = <Map<String, dynamic>>[];
    String? orderId;
    for (final op in _pending) {
      final id = op['order_id'] as String;
      if (over.contains(id)) continue;
      if (over.isNotEmpty && over.contains(_otherCheck(op))) {
        over.add(id);
        continue;
      }
      if (orderId != null && id != orderId) break;
      orderId = id;
      batch.add(op);
      if (batch.length >= _cut) break;
    }
    return batch;
  }

  /// The other check a step needs: the one a dish goes to (`move_line`) or comes from (an `add_line` or a
  /// `discount` that names where it comes from, lib/moves.dart). Null for every other step.
  static String? _otherCheck(Map<String, dynamic> op) {
    final data = op['data'];
    if (data is! Map) return null;
    for (final side in const ['to', 'from']) {
      if (data[side] case {'order_id': final String other}) return other;
    }
    return null;
  }

  /// A hub that is there failed on the steps of [orderId] once more. At the [asideAfter]th time in a row
  /// the check is set aside ([held]), and the screens are told: once, like a step a rule refused.
  void _failedOn(String orderId) {
    final failing = _failing.putIfAbsent(orderId, _Failing.new);
    failing.tries += 1;
    if (failing.tries != asideAfter) return;
    _tell([
      {
        'order_id': orderId,
        'held': {'at_ms': _now()},
        'check': _checkOf(orderId, _pending),
      },
    ]);
    notifyListeners();
  }

  /// A hub took steps of [orderId], or nothing of it waits any more: whatever was counted and said of a
  /// hub failing on it is over.
  void _went(String orderId) {
    _failing.remove(orderId)?.wait?.cancel();
    _news.removeWhere((entry) => entry['held'] != null && entry['order_id'] == orderId);
  }

  /// Sends the steps of a check that was set aside ([held]) now, without waiting for its time: the tap on
  /// Try again. With no check named, of every one. Like any send it is one turn: it begins when the turn
  /// that is running is over.
  Future<void> tryAgain([String? orderId]) async {
    while (_inflight != null) {
      await _inflight;
    }
    if (_disposed) return;
    for (final MapEntry(:key, :value) in _failing.entries) {
      if (orderId == null || key == orderId) value.wait?.cancel();
    }
    await flush();
  }

  /// Says [why] what waits has not gone ([holdup]), and tells the screens where that is news.
  void _waitsFor(String? why) {
    if (holdup == why) return;
    holdup = why;
    notifyListeners();
  }

  void _again(Duration wait) {
    if (_disposed) return;
    _retry?.cancel();
    _retry = Timer(wait, flush);
  }

  /// What this device knows now of the check [orderId] ([checkKeys]), for the words that name it in the
  /// status card: as a backend last answered it here, as the list of checks had it, or as it was opened on
  /// this device and waits to be sent. Empty where it knows nothing.
  Map<String, dynamic> checkOf(String orderId) => _checkOf(orderId, _pending);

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

  /// [entries] were refused or set aside just now, or are checks the hub opened again: news, until a screen
  /// says them ([takeNews]). The newest [notAddedMost] of it: on a device where no screen ever does (a kitchen
  /// screen has no cloud) it does not pile up.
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

  /// What was refused by a rule or set aside in this run, and the closed checks something landed on
  /// ([landedOn]), that no screen has said yet, oldest first. It is said from now on: one line is said of a refusal however
  /// many screens are up, and what was refused with none up that could say it (the PIN pad) waits here for
  /// the next that can.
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
    for (final orderId in {for (final op in ops) op['order_id']}) {
      if (orderId is String && _pending.every((op) => op['order_id'] != orderId)) _went(orderId);
    }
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
    // (only what is an operation goes back: the pile's own file can be damaged too)
    final taken = _aside.where(isOperation).toList();
    final again = [
      for (final op in taken) {...op}..remove('refused'),
    ];
    _aside.removeWhere(taken.contains);
    _news.removeWhere(taken.contains); // on their way again: what is said of them is said then
    _pending.insertAll(0, again);
    lastRefusal = null;
    // In the queue's file before it leaves the pile's: a crash between the two leaves it in both, and it is
    // taken as waiting (`restore`). Only what was put back leaves the pile's file.
    await _write(() async {
      await store.replace(_pending);
      await aside.remove(taken, empty: _aside.isEmpty && _unread.isEmpty);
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

  /// What this device knew of the dishes among an order's [localOps], by line id, as it was given with them
  /// ([addAll]): the price and the choices, which nobody else says until a read shows the dish. A screen that
  /// opens the check has them from here, whichever screen rang the dish in, and also after a restart.
  Map<String, Map<String, dynamic>> known(String orderId) => {
    for (final op in localOps(orderId))
      if ((op['data'], op[knownField]) case ({'line_id': final String line}, final Map<String, dynamic> about))
        line: about,
  };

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

  /// The screen that said so ([willOpen]) no longer waits for the hub's word on [orderId]: a hub that says
  /// later that the table has a check says it to nobody's face, so it is said like any refusal.
  void wontOpen(String orderId) => _opening.remove(orderId);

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
    'data': {...?_mapOf(create['data'])}..remove('free'),
  };

  /// Why a backend last refused an operation in this run: the reason of the first step of that answer.
  /// The whole of it is in [notAdded] and [setAside].
  String? lastRefusal;

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    for (final failing in _failing.values) {
      failing.wait?.cancel();
    }
    super.dispose();
  }
}

/// A check a hub failed on: how many times in a row, and the wait before its steps are sent again.
class _Failing {
  int tries = 0;
  Timer? wait;

  /// Whether its time to be sent again has not come yet.
  bool get waits => wait?.isActive ?? false;

  void waitFor(Duration time, void Function() then) {
    wait?.cancel();
    wait = Timer(time, then);
  }
}

/// A check whose waiting steps are not being sent just now ([Outbox.held]).
class HeldBack {
  const HeldBack({required this.orderId, required this.check, required this.steps, this.behind});

  final String orderId;

  /// What this device knows of the check ([Outbox.checkKeys]), for the words that name it.
  final Map<String, dynamic> check;

  /// Its steps that wait, as they were rung in.
  final List<Map<String, dynamic>> steps;

  /// The check it waits for, where the hub did not fail on this one itself: a dish goes between the two,
  /// and that one was set aside. Null for a check the hub failed on.
  final String? behind;
}
