// The app's start (audit of 2026-12-24, round 1).
//
// Everything the app reads from the device before its first screen (its settings, what it saved from the
// hub, the taps not sent yet) was awaited with no catch and no limit: one of them failing or never ending
// left a blank window for good, at every start. Now a start that fails says which step failed, in words,
// and can be tried again; a step that went well is not done twice, and a step still running is waited for,
// not started over.

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/mishaps.dart';
import 'package:pos_app/start.dart';

void main() {
  group('the steps of the start', () {
    test('a step that went well is not done a second time when the start is tried again', () async {
      final steps = StartSteps();
      var read = 0;
      expect(await steps.once('reading the settings', () async => ++read), 1);
      expect(await steps.once('reading the settings', () async => ++read), 1);
      expect(read, 1);
    });

    test('a step that failed names itself in plain words, and is done afresh at the next try', () async {
      final steps = StartSteps();
      var tries = 0;
      Future<String> open() async {
        if (++tries == 1) throw const FileSystemException('No space left on device');
        return 'opened';
      }

      final failed = await steps
          .once('opening what was saved from the hub', open)
          .then<Object?>((v) => v, onError: (e) => e);
      expect(failed, isA<StartFailure>());
      failed as StartFailure;
      expect(failed.doing, 'opening what was saved from the hub');
      expect(failed.cause, isA<FileSystemException>());
      expect(failed.again, isTrue);
      expect(failed.said, contains('No space left on device'));

      expect(await steps.once('opening what was saved from the hub', open), 'opened');
      expect(tries, 2);
    });

    test('a step that throws before it waits for anything fails the same way', () async {
      final steps = StartSteps();
      await expectLater(
        steps.once<int>('finding the folder of the app', () => throw StateError('no folder')),
        throwsA(isA<StartFailure>().having((f) => f.doing, 'doing', 'finding the folder of the app')),
      );
    });

    test('a step that never ends fails the start after a while, and is waited for again, not started twice', () {
      fakeAsync((async) {
        final steps = StartSteps(patience: const Duration(seconds: 20));
        final asked = Completer<String>();
        var started = 0;
        Future<String> ask() {
          started++;
          return asked.future;
        }

        Object? first;
        steps.once('reading the settings', ask).then<void>((_) {}, onError: (Object e) => first = e);
        async.elapse(const Duration(seconds: 19));
        expect(first, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(first, isA<StartFailure>());
        expect((first! as StartFailure).said, 'It took too long.');
        expect((first! as StartFailure).again, isTrue);

        // tried again: the same asking is waited for, and its answer, late as it is, is taken
        String? second;
        steps.once('reading the settings', ask).then((value) => second = value);
        async.elapse(const Duration(seconds: 5));
        asked.complete('mac1');
        async.flushMicrotasks();
        expect((started, second), (1, 'mac1'));
      });
    });

    test('what may not be made twice is not: its failure stands, and says that trying again is no use', () async {
      final steps = StartSteps();
      var made = 0;
      Future<void> assemble() async {
        made++;
        throw StateError('the printer relay');
      }

      for (var n = 0; n < 2; n++) {
        final failed = await steps
            .once('putting the app together', assemble, again: false)
            .then<Object?>((_) => null, onError: (Object e) => e);
        expect(failed, isA<StartFailure>().having((f) => f.again, 'again', isFalse));
      }
      expect(made, 1);
    });
  });

  group('a start that fails', () {
    /// A start of two steps and a first screen, whose second step fails [failing] times.
    ({Future<void> Function(StartSteps) start, List<String> done}) twoSteps(
      void Function(Widget) show, {
      int failing = 1,
    }) {
      final done = <String>[];
      var tries = 0;
      Future<void> start(StartSteps steps) async {
        await steps.once("reading this terminal's settings", () async => done.add('settings'));
        await steps.once('opening what was saved from the hub', () async {
          done.add('saved');
          if (++tries <= failing) throw const FileSystemException('No space left on device');
        });
        show(const MaterialApp(home: Text('the orders')));
      }

      return (start: start, done: done);
    }

    testWidgets('says which step failed, and Try again goes on from that step to the app', (tester) async {
      final shown = <Widget>[];
      final mishaps = Mishaps();
      final (:start, :done) = twoSteps(shown.add);
      await startGuarded(start, show: shown.add, mishaps: mishaps);
      await tester.pumpWidget(shown.single);

      expect(
        find.text('The app could not start. It stopped while opening what was saved from the hub.'),
        findsOneWidget,
      );
      expect(find.text('What the system said'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('start-said'))).data, contains('No space left on device'));
      expect(find.text('the orders'), findsNothing);
      // kept for Settings, like everything else nobody wrote for
      expect(mishaps.kept.single.where, 'starting the app');
      expect(mishaps.kept.single.what, contains('No space left'));

      await tester.tap(find.byKey(const ValueKey('start-again')));
      await tester.pump();
      await tester.pumpWidget(shown.last);
      expect(find.text('the orders'), findsOneWidget);
      expect(done, ['settings', 'saved', 'saved'], reason: 'the settings were read once');
    });

    testWidgets('a second failure is said in the same place, and the button is there again', (tester) async {
      final shown = <Widget>[];
      final (:start, done: _) = twoSteps(shown.add, failing: 2);
      await startGuarded(start, show: shown.add, mishaps: Mishaps());
      await tester.pumpWidget(shown.single);
      await tester.tap(find.byKey(const ValueKey('start-again')));
      await tester.pump();
      await tester.pumpWidget(shown.last);
      expect(shown, hasLength(2));
      expect(find.textContaining('It stopped while opening what was saved from the hub.'), findsOneWidget);
      final again = tester.widget<FilledButton>(find.byKey(const ValueKey('start-again')));
      expect(again.onPressed, isNotNull);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('while it is tried again the button says so and takes no second press', (tester) async {
      final shown = <Widget>[];
      final asked = Completer<void>();
      var starts = 0;
      Future<void> start(StartSteps steps) async {
        starts++;
        await steps.once("reading this terminal's settings", () async {
          if (starts == 1) throw StateError('not yet');
          await asked.future;
        });
        shown.add(const MaterialApp(home: Text('the orders')));
      }

      await startGuarded(start, show: shown.add, mishaps: Mishaps());
      await tester.pumpWidget(shown.single);
      await tester.tap(find.byKey(const ValueKey('start-again')));
      await tester.pump();
      expect(find.text('Trying…'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('start-again'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('start-again')), warnIfMissed: false);
      await tester.pump();
      expect(starts, 2);

      asked.complete();
      await tester.pump();
      expect(shown, hasLength(2));
    });

    testWidgets('where trying again is no use, it says to close the app and open it again, with no button', (
      tester,
    ) async {
      final shown = <Widget>[];
      Future<void> start(StartSteps steps) =>
          steps.once('putting the app together', () => throw StateError('the phone'), again: false);
      await startGuarded(start, show: shown.add, mishaps: Mishaps());
      await tester.pumpWidget(shown.single);
      expect(find.text('The app could not start. It stopped while putting the app together.'), findsOneWidget);
      expect(find.text('Close the app and open it again.'), findsOneWidget);
      expect(find.byKey(const ValueKey('start-again')), findsNothing);
    });

    testWidgets('an error outside every step is caught too', (tester) async {
      final shown = <Widget>[];
      await startGuarded((steps) async => throw StateError('between two steps'), show: shown.add, mishaps: Mishaps());
      await tester.pumpWidget(shown.single);
      expect(find.text('The app could not start. It stopped while starting.'), findsOneWidget);
      expect(find.byKey(const ValueKey('start-again')), findsNothing, reason: 'what was half made is not known');
    });

    testWidgets('fits a phone and a wide window, with large type and a long error', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final size in const [Size(320, 480), Size(1366, 1024), Size(700, 280)]) {
        tester.view.physicalSize = size;
        final failure = StartFailure('opening what was saved from the hub', StateError('x' * 900));
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: StartFailedApp(failure: failure, onAgain: () async {}),
          ),
        );
        expect(tester.takeException(), isNull, reason: '$size');
        await tester.ensureVisible(find.byKey(const ValueKey('start-again')));
        expect(find.byKey(const ValueKey('start-again')).hitTestable(), findsOneWidget, reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  test('main puts the net under the app first, and waits for nothing before the first screen but a named step', () {
    final source = File('lib/main.dart').readAsStringSync();
    // main and the steps it takes; what is put together once the device is read (_assemble) is one step
    final start = source.substring(source.indexOf('Future<void> main()'), source.indexOf('Future<void> _assemble('));
    final net = start.indexOf('Mishaps.shared.install()');
    expect(net, greaterThan(0));
    expect(start.indexOf('await '), greaterThan(net), reason: 'nothing is waited for without the net');
    final waits = 'await '.allMatches(start).length;
    final named = RegExp(r'await (steps\.once|startGuarded)\(').allMatches(start).length;
    expect(waits, named, reason: 'a wait that is no step has no limit and no words when it fails');
    expect(named, greaterThanOrEqualTo(6));
    expect(RegExp(r"await steps\.once\(\s*'putting the app together',\s*\(\) => _assemble\(").hasMatch(start), isTrue);
    expect(start, contains('again: false'), reason: 'what runs for as long as the app does is made once');
  });
}
