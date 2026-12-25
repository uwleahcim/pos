import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/say.dart';

/// A message at the foot of the screen (docs/one-look.md, "A message at the foot takes the place of the one
/// before"): the newest is read at once and none waits its turn. Before, a message said from about fifty
/// places waited four seconds behind each one said before it, and behind a message with a button (Undo, Put
/// back) it waited until somebody tapped that button, since Flutter 3.50 keeps such a message up.

/// A screen to say things on.
Future<ScaffoldMessengerState> stage(WidgetTester tester) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox.expand())));
  return tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
}

SnackBar bar(String words, {SnackBarAction? action, bool? persist, Duration time = const Duration(seconds: 4)}) =>
    SnackBar(content: Text(words), action: action, persist: persist, duration: time);

/// Long enough for one message to go out and the next to come in.
Future<void> aMoment(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> seconds(WidgetTester tester, int n) async {
  for (var i = 0; i < n * 2; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Iterable<File> sources() =>
    Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));

/// What stands between the brackets of each `.say(` in [source], up to the bracket that closes it.
Iterable<String> said(String source) sync* {
  for (final match in '.say('.allMatches(source)) {
    var depth = 1, at = match.end;
    while (depth > 0 && at < source.length) {
      final c = source[at++];
      if (c == '(') depth++;
      if (c == ')') depth--;
    }
    yield source.substring(match.end, at);
  }
}

void main() {
  group('A message at the foot of the screen', () {
    testWidgets('takes the place of the one that is showing: the newest is read at once', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('Hot tea added'));
      await seconds(tester, 1);
      expect(find.text('Hot tea added'), findsOneWidget);
      messenger.say(bar('Sent to the kitchen'));
      await aMoment(tester);
      expect(find.text('Sent to the kitchen'), findsOneWidget);
      expect(find.text('Hot tea added'), findsNothing);
    });

    testWidgets('said in a burst, only the last is shown, and none comes up after it', (tester) async {
      final messenger = await stage(tester);
      messenger
        ..say(bar('One'))
        ..say(bar('Two'))
        ..say(bar('Three'));
      await aMoment(tester);
      expect(find.text('Three'), findsOneWidget);
      expect(find.text('One'), findsNothing);
      expect(find.text('Two'), findsNothing);
      await seconds(tester, 5);
      expect(find.byType(SnackBar), findsNothing, reason: 'it went after its time, and nothing waited behind it');
      await seconds(tester, 5);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('said while one is on its way out, it takes the place of the one that was next', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('One'));
      await seconds(tester, 1);
      messenger.say(bar('Two'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100)); // One is going out, Two is next
      messenger.say(bar('Three'));
      await aMoment(tester);
      expect(find.text('Three'), findsOneWidget);
      expect(find.text('Two'), findsNothing);
      await seconds(tester, 5);
      expect(find.byType(SnackBar), findsNothing, reason: 'Two does not come up after it');
    });

    testWidgets('one with a button gives way to the next message, though it stays until it is tapped', (tester) async {
      final messenger = await stage(tester);
      messenger.say(
        bar(
          'Garcia left',
          action: SnackBarAction(label: 'Put back', onPressed: () {}),
        ),
      );
      await seconds(tester, 30);
      expect(find.text('Garcia left'), findsOneWidget, reason: 'Flutter keeps a message with a button up');
      messenger.say(bar('Chen is seated'));
      await aMoment(tester);
      expect(find.text('Chen is seated'), findsOneWidget, reason: 'it waited behind the button for good');
      expect(find.text('Garcia left'), findsNothing);
    });
  });

  group('A warning', () {
    testWidgets('is not cut short: what is said while it shows is said when it has gone', (tester) async {
      final messenger = await stage(tester);
      messenger.say(
        bar('ALLERGY: Kung pao chicken contains Peanuts.', time: const Duration(seconds: 8)),
        warning: true,
      );
      await seconds(tester, 2);
      messenger.say(bar('Sent to the kitchen'));
      await aMoment(tester);
      expect(find.textContaining('ALLERGY'), findsOneWidget);
      expect(find.text('Sent to the kitchen'), findsNothing);
      await seconds(tester, 4);
      expect(find.textContaining('ALLERGY'), findsOneWidget, reason: 'six seconds of its eight');
      await seconds(tester, 5);
      expect(find.textContaining('ALLERGY'), findsNothing);
      expect(find.text('Sent to the kitchen'), findsOneWidget);
      await seconds(tester, 5);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('what waited for it is said once: not again after the next warning', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('ALLERGY: one', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 1);
      messenger.say(bar('Sent to the kitchen'));
      await seconds(tester, 10);
      expect(find.text('Sent to the kitchen'), findsOneWidget);
      await seconds(tester, 5);
      messenger.say(bar('ALLERGY: two', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 11);
      expect(find.byType(SnackBar), findsNothing, reason: 'nothing was said while the second one showed');
    });

    testWidgets('of what is said while it shows, only the newest is said after it', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('ALLERGY: 2 dishes', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 1);
      messenger.say(bar('One'));
      await seconds(tester, 1);
      messenger.say(bar('Two'));
      await seconds(tester, 9);
      expect(find.text('Two'), findsOneWidget);
      expect(find.text('One'), findsNothing);
      await seconds(tester, 5);
      expect(find.byType(SnackBar), findsNothing, reason: 'the older one does not come up after it');
    });

    testWidgets('takes the place of a plain message at once', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('Hot tea added'));
      await seconds(tester, 1);
      messenger.say(
        bar('ALLERGY: Kung pao chicken contains Peanuts.', time: const Duration(seconds: 8)),
        warning: true,
      );
      await aMoment(tester);
      expect(find.textContaining('ALLERGY'), findsOneWidget);
      expect(find.text('Hot tea added'), findsNothing);
    });

    testWidgets('gives way to a newer warning, and what waited is said after that one', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('ALLERGY: one', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 1);
      messenger.say(bar('Sent to the kitchen'));
      messenger.say(bar('ALLERGY: two', time: const Duration(seconds: 8)), warning: true);
      await aMoment(tester);
      expect(find.text('ALLERGY: two'), findsOneWidget);
      expect(find.text('ALLERGY: one'), findsNothing);
      expect(find.text('Sent to the kitchen'), findsNothing);
      await seconds(tester, 11);
      expect(find.text('ALLERGY: two'), findsNothing);
      expect(find.text('Sent to the kitchen'), findsOneWidget);
    });

    testWidgets('swiped or tapped away early, what waited is said then', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('ALLERGY: one', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 1);
      messenger.say(bar('Sent to the kitchen'));
      messenger.hideCurrentSnackBar();
      await aMoment(tester);
      expect(find.text('ALLERGY: one'), findsNothing);
      expect(find.text('Sent to the kitchen'), findsOneWidget);
      // and a plain message replaces the next plain one again: no warning stands any more
      messenger.say(bar('Paid'));
      await aMoment(tester);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Sent to the kitchen'), findsNothing);
    });

    testWidgets('hush takes everything away, and nothing that waited comes up', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('ALLERGY: one', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 1);
      messenger.say(bar('Sent to the kitchen'));
      messenger.hush();
      await aMoment(tester);
      expect(find.byType(SnackBar), findsNothing);
      await seconds(tester, 10);
      expect(find.byType(SnackBar), findsNothing);
      // somebody else is at the screen now: what is said is said at once
      messenger.say(bar('Hi Ben'));
      await aMoment(tester);
      expect(find.text('Hi Ben'), findsOneWidget);
      messenger.say(bar('Hot tea added'));
      await aMoment(tester);
      expect(find.text('Hot tea added'), findsOneWidget);
      expect(find.text('Hi Ben'), findsNothing);
    });
  });

  group('After a hush', () {
    testWidgets('a warning that had not come up yet does not go on standing', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('Hot tea added'));
      await seconds(tester, 1);
      // the warning waits a quarter of a second for the plain message to go out, and the screen changes hands
      messenger.say(bar('ALLERGY: one', time: const Duration(seconds: 8)), warning: true);
      messenger.hush();
      await aMoment(tester);
      expect(find.byType(SnackBar), findsNothing);
      messenger.say(bar('Hi Ben'));
      await aMoment(tester);
      expect(find.text('Hi Ben'), findsOneWidget, reason: 'nothing stands that it would wait for');
    });

    testWidgets('what waited before it is not said after the next warning', (tester) async {
      final messenger = await stage(tester);
      messenger.say(bar('ALLERGY: one', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 1);
      messenger.say(bar('Sent to the kitchen'));
      messenger.hush();
      await aMoment(tester);
      messenger.say(bar('ALLERGY: two', time: const Duration(seconds: 8)), warning: true);
      await seconds(tester, 11);
      expect(find.byType(SnackBar), findsNothing, reason: 'that was said to whoever stood here before');
    });
  });

  group('Every screen says it this way', () {
    test('no file shows a message of its own, or clears them, but the one that says how', () {
      final own = [
        for (final file in sources())
          if (!file.path.endsWith('screens/say.dart') &&
              RegExp(r'showSnackBar\(|clearSnackBars\(').hasMatch(file.readAsStringSync()))
            file.path,
      ];
      expect(own, isEmpty, reason: 'say it with `.say(...)` (lib/screens/say.dart): the newest is read at once');
    });

    test('nothing hides the message that shows only to say the next: saying does that', () {
      final twice = [
        for (final file in sources())
          if (RegExp(r'hideCurrentSnackBar\(\)\s*\.\.say\(|hideCurrentSnackBar\(\);\s*\S*\.say\(')
              .hasMatch(file.readAsStringSync()))
            file.path,
      ];
      expect(twice, isEmpty);
    });

    test('a message with a button says whether it stays until it is tapped', () {
      // Flutter keeps a message with a button up for good unless it is told `persist: false`. Nobody chose
      // that for Undo and Put back: each place says which it wants.
      final silent = [
        for (final file in sources())
          if ('SnackBarAction('.allMatches(file.readAsStringSync()).isNotEmpty &&
              !file.readAsStringSync().contains('persist:'))
            file.path,
      ];
      expect(silent, isEmpty);
    });

    test('the allergy warning on a check is said as a warning', () {
      final allergies = File('lib/screens/order/allergies.dart').readAsStringSync();
      expect(allergies, contains('warning: true'));
      expect(RegExp('warning: true').allMatches(allergies), hasLength(1));
    });

    test('few messages are warnings: each makes the others wait, and many would bring the line back', () {
      // A new one is a choice: it is read to its end because the screen keeps what it says nowhere else and
      // a routine line of the same tap could cover it (docs/one-look.md). Add it here with its reason.
      final warn = {
        for (final file in sources())
          if (said(file.readAsStringSync()).any((words) => words.contains('warning: '))) file.path,
      };
      expect(warn, {
        'lib/screens/order/allergies.dart', // somebody at the table is allergic to what was just rung in
        // a party is at a table and the list or the book does not say so: the same tap says whose table it is
        'lib/screens/orders/seating.dart',
      });
    });
  });

  group('A message with a button', () {
    testWidgets('told to go, goes after its time as it did before Flutter kept such messages up', (tester) async {
      final messenger = await stage(tester);
      messenger.say(
        bar(
          '1 dish went out.',
          action: SnackBarAction(label: 'Undo', onPressed: () {}),
          persist: false,
        ),
      );
      await seconds(tester, 3);
      expect(find.text('1 dish went out.'), findsOneWidget);
      await seconds(tester, 4);
      expect(find.text('1 dish went out.'), findsNothing);
    });
  });
}
