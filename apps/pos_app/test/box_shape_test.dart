import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/compact.dart';
import 'package:pos_app/screens/span_report.dart' show deviceSpan;
import 'package:pos_app/screens/theme.dart';

import 'every_look.dart' show macWide, phone, smallPhone, tabletUp;

/// Every box has one shape (docs/one-look.md, "A box has one shape"). How wide it is, how far from the edge of
/// the screen it stays and where its words begin is the theme's to say, once: before, forty boxes said it for
/// themselves, and on a phone a box was 358 across or 310, with its words 16, 20 or 24 from its edge under a
/// title at 24.
void main() {
  Future<Rect> opened(WidgetTester tester, Size size, Widget box) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(context: context, builder: (_) => box),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return tester.getRect(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);
  }

  const question = AlertDialog(
    title: Text('Take the price change back?'),
    content: Text(
      'Every size goes back to the price it had before the change, on every screen and from the next dish rung on. '
      'Checks that are open keep the prices they were rung at. The change stays in the list, with who took it back.',
    ),
    actions: [TextButton(onPressed: null, child: Text('Cancel'))],
  );

  testWidgets('on a phone a box stands 16 from each side, whatever is in it', (tester) async {
    for (final size in [phone.size, smallPhone.size]) {
      final at = await opened(tester, size, question);
      expect((at.left, size.width - at.right), (16, 16));
    }
    final typed = await opened(tester, phone.size, const AlertDialog(title: Text('Name'), content: TextField()));
    expect((typed.left, phone.size.width - typed.right), (16, 16));
  });

  testWidgets('on a tablet and a Mac a question is read in short lines: a box is at most 560 wide', (tester) async {
    for (final size in [tabletUp.size, macWide.size]) {
      expect((await opened(tester, size, question)).width, 560);
      // (a dish with a long name in the title made a box as wide as the name)
      final named = await opened(
        tester,
        size,
        AlertDialog(
          title: Text('How many ${'Crispy Aromatic Szechuan Peppercorn Chicken ' * 3}?'),
          content: const TextField(),
        ),
      );
      expect(named.width, 560);
    }
  });

  testWidgets('a box that holds a page of settings may be wider, on a tablet on its side and a Mac', (tester) async {
    final wide = await opened(
      tester,
      macWide.size,
      const AlertDialog(
        constraints: roomyBox,
        title: Text('The points'),
        content: SizedBox(width: 640, child: Text('Points a dollar')),
      ),
    );
    expect(wide.width, 640 + 48);
  });

  testWidgets("Flutter's own boxes for a day, a time and some days keep the size they have", (tester) async {
    Future<Size> picked(Future<void> Function(BuildContext context) open) async {
      tester.view
        ..physicalSize = macWide.size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext at;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: PosTheme.light(),
          home: Builder(
            builder: (context) {
              at = context;
              return const SizedBox();
            },
          ),
        ),
      );
      open(at).ignore();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return tester.getSize(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first);
    }

    final day = DateTime(2026, 11, 16);
    final one = await picked(
      (context) => showDatePicker(context: context, initialDate: day, firstDate: DateTime(2026), lastDate: day),
    );
    expect(one.width, 496);
    final time = await picked(
      (context) => showTimePicker(context: context, initialTime: const TimeOfDay(hour: 18, minute: 0)),
    );
    expect(time.width, 560);
    final span = await picked((context) => deviceSpan(context, null));
    expect(span, macWide.size, reason: 'the months of the calendar have the whole window, as ever');
  });

  test('no box says for itself how far from the edge it stays, or where its words begin', () {
    // what is different about each of these, and why
    const own = {
      // a call on the phone lies over the top of the screen, and the box starts under it
      'lib/screens/booking_dialog.dart': {'insetPadding'},
      // the keys of a PIN, on a small phone with the device's own keyboard up
      'lib/screens/pin_prompt.dart': {'titlePadding', 'contentPadding', 'actionsPadding'},
      // the bar that says there is more to scroll stands beside the words
      'lib/screens/raise_prices_dialog.dart': {'contentPadding'},
      // rows that light up from edge to edge under a finger
      'lib/screens/print_layouts_dialogs.dart': {'contentPadding'},
    };
    final said = <String, Set<String>>{};
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      // (said in the words all of them share, what is around the title and the words is not a box's own: it is less
      // on a phone held sideways, docs/how-much-fits.md)
      final source = file
          .readAsStringSync()
          .replaceAll('titlePadding: boxTitle(context),', '')
          .replaceAll('contentPadding: boxInside(context),', '');
      for (final start in RegExp(r'\b(AlertDialog|SimpleDialog)\(').allMatches(source)) {
        final its = _arguments(source, start.end);
        for (final name in ['insetPadding', 'titlePadding', 'contentPadding', 'actionsPadding']) {
          if (its.contains(name)) (said[file.path.replaceAll(r'\', '/')] ??= {}).add(name);
        }
      }
    }
    expect(said, own);
  });
}

/// The names of the arguments given to what is built at [at], just inside its bracket: those of the thing itself,
/// not of what is in it.
Set<String> _arguments(String source, int at) {
  final names = <String>{};
  var depth = 0;
  var from = at;
  for (var i = at; ; i++) {
    final letter = source[i];
    if (source.startsWith('//', i)) {
      i = source.indexOf('\n', i);
    } else if (letter == "'" || letter == '"') {
      i = _endOfText(source, i);
    } else if ('([{'.contains(letter)) {
      depth++;
    } else if (')]}'.contains(letter)) {
      if (--depth < 0) return names;
    } else if (depth == 0 && letter == ':') {
      final name = RegExp(r'(\w+)\s*$').firstMatch(source.substring(from, i))?.group(1);
      if (name != null) names.add(name);
    } else if (depth == 0 && letter == ',') {
      from = i + 1;
    }
  }
}

/// Where the piece of text that begins at [at] ends: a bracket or a comma in it says nothing of the code.
int _endOfText(String source, int at) {
  final quote = source[at];
  for (var i = at + 1; ; i++) {
    if (source[i] == r'\') {
      i++;
    } else if (source[i] == quote) {
      return i;
    } else if (source.startsWith(r'${', i)) {
      for (var depth = 0; ; i++) {
        if (source[i] == "'" || source[i] == '"') i = _endOfText(source, i);
        if (source[i] == '{') depth++;
        if (source[i] == '}' && --depth == 0) break;
      }
    }
  }
}
