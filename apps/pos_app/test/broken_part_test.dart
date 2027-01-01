// What happens when something goes wrong that nobody wrote for (audit of 2026-12-24, round 1).
//
// The app had no net under it: a part of a screen that threw while it was drawn stood as a bare grey box
// with no words, an error in a timer or a callback went to the device's log and nowhere else, and nothing of
// either was kept. Now the part says so in words, the rest of the screen goes on, and the last twenty of
// whatever went wrong are kept for Settings, under Performance.

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/mishaps.dart';
import 'package:pos_app/screens/mishaps_card.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/setting_search.dart';
import 'package:pos_app/settings.dart';

/// Something whose own words cannot be had either.
class _Mute {
  @override
  String toString() => throw StateError('no words');
}

class _Throws extends StatelessWidget {
  const _Throws();

  @override
  Widget build(BuildContext context) => throw StateError('the dish has no name');
}

void main() {
  var now = DateTime(2026, 12, 24, 18, 5, 9);
  Mishaps fresh() => Mishaps(now: () => now);

  setUp(() => now = DateTime(2026, 12, 24, 18, 5, 9));

  group('what went wrong is kept', () {
    test('newest first, with when and where, and no more than the last twenty', () {
      final mishaps = fresh();
      expect(mishaps.kept, isEmpty);
      for (var n = 1; n <= 23; n++) {
        now = now.add(const Duration(minutes: 1));
        mishaps.record(StateError('trouble $n'), StackTrace.current, where: 'drawing a screen');
      }
      expect(mishaps.kept, hasLength(Mishaps.most));
      final newest = mishaps.kept.first;
      expect((newest.what, newest.where, newest.times), ('Bad state: trouble 23', 'drawing a screen', 1));
      expect(newest.at, DateTime(2026, 12, 24, 18, 28, 9));
      expect(newest.trace, contains('broken_part_test.dart'));
      expect(mishaps.kept.last.what, 'Bad state: trouble 4');
    });

    test('it counts from when the app started, not from when somebody first looked', () {
      final mishaps = fresh();
      now = DateTime(2026, 12, 24, 21, 40);
      expect(mishaps.since, DateTime(2026, 12, 24, 18, 5, 9));
      mishaps.clear();
      expect(mishaps.since, DateTime(2026, 12, 24, 21, 40));
    });

    test(
      'the same thing again and again is one line that counts: a screen that fails at every frame fills nothing',
      () {
        final mishaps = fresh();
        mishaps.record(StateError('other'), null, where: 'outside the screens');
        for (var n = 0; n < 500; n++) {
          now = now.add(const Duration(milliseconds: 16));
          mishaps.record(StateError('overflow'), null, where: 'drawing a screen');
        }
        expect(mishaps.kept, hasLength(2));
        expect((mishaps.kept.first.what, mishaps.kept.first.times), ('Bad state: overflow', 500));
        expect(mishaps.kept.first.at, now, reason: 'when it last happened');
        expect(mishaps.kept.last.what, 'Bad state: other');
      },
    );

    test('whatever it is: keeping it never throws, and a long one is cut', () {
      final mishaps = fresh();
      expect(() => mishaps.record(_Mute(), null, where: 'outside the screens'), returnsNormally);
      expect(mishaps.kept.single.what, '_Mute');
      mishaps.record('x' * 5000, null, where: 'outside the screens');
      expect(mishaps.kept.first.what.length, lessThanOrEqualTo(Mishaps.longest));
      // and one of many lines is one line of the list
      mishaps.record(const FormatException('Unexpected character (at character 1)\n<html>\n^\n'), null, where: 'x');
      expect(mishaps.kept.first.what, 'FormatException: Unexpected character (at character 1) <html> ^');
    });

    test('those who listen are told after the frame it happened in, once, and Start over forgets it all', () async {
      final mishaps = fresh();
      var told = 0;
      mishaps.addListener(() => told++);
      mishaps.record(StateError('one'), null, where: 'drawing a screen');
      mishaps.record(StateError('two'), null, where: 'drawing a screen');
      expect(told, 0, reason: 'not while a screen is being built: a listener would draw in the middle of it');
      await Future<void>.delayed(Duration.zero);
      expect(told, 1);
      mishaps.clear();
      await Future<void>.delayed(Duration.zero);
      expect(mishaps.kept, isEmpty);
      expect(told, 2);
    });
  });

  group('with the net under the app', () {
    testWidgets('a part of a screen that cannot be drawn says so in words, and the rest of the screen is there', (
      tester,
    ) async {
      final mishaps = fresh();
      final wasOnError = FlutterError.onError;
      final wasBuilder = ErrorWidget.builder;
      final wasOutside = PlatformDispatcher.instance.onError;
      final wasPadding = RenderErrorBox.padding;
      try {
        mishaps.install();
        // its words start at the part's corner: Flutter's own start a hundred pixels into it, which a short
        // part (a row, a card) does not have
        expect(RenderErrorBox.padding, const EdgeInsets.all(16));
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  Text('Table 4'),
                  Expanded(child: _Throws()),
                ],
              ),
            ),
          ),
        );
        expect(tester.takeException(), isStateError);
        expect(find.text('Table 4'), findsOneWidget);
        final part = tester.widget<ErrorWidget>(find.byType(ErrorWidget));
        expect(part.message, startsWith(brokenPartWords));
        expect(mishaps.kept.single.what, contains('the dish has no name'));
        expect(mishaps.kept.single.where, 'drawing a screen');

        // and something thrown where no screen is (a timer, a callback) is kept too; it goes on to the
        // device's log as it always did (false: "not dealt with here")
        final outside = PlatformDispatcher.instance.onError!;
        expect(outside(StateError('a timer tripped'), StackTrace.current), wasOutside == null ? isFalse : anything);
        expect(
          (mishaps.kept.first.what, mishaps.kept.first.where),
          ('Bad state: a timer tripped', 'outside the screens'),
        );
      } finally {
        FlutterError.onError = wasOnError;
        ErrorWidget.builder = wasBuilder;
        PlatformDispatcher.instance.onError = wasOutside;
        RenderErrorBox.padding = wasPadding;
      }
    });

    test('the words of a part that cannot be drawn tell the staff what to do, and say no word of the program', () {
      final part = brokenPart(FlutterErrorDetails(exception: StateError('RenderFlex overflowed')));
      expect(part, isA<ErrorWidget>());
      expect(brokenPartWords, 'This part of the screen could not be shown. Go back and open it again.');
      // (a build for the restaurant shows the words alone; one for whoever writes the app adds the error)
      expect((part as ErrorWidget).message, kDebugMode ? contains('RenderFlex overflowed') : brokenPartWords);
    });
  });

  group('Settings, under Performance', () {
    Future<void> pump(WidgetTester tester, Mishaps mishaps) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: MishapsCard(mishaps: mishaps)),
          ),
        ),
      );
    }

    String line(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('mishaps-line'))).data!;

    /// The card hears of it after the frame it happened in, and draws at the next.
    Future<void> heard(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
    }

    testWidgets('say that nothing went wrong since the app started', (tester) async {
      final mishaps = fresh();
      await pump(tester, mishaps);
      expect(find.text('What went wrong'), findsOneWidget);
      expect(line(tester), 'Nothing since 6:05 PM');
      expect(find.byKey(const ValueKey('mishap:0')), findsNothing);
    });

    testWidgets('list what did, newest first, each with when, where and how often, and forget it at Start over', (
      tester,
    ) async {
      final mishaps = fresh();
      await pump(tester, mishaps);
      now = DateTime(2026, 12, 24, 19, 30, 2);
      mishaps.record(StateError('the dish has no name'), null, where: 'drawing a screen');
      mishaps.record(StateError('the dish has no name'), null, where: 'drawing a screen');
      now = DateTime(2026, 12, 24, 19, 41, 7);
      mishaps.record(const FormatException('no such day'), null, where: 'outside the screens');
      await heard(tester);
      expect(line(tester), '2 things since 6:05 PM');
      String row(int n) => tester.widget<Text>(find.byKey(ValueKey('mishap:$n'))).data!;
      expect(row(0), '7:41:07 PM  outside the screens: FormatException: no such day');
      expect(row(1), '7:30:02 PM  drawing a screen, 2 times: Bad state: the dish has no name');

      await tester.tap(find.byKey(const ValueKey('mishaps-reset')));
      await heard(tester);
      expect(line(tester), 'Nothing since 7:41 PM');
      expect(find.byKey(const ValueKey('mishap:0')), findsNothing);
    });

    testWidgets('have the list on the Settings page, under Smoothness, and not while a terminal is first set up', (
      tester,
    ) async {
      final mishaps = fresh()..record(StateError('the dish has no name'), null, where: 'drawing a screen');
      Settings settings() => Settings(device: 'mac1', endpoints: const ['http://hub1:8000']);
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: settings(), mishaps: mishaps),
        ),
      );
      final card = find.byKey(const ValueKey('terminal:mishaps'));
      await tester.scrollUntilVisible(card, 300, scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: card, matching: find.byKey(const ValueKey('mishap:0'))), findsOneWidget);
      expect(
        tester.getTopLeft(card).dy,
        greaterThan(tester.getTopLeft(find.byKey(const ValueKey('terminal:smoothness'))).dy),
        reason: 'last on the page: a line that comes into it pushes nothing down',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: settings(), firstRun: true, mishaps: mishaps),
        ),
      );
      expect(find.text('What went wrong'), findsNothing);
    });

    test('are found in the search of Settings by the words somebody would type', () {
      for (final typed in ['went wrong', 'error', 'crash', 'broken', 'problem']) {
        expect(
          findSettings(typed, terminalSettings).map((entry) => entry.row),
          contains('terminal:mishaps'),
          reason: typed,
        );
      }
    });
  });
}
