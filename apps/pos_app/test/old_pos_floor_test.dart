import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/floor.dart';

import 'floor_guests_test.dart' show key, pumpMap;
import 'floor_readable_test.dart' show look, says, tablet, written;
import 'floor_test.dart' show roomy;
import 'hub.dart';
import 'table_servers_test.dart' show serverTag;
import 'table_tags_test.dart' show seven;

/// The floor map and the checks the hub makes from the old DOS POS's orders (docs/old-pos-orders.md): a
/// table with such a check wears the tag "DOS" whatever its size, and names the server the old POS has on
/// it ("MGR") wherever any type that reads leaves the room.

/// A table's check as the hub's floor tells one rung on the old POS an hour ago: its server by the old
/// POS's name for them, no count of guests, and the mark that it is from there.
Map<String, dynamic> rungOnDos(String id, String server) => {
  'order_id': id,
  'guests': null,
  'server': server,
  'server_id': null,
  'opened_ms': seven - 60 * 60000,
  'items': 2,
  'fired': ['1'],
  'held': <String>[],
  'total': null,
  'timer': {'stage': 'sat', 'since_ms': seven - 60 * 60000},
  'old_pos': true,
};

Finder dosTag(String table) => key('old-pos-tag:$table');

/// The sizes of the lines written on [table] under its name, in points.
List<double> wordSizes(WidgetTester tester, String table) => [
  for (final (at, words, size) in written(tester))
    if (at == table && words != table) size,
];

void main() {
  test('the floor says which checks were rung on the old POS, and a hub older than that says none', () {
    final check = TableCheck.fromJson(rungOnDos('d1', 'MGR'));
    expect((check.oldPos, check.server), (true, 'MGR'));
    expect(check.servedBy('Amy', 's1').oldPos, isTrue); // handed over on this device, it is still from there
    expect(TableCheck.fromJson(rungOnDos('d1', 'MGR')..remove('old_pos')).oldPos, isFalse);
  });

  testWidgets('a table whose check is from the old POS wears the tag DOS, large or small; no other does', (
    tester,
  ) async {
    for (final view in [roomy, tablet]) {
      await pumpMap(
        tester,
        size: view,
        more: {
          'A1': [rungOnDos('d1', 'MGR')],
        },
      );
      expect(
        find.descendant(of: dosTag('A1'), matching: find.text('DOS')),
        findsOne,
        reason: '$view',
      );
      expect(find.bySemanticsLabel('from the old POS'), findsOne, reason: '$view');
      expect(dosTag('A7'), findsNothing, reason: '$view'); // Amy's table, opened here
      expect(dosTag('A8'), findsNothing, reason: '$view'); // a free table
      // on the table's own edge: over a corner of it, clear of its name
      final tag = tester.getRect(dosTag('A1')), table = tester.getRect(look('A1'));
      expect(table.inflate(2).contains(tag.topLeft), isTrue, reason: '$view');
      expect(tag.overlaps(tester.getRect(find.descendant(of: look('A1'), matching: find.text('A1')))), isFalse);
      // and the table says whose it is there
      expect(
        find.descendant(of: serverTag('A1'), matching: find.text('MGR')),
        findsOne,
        reason: '$view',
      );
      expect(tester.takeException(), isNull, reason: '$view');
      await stop(tester);
    }
  });

  testWidgets('a reader with larger type still reads whose table it is: a small table names its server in the '
      'largest type that leaves the room', (tester) async {
    // On a tablet's whole floor A1 has the room for its name, its server and its minutes in the type
    // everyone reads, and not in type a third larger.
    await pumpMap(
      tester,
      size: tablet,
      more: {
        'A1': [rungOnDos('d1', 'MGR')],
      },
    );
    expect(says(tester, 'A1'), ['A1', 'MGR', '60m']);
    final written1 = wordSizes(tester, 'A1');
    await stop(tester);

    await pumpMap(
      tester,
      size: tablet,
      textScale: 1.3,
      more: {
        'A1': [rungOnDos('d1', 'MGR')],
      },
    );
    expect(says(tester, 'A1'), ['A1', 'MGR', '60m']);
    final larger = wordSizes(tester, 'A1');
    for (var i = 0; i < larger.length; i++) {
      expect(larger[i], greaterThanOrEqualTo(written1[i] - 0.01)); // never smaller than everyone reads
      expect(larger[i], lessThan(written1[i] * 1.3 - 0.01)); // and not the third larger, which had no room
    }
    expect(tester.takeException(), isNull);
    await stop(tester);

    // Where the table has the room, the reader's larger type is what is written.
    await pumpMap(
      tester,
      size: roomy,
      more: {
        'A1': [rungOnDos('d1', 'MGR')],
      },
    );
    final roomy1 = wordSizes(tester, 'A1');
    await stop(tester);
    await pumpMap(
      tester,
      size: roomy,
      textScale: 1.3,
      more: {
        'A1': [rungOnDos('d1', 'MGR')],
      },
    );
    expect(says(tester, 'A1'), ['A1', 'MGR', '60m']);
    final roomy13 = wordSizes(tester, 'A1');
    for (var i = 0; i < roomy13.length; i++) {
      expect(roomy13[i], closeTo(roomy1[i] * 1.3, 0.01));
    }
    await stop(tester);
  });
}
