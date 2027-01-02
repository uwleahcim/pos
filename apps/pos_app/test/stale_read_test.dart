// When a screen reads again what the hub keeps for it (lib/stale_read.dart): the one rule the orders screen
// reads its quote times, notes, waitlist, reservation book, online orders, texts and Shipday board by.
//
// The time is a clock the test moves: nothing here waits.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/stale_read.dart';

void main() {
  var now = DateTime(2026, 12, 1, 18);
  DateTime clock() => now;
  void pass(Duration time) => now = now.add(time);

  setUp(() => now = DateTime(2026, 12, 1, 18));

  group('Stale', () {
    test('is due at first, since nothing was read yet, and then not again at once', () {
      final stale = Stale(clock: clock);
      expect(stale.due(), isTrue);
      expect(stale.due(), isFalse);
    });

    test('is due again once it was marked, however little time passed, and once only', () {
      final stale = Stale(clock: clock);
      stale.due();
      stale.mark();
      expect(stale.due(), isTrue);
      expect(stale.due(), isFalse);
      stale.mark();
      stale.mark(); // told twice is one reading
      expect(stale.due(), isTrue);
      expect(stale.due(), isFalse);
    });

    test('is due by itself half a minute after the last reading, and not a moment before', () {
      final stale = Stale(clock: clock);
      stale.due();
      pass(const Duration(seconds: 29, milliseconds: 999));
      expect(stale.due(), isFalse);
      pass(const Duration(milliseconds: 1));
      expect(stale.due(), isTrue);
      // the half minute counts from that reading, not from the first
      pass(const Duration(seconds: 29));
      expect(stale.due(), isFalse);
      pass(const Duration(seconds: 1));
      expect(stale.due(), isTrue);
    });

    test('a marked reading starts the wait over', () {
      final stale = Stale(clock: clock);
      stale.due();
      pass(const Duration(seconds: 20));
      stale.mark();
      expect(stale.due(), isTrue);
      pass(const Duration(seconds: 20)); // forty seconds after the first reading, twenty after the last
      expect(stale.due(), isFalse);
    });

    test('waits as long as it was told to (the notes: two minutes)', () {
      final stale = Stale(every: const Duration(minutes: 2), clock: clock);
      stale.due();
      pass(const Duration(seconds: 119));
      expect(stale.due(), isFalse);
      pass(const Duration(seconds: 1));
      expect(stale.due(), isTrue);
    });

    test('with no time of its own, is due only when marked (the online orders)', () {
      final stale = Stale(every: null, clock: clock);
      expect(stale.due(), isTrue);
      pass(const Duration(days: 1));
      expect(stale.due(), isFalse);
      stale.mark();
      expect(stale.due(), isTrue);
    });

    test('goes by the wall clock unless given another', () {
      final stale = Stale();
      expect(stale.due(), isTrue);
      expect(stale.due(), isFalse);
      expect(stale.every, const Duration(seconds: 30));
    });
  });

  group('StaleRead', () {
    // What the screen holds, the answers the hub gives one after another, and what happened in order.
    late String? held;
    late List<String> log;
    late List<Object?> answers; // a String, null, or an error to throw
    late bool alive;

    setUp(() {
      held = null;
      log = [];
      answers = [];
      alive = true;
    });

    Future<String?> ask() async {
      log.add('ask');
      final answer = answers.removeAt(0);
      if (answer is Exception) throw answer;
      return answer as String?;
    }

    StaleRead<String?> reader({
      Duration? every = const Duration(seconds: 30),
      bool Function()? when,
      bool first = false,
      void Function(Stale it)? lost,
    }) => StaleRead<String?>(
      ask,
      held: () => held,
      keep: (answer) {
        log.add('keep $answer');
        held = answer;
      },
      alive: () => alive,
      when: when,
      first: first ? () => log.add('first') : null,
      lost: lost,
      every: every,
      clock: clock,
    );

    test('asks at first and keeps the answer', () async {
      final stale = reader();
      answers = ['a'];
      await stale.read();
      expect(log, ['ask', 'keep a']);
      expect(held, 'a');
    });

    test('asks nobody while the reading holds: not within half a minute, unless marked', () async {
      final stale = reader();
      answers = ['a', 'b', 'c'];
      await stale.read();
      await stale.read();
      pass(const Duration(seconds: 29));
      await stale.read();
      expect(log, ['ask', 'keep a']);
      stale.mark();
      await stale.read();
      expect(log, ['ask', 'keep a', 'ask', 'keep b']);
      pass(const Duration(seconds: 30));
      await stale.read();
      expect(log, ['ask', 'keep a', 'ask', 'keep b', 'ask', 'keep c']);
    });

    test('an answer that is the very one held is not kept again: nothing to redraw', () async {
      final stale = reader();
      final same = String.fromCharCodes('same'.codeUnits);
      held = same;
      answers = [same];
      await stale.read();
      expect(log, ['ask']);
      // an equal answer that is another object is a new one: the hub hands back the same object while
      // nothing changed, and that is what is gone by
      answers = [String.fromCharCodes('same'.codeUnits)];
      stale.mark();
      await stale.read();
      expect(log, ['ask', 'ask', 'keep same']);
    });

    test('null is an answer like another: kept over something, not kept over nothing', () async {
      final stale = reader();
      held = 'a';
      answers = [null, null];
      await stale.read();
      expect(log, ['ask', 'keep null']);
      stale.mark();
      await stale.read();
      expect(log, ['ask', 'keep null', 'ask']);
    });

    test('when nothing answers, the screen keeps what it showed and is not asked again at once', () async {
      final stale = reader();
      held = 'a';
      answers = [ApiException('no backend answered'), 'b'];
      await stale.read();
      expect(log, ['ask']);
      expect(held, 'a');
      // the failed reading was a reading: the next is in half a minute, or when the hub says so
      await stale.read();
      expect(log, ['ask']);
      pass(const Duration(seconds: 30));
      await stale.read();
      expect(log, ['ask', 'ask', 'keep b']);
    });

    test('an answer that was lost on its way is told of, and one that a hub refused or failed on is not', () async {
      final stale = reader(
        lost: (it) {
          log.add('lost');
          it.mark();
        },
      );
      held = 'a';
      answers = [
        ApiException('no backend answered'),
        ApiException('Not now.', status: 409),
        ApiException('Something went wrong on the hub', faulted: true),
        'b',
      ];
      await stale.read();
      expect(log, ['ask', 'lost']);
      // whoever was told had it marked: it is due at once
      await stale.read();
      expect(log, ['ask', 'lost', 'ask']);
      await stale.read();
      expect(log, ['ask', 'lost', 'ask'], reason: 'the hub would say the same');
      pass(const Duration(seconds: 30));
      await stale.read();
      expect(log, ['ask', 'lost', 'ask', 'ask']);
      pass(const Duration(seconds: 30));
      await stale.read();
      expect(held, 'b');
    });

    test('what is no outage is not swallowed', () async {
      final stale = reader();
      answers = [const FormatException('not what the hub says')];
      await expectLater(stale.read(), throwsFormatException);
      expect(log, ['ask']);
    });

    test('an answer that comes when the screen is gone is dropped', () async {
      final answer = Completer<String?>();
      final gone = StaleRead<String?>(
        () => answer.future,
        held: () => held,
        keep: (answer) => log.add('keep $answer'),
        alive: () => alive,
        clock: clock,
      );
      final reading = gone.read();
      alive = false;
      answer.complete('late');
      await reading;
      expect(log, isEmpty);
      // (and one with nobody to say whether it is there is always there)
      final always = StaleRead<String?>(
        () async => 'a',
        held: () => held,
        keep: (answer) => log.add('keep $answer'),
        clock: clock,
      );
      await always.read();
      expect(log, ['keep a']);
    });

    test('while it may not be read, nobody is asked and it stays as stale as it was', () async {
      var may = false;
      final stale = reader(when: () => may);
      answers = ['a'];
      await stale.read();
      await stale.read();
      expect(log, isEmpty);
      // the moment it may, it is read: nothing of the staleness was used up
      may = true;
      await stale.read();
      expect(log, ['ask', 'keep a']);
      // and once read, being allowed is not being due
      await stale.read();
      expect(log, ['ask', 'keep a']);
    });

    test('with no time of its own it is read when marked and never by the clock (the online orders)', () async {
      final stale = reader(every: null);
      answers = ['a', 'b'];
      await stale.read();
      pass(const Duration(hours: 3));
      await stale.read();
      expect(log, ['ask', 'keep a']);
      stale.mark();
      await stale.read();
      expect(log, ['ask', 'keep a', 'ask', 'keep b']);
    });

    test('what goes with a reading is started before the hub is asked, and only when it is due', () async {
      final stale = reader(first: true);
      answers = ['a', ApiException('no backend answered')];
      await stale.read();
      await stale.read();
      expect(log, ['first', 'ask', 'keep a']);
      // it goes with a reading that fails, too: it was started before anybody knew
      stale.mark();
      await stale.read();
      expect(log, ['first', 'ask', 'keep a', 'first', 'ask']);
    });

    test('the hub is asked in the same turn the reading is called in', () {
      final stale = reader(first: true);
      answers = ['a'];
      unawaited(stale.read());
      expect(log, ['first', 'ask'], reason: 'two readings called one after the other ask in that order');
    });
  });
}
