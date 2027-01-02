import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/close_box.dart';

/// A box that tells the hub something closes once the hub has it: that box, whatever else was opened or left
/// while the hub was being told (`closeBox`).
void main() {
  /// A page under the orders with a box on it: the page's own context, the box's, and what the box said as it
  /// closed ('nothing' where it closed without a word).
  Future<({BuildContext page, BuildContext box, List<String> said})> open(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Text('The orders')));
    late BuildContext page, box;
    final said = <String>[];
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (context) {
                page = context;
                return const Text('The page');
              },
            ),
          ),
    );
    await tester.pumpAndSettle();
    unawaited(
      showDialog<String>(
        context: page,
        builder: (context) {
          box = context;
          return const Text('The box');
        },
      ).then((words) => said.add(words ?? 'nothing')),
    );
    await tester.pumpAndSettle();
    return (page: page, box: box, said: said);
  }

  testWidgets('it closes with what was saved, and the page under it stays', (tester) async {
    final at = await open(tester);
    closeBox(at.box, 'saved');
    await tester.pumpAndSettle();
    expect(at.said, ['saved']);
    expect(find.text('The box'), findsNothing);
    expect(find.text('The page'), findsOneWidget);
  });

  testWidgets('a picker that was opened over it meanwhile goes too, with nothing picked', (tester) async {
    final at = await open(tester);
    final picked = <int?>[];
    unawaited(showDialog<int>(context: at.box, builder: (_) => const Text('The picker')).then(picked.add));
    await tester.pumpAndSettle();
    closeBox(at.box, 'saved');
    await tester.pumpAndSettle();
    expect(at.said, ['saved']);
    expect(picked, [null]);
    expect(find.text('The picker'), findsNothing);
    expect(find.text('The box'), findsNothing);
    expect(find.text('The page'), findsOneWidget);
  });

  testWidgets('left meanwhile it closes nothing in its place', (tester) async {
    final at = await open(tester);
    Navigator.of(at.box).pop();
    await tester.pump(const Duration(milliseconds: 40)); // on its way out, and still there
    expect(at.box.mounted, isTrue);
    closeBox(at.box, 'saved');
    await tester.pumpAndSettle();
    expect(at.said, ['nothing']);
    expect(find.text('The page'), findsOneWidget);
  });

  test('every box that waited for the hub, or that closes by itself, closes that way', () {
    final pop = RegExp(r'Navigator\.of\(\w+\)\.pop\b'), waited = RegExp(r'\bmounted( &&|\))');
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            // (in one line with the question whether it is still there, or in the line after it; and as what a
            // card is told to do once it is done, which it may do twice: tapped away as its own time is up)
            if (pop.hasMatch(line) &&
                (line.contains('onClose:') ||
                    waited.hasMatch('${index == 0 ? '' : file.readAsLinesSync()[index - 1]}$line')))
              '${file.path}:${index + 1}: ${line.trim()}',
    ];
    expect(found, isEmpty, reason: 'closeBox (screens/close_box.dart) closes a box after a wait');
  });

  test(
    'every box that asks the hub for something before it opens looks first whether its screen is still in front',
    () {
      final method = RegExp(r'^ {0,2}(?:static )?(?:Future<.*?>|void) (\w+)(?:<\w+>)?\(');
      final asks = RegExp(r'\bawait\b.*(?:\bapi\.|\basked\b|Now\(\)|\b_bagQuestion\(\)|\bfirst\?\.call\()');
      final opens = RegExp(r'\bshow(?:Dialog|Sheet)<|\bshowCompMenu\(|\b_approve\(|\baskBag\(');
      final found = <String>{};
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        var name = '', asked = false;
        for (final line in file.readAsLinesSync()) {
          if (method.firstMatch(line) case final starts?) (name, asked) = (starts[1]!, false);
          if (asks.hasMatch(line)) asked = true;
          if (line.contains('inFront(')) asked = false;
          if (asked && opens.hasMatch(line)) found.add('${file.uri.pathSegments.last} $name');
        }
      }
      expect(found, {
        // it says that the menu could not be saved, whatever is open by then
        'saving.dart _save',
        // the notes of the shift wait by themselves until nothing is open over the list of checks (`_inFront`)
        'reads.dart _readNotes',
        // the floor map and the list of checks see to one tap at a time (`_oneTap`)
        'seating.dart _askSeating',
        'seating.dart _seatAt',
        'seating.dart _joins',
        'tables.dart _held',
        'tables.dart _moveTo',
      }, reason: 'inFront (screens/close_box.dart) keeps it from coming up over what was opened meanwhile');
    },
  );
}
