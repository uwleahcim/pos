// A sheet that comes up from the bottom edge is as tall as what it holds, and scrolls where the screen is not
// tall enough for it (docs/how-much-fits.md, "A sheet from the bottom edge").
//
// Unless it is told otherwise the toolkit gives a sheet nine sixteenths of the screen's height and cuts off
// what is under that. A phone held sideways is 390 high: its 219 had the two checks of a table and not the
// whole of the row under them, and no finger could bring it up.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/sheet.dart' show overSheet;

import 'floor_test.dart' show floorJson;
import 'hub.dart';
import 'my_tables_test.dart' show busyFloor, pumpMap;
import 'print_layouts_test.dart' show pumpLayouts;
import 'repeat_taps_test.dart' show answered, finish, mike, opened, pumpHome, tapTable;
import 'table_servers_test.dart' show amy;
import 'text_files_out_test.dart' show Files, file, filesOn;
import 'texts_test.dart' show key, lee, pumpTexts, tapKey;

/// A phone held sideways, and the smallest one held so.
const sizes = [Size(844, 390), Size(568, 320)];

/// Table A7 with this many checks: o1 as the map's fixture has it, and others like it.
void Function(Hub hub) checksAt(int count) => (hub) {
  final floor = fixture('floor');
  final first = ((floor['status'] as Map)['A7'] as List).single as Map<String, dynamic>;
  hub.floor = {
    ...floor,
    'status': {
      'A7': [
        for (var n = 1; n <= count; n++) {...first, 'order_id': 'o$n', 'server': 'Server $n'},
      ],
    },
  };
  hub.seatedSince['A7'] = 'o1';
};

/// A floor on which the first [count] tables sat down a quarter of an hour ago and have ordered nothing: each
/// of them needs a look.
void Function(Hub hub) lateAt(int count) => (hub) {
  final sat = (busyFloor(DateTime.now().millisecondsSinceEpoch)['status'] as Map)['B5'] as List;
  final tables = (floorJson()['tables'] as List).cast<Map<String, dynamic>>().take(count).toList();
  expect(tables, hasLength(count));
  hub.floor = floorJson()
    ..['status'] = {
      for (final (n, table) in tables.indexed)
        table['id'] as String: [
          {...sat.single as Map<String, dynamic>, 'order_id': 'late$n'},
        ],
    };
};

/// [row] of the sheet that is up can be brought into sight with a finger, whole, and touched.
Future<void> reach(WidgetTester tester, Finder row) async {
  expect(row, findsOneWidget);
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  final at = tester.getRect(row), sheet = tester.getRect(find.byType(BottomSheet));
  expect(at.top, greaterThanOrEqualTo(sheet.top));
  expect(at.bottom, lessThanOrEqualTo(sheet.bottom));
  expect(row.hitTestable(), findsOneWidget);
}

void main() {
  for (final size in sizes) {
    final phone = 'on a phone of ${size.width.toInt()} by ${size.height.toInt()}';

    for (final count in [2, 5]) {
      testWidgets('$phone: each of the $count checks of a table can be reached, and a new one', (tester) async {
        final (t, wire) = await pumpHome(tester, mike, hub: checksAt(count));
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await tapTable(tester, tester.getCenter(find.text('A7')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (var n = 1; n <= count; n++) {
          await reach(tester, find.widgetWithText(ListTile, 'A7 · 4 guests · Server $n'));
        }
        final another = find.widgetWithText(ListTile, 'New check at this table');
        await reach(tester, another);
        await tester.tap(another);
        await answered(tester);
        expect(opened(t.hub), hasLength(1));
        await finish(tester, wire);
      });
    }

    testWidgets('$phone: each printer a sample can go to can be reached', (tester) async {
      final t = await pumpLayouts(
        tester,
        size: size,
        arrange: (hub) => hub.printLayouts = {
          ...Hub.defaultPrintLayouts(),
          'printers': [
            for (var n = 1; n <= 6; n++) {'id': 'p$n', 'name': 'Printer $n'},
          ],
        },
      );
      await tester.tap(key('layout-sample'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (var n = 1; n <= 6; n++) {
        await reach(tester, key('sample-printer:p$n'));
      }
      await tester.tap(key('sample-printer:p6'));
      await tester.pumpAndSettle();
      expect(t.hub.layoutSamples.single['printer'], 'p6');
    });

    testWidgets('$phone: each place a text takes a picture or a file from can be reached', (tester) async {
      final files = Files([
        [file('Menu.pdf')],
      ]);
      await pumpTexts(tester, size: size, pickFile: files.call, hub: filesOn);
      await tapKey(tester, 'text-thread:$lee');
      await tapKey(tester, 'text-attach');
      expect(tester.takeException(), isNull);
      for (final from in ['library', 'camera', 'file']) {
        await reach(tester, key('text-attach-$from'));
      }
      await tapKey(tester, 'text-attach-file');
      expect(files.asked, hasLength(1));
      await stop(tester);
    });
  }

  testWidgets('on a phone held sideways three tables that need a look are all in sight', (tester) async {
    await pumpMap(tester, amy, size: sizes.first, hub: lateAt(3));
    await tester.tap(key('attention'));
    await tester.pumpAndSettle();
    final rows = find.descendant(of: find.byType(BottomSheet), matching: find.byType(ListTile));
    expect(rows, findsNWidgets(3));
    for (var n = 0; n < 3; n++) {
      expect(tester.getRect(rows.at(n)).bottom, lessThanOrEqualTo(sizes.first.height));
    }
    await stop(tester);
  });

  testWidgets('a long list of them leaves some of the map over it: a tap there puts it away', (tester) async {
    await pumpMap(tester, amy, size: const Size(390, 844), hub: lateAt(14));
    await tester.tap(key('attention'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(BottomSheet)).top, greaterThan(100));
    await tester.tapAt(const Offset(195, 50));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await stop(tester);
  });

  testWidgets('one that needs more than the whole of an upright phone ends under its clock', (tester) async {
    final (_, wire) = await pumpHome(tester, mike, hub: checksAt(12));
    const clock = FakeViewPadding(top: 59, bottom: 34);
    tester.view
      ..physicalSize = const Size(393, 852)
      ..padding = clock
      ..viewPadding = clock;
    await tester.pumpAndSettle();
    await tapTable(tester, tester.getCenter(find.text('A7')));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(BottomSheet)).top, 59 + overSheet); // (a strip over it, where a tap closes it)
    await reach(tester, find.widgetWithText(ListTile, 'New check at this table'));
    await finish(tester, wire);
  });

  test('every sheet from the bottom edge is as tall as what it holds, and clear of the clock and the camera', () {
    final cut = <String>[];
    for (final entry in Directory('lib').listSync(recursive: true)) {
      if (entry is! File || !entry.path.endsWith('.dart')) continue;
      for (final part in entry.readAsStringSync().split('showModalBottomSheet<').skip(1)) {
        // (what a call says of its sheet stands before what the sheet is built of)
        final said = part.split('builder:').first;
        for (final word in ['isScrollControlled: true', 'useSafeArea: true']) {
          if (!said.contains(word)) cut.add('${entry.path.replaceAll(r'\', '/')} does not say $word');
        }
      }
    }
    expect(cut, isEmpty, reason: 'a sheet that does not say it ends at 9/16 of the screen, or runs under the clock');
  });
}
