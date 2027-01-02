import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/roster.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/deliveries_screen.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/menu_panel.dart' show ChoiceGrid, ChoiceTile;
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/printers_screen.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/runs_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/waitlist_screen.dart';
import 'package:pos_app/session.dart';

import 'bags_test.dart' show heading, linda, pencil, pumpToGo, toGoLine;
import 'delivery_board_test.dart' show reyes, zhang;
import 'face_enroll_test.dart' show FrameCamera, person;
import 'hub.dart';
import 'location_rows.dart' show bringUp;
import 'printers_screen_test.dart' show station;
import 'reservations_test.dart' show five, week;
import 'table_moves_test.dart' show floorThatMoves;
import 'text_files_out_test.dart' show Files, chooseFile, file;
import 'text_pictures_test.dart' show Chooser, choose, picture;
import 'texts_test.dart' as texts show lee, pumpTexts, tapKey, twoConversations;
import 'under_the_keyboard_test.dart' show lands, large, linesOf, small;
import 'waitlist_test.dart' show seven, three;

/// What the audit of 2026-12-24 still listed for a small phone with large type (docs/how-much-fits.md, "What
/// a finger needs", "A list that is picked from" and "A top bar on a phone"): two buttons a finger got on
/// less than 44 across (the pencil of a bag, which keeps its heading slim) or 44 by 44, three lists in the settings whose names ran out of their box, and a word in a phone's
/// top bar. Four boxes of a fixed height the audit named hold at this size, and are kept so here.

const usual = Size(390, 844);
const finger = 44.0;

/// How tall a bag's heading is between its two lines, and so its pencil: as it always was.
const slim = 32.0;

/// The line drawn over and under a heading of the check.
const line = 0.7;

Finder key(String name) => find.byKey(ValueKey(name));

/// A phone of [size] with its type at [type], set after whatever a helper set.
void phone(WidgetTester tester, Size size, {double type = 1}) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = type;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// A finger on [button] anywhere in [at] lands on it: its four corners and its middle.
void wholeToTouch(WidgetTester tester, Finder button, Rect at) {
  for (final point in [
    at.topLeft + const Offset(1, 1),
    at.topRight + const Offset(-1, 1),
    at.bottomLeft + const Offset(1, -1),
    at.bottomRight - const Offset(1, 1),
    at.center,
  ]) {
    expect(lands(tester, button, point), isTrue, reason: 'a finger at $point misses it: it stands at $at');
  }
}

/// A to-go order in two bags and a dish in none, with its check shown, on a phone of [size].
Future<void> bags(WidgetTester tester, Size size, {double type = 1, String status = 'open'}) async {
  final t = await pumpToGo(
    tester,
    linda({'L1': toGoLine('Egg roll', bag: 1), 'L2': toGoLine('Duck', bag: 2), 'L3': toGoLine('Soda')}, status: status),
    size: size,
  );
  phone(tester, size, type: type);
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(theCheckTab);
  await tester.pumpAndSettle();
}

/// Lee's conversation with two pictures and a file picked for the next text.
Future<void> picked(WidgetTester tester, Size size, {double type = 1}) async {
  final chooser = Chooser([
    [picture(1), picture(2)],
  ]);
  final files = Files([
    [file('menu.pdf', size: 48000)],
  ]);
  // (picked on a phone of the usual size, which is then made [size]: in a test's wide letters the sheet a
  // file is chosen from is taller than a small phone gives it, and that is not what is looked at here)
  await texts.pumpTexts(
    tester,
    size: usual,
    theme: PosTheme.light(),
    pick: chooser.call,
    pickFile: files.call,
    hub: (hub) {
      texts.twoConversations(hub);
      hub.textSend = {...Hub.sendsFiles};
    },
  );
  phone(tester, usual);
  await tester.pumpAndSettle();
  await texts.tapKey(tester, 'text-thread:${texts.lee}');
  await choose(tester);
  await chooseFile(tester);
  phone(tester, size, type: type);
  await tester.pumpAndSettle();
}

/// Where the picture of what was picked as number [n] stands.
Rect pictureAt(WidgetTester tester, int n) =>
    tester.getRect(find.descendant(of: key('text-picked:$n'), matching: find.byType(Image)));

/// The printers page with one printer at the wok and these other [stations], to-go orders printing whole at
/// [toGo].
Future<void> printers(
  WidgetTester tester,
  Size size, {
  double type = 1,
  required List<Map<String, dynamic>> stations,
  required String toGo,
}) async {
  final t = await terminal(tester);
  phone(tester, size, type: type);
  t.hub.printers = {
    'printers': [
      {'id': 'p1', 'station': 'wok1', 'address': '172.19.1.162', 'dialect': 'escpos', 'fallbacks': <String>[]},
    ],
    'takeout_station': toGo,
    'source': 'settings',
  };
  t.hub.stations = {
    'stations': [station('wok1', 'Wok 1', dishes: 120, printer: 'p1'), ...stations],
    'missing': <String>[],
    'takeout_station': toGo,
  };
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: PrintersScreen(api: t.api, token: 'tok-admin', addresses: const ['172.19.1.44']),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> scrollTo(WidgetTester tester, Finder one) async {
  if (one.evaluate().isEmpty) {
    await tester.scrollUntilVisible(one, 100, scrollable: find.byType(Scrollable).first, maxScrolls: 200);
  }
  await tester.ensureVisible(one);
  await tester.pumpAndSettle();
}

const longStations = [('sushi', 'Sushi bar and cold appetizers'), ('expo', 'Expediter at the pass by the door')];

/// The settings of the place with the hands-free card brought up, the screen signing out after [away].
Future<void> handsFree(WidgetTester tester, Size size, {double type = 1, int away = 600}) async {
  final t = await terminal(tester);
  t.hub.faceStatus = {'enabled': false, 'ready': true, 'active': false, 'enrolled': 1, 'model': 'r50', 'error': null};
  t.hub.staffList = [person('s1', 'Amy', 'server', samples: 5), person('s2', 'Ben', 'bartender')];
  t.hub.handsFree = {'switch': true, 'away_seconds': away};
  phone(tester, size, type: type);
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1', camera: FrameCamera()),
    ),
  );
  await tester.pumpAndSettle();
  await bringUp(tester, 'hands-free-away-row');
}

/// The Deliveries screen by itself for a manager, on a hub that is linked to Shipday.
Future<Terminal> deliveries(WidgetTester tester, Size size, {double type = 1}) async {
  final t = await terminal(tester);
  t.session.staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
  t.hub
    ..delivers = true
    ..withDrivers()
    ..keepsStages = true
    ..shipday = Hub.shipdayStands(drivers: [reyes, zhang], orders: [], can: const ['driver', 'status', 'ready']);
  phone(tester, size, type: type);
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: DeliveriesScreen(
        api: t.api,
        outbox: t.outbox,
        session: t.session,
        roster: Roster.none,
        onOpen: (_) async {},
      ),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// Nothing inside [found] is wider than the row it stands in, nor are a row's things together.
void spillsNothing(WidgetTester tester, Finder found) {
  var rows = 0;
  for (final element in find.descendant(of: found, matching: find.byType(Row)).evaluate()) {
    final row = element.renderObject! as RenderFlex;
    var together = 0.0;
    row.visitChildren((child) => together += (child as RenderBox).size.width);
    expect(together, lessThanOrEqualTo(row.size.width + 0.01), reason: 'a row of $found spills');
    rows++;
  }
  expect(rows, greaterThan(0));
}

/// The words in [found] are whole: as tall as they ask to be at the width they have, on one line.
void wholeWords(WidgetTester tester, Finder found) {
  // (words that a screen reader hears otherwise are wrapped: the letters are inside)
  final letters = find.descendant(of: found, matching: find.byType(RichText));
  if (letters.evaluate().isNotEmpty) found = letters;
  final said = tester.renderObject<RenderParagraph>(found);
  expect(linesOf(tester, found), 1, reason: '$found');
  expect(said.size.height, greaterThanOrEqualTo(said.getMaxIntrinsicHeight(said.size.width)), reason: '$found');
}

void main() {
  group('The pencil that names a bag', () {
    for (final (name, size, type) in [('a small phone with large type', small, large), ('a phone', usual, 1.0)]) {
      testWidgets('is as far across as a finger needs on $name, and no heading is taller for it', (tester) async {
        await bags(tester, size, type: type);
        final at = tester.getRect(pencil(2));
        expect(at.width, finger);
        // as tall as its heading between the lines over and under it, and no taller: a check shows as many
        // dishes as it did (space on a phone is dear)
        expect(at.height, moreOrLessEquals(slim, epsilon: 0.001));
        wholeToTouch(tester, pencil(2), at);
        // inside its heading, between the lines over and under it, in its middle
        final bar = tester.getRect(heading(2));
        expect(at.top, greaterThanOrEqualTo(bar.top + line - 0.001));
        expect(at.bottom, lessThanOrEqualTo(bar.bottom - line + 0.001));
        expect(at.center.dy, moreOrLessEquals(bar.center.dy, epsilon: 0.001));
        expect(at.right, lessThan(size.width));
        // a heading is as tall with a pencil as the one over the dishes in no bag, which has none; and with
        // type of the usual size that is the slim heading it always was (large type makes its words taller)
        expect(tester.getSize(heading(1)).height, moreOrLessEquals(bar.height, epsilon: 0.001));
        expect(tester.getSize(heading(0)).height, moreOrLessEquals(bar.height, epsilon: 0.001));
        if (type == 1.0) expect(bar.height, moreOrLessEquals(slim + 2 * line, epsilon: 0.001));
        expect(pencil(0), findsNothing);
        // a finger in the pencil's corner names the bag; one beside it picks the bag
        await tester.tapAt(at.bottomLeft + const Offset(1, -1));
        await tester.pumpAndSettle();
        expect(key('bag-name-field'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(key('picked-bag:2'), findsNothing);
        await tester.tapAt(at.centerLeft - const Offset(3, 0));
        await tester.pumpAndSettle();
        expect(key('bag-name-field'), findsNothing);
        expect(key('picked-bag:2'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('leaves a heading as tall when it goes: on an order that is closed', (tester) async {
      await bags(tester, usual, status: 'closed');
      expect(pencil(1), findsNothing);
      expect(tester.getSize(heading(1)).height, moreOrLessEquals(slim + 2 * line, epsilon: 0.001));
      await stop(tester);
    });
  });

  group('The cross on what was picked for a text', () {
    for (final (name, size, type) in [('a small phone with large type', small, large), ('a phone', usual, 1.0)]) {
      testWidgets('is as large as a finger needs on $name, and the picture under it still opens', (tester) async {
        await picked(tester, size, type: type);
        final strip = tester.getRect(key('text-picked'));
        expect(strip.height, 72); // as tall as it was: the conversation over it has lost nothing
        final first = pictureAt(tester, 0);
        final second = pictureAt(tester, 1);
        // each picture is as large as it was and where it was, 8 under the strip's top
        expect((first.size, first.left, first.top), (const Size(64, 64), 12.0, strip.top + 8));
        expect(second.size, const Size(64, 64));
        // (the file, third, begins past the edge of a small phone: the strip scrolls to it)
        for (final n in [0, 1, if (size == usual) 2]) {
          final cross = tester.getRect(key('text-picked-off:$n'));
          expect((cross.width, cross.height), (finger, finger), reason: 'the cross of $n');
          wholeToTouch(tester, key('text-picked-off:$n'), cross);
          expect(cross.top, greaterThanOrEqualTo(strip.top));
        }
        // the cross's room is the picture's corner and the gap beside and over it: it reaches neither the
        // middle of its own picture nor the picture after it
        final cross = tester.getRect(key('text-picked-off:0'));
        expect(cross.left - first.center.dx, greaterThanOrEqualTo(8));
        expect(cross.right, lessThanOrEqualTo(second.left));
        // and the sign is drawn where it was, in the picture's corner
        final sign = tester.getRect(find.descendant(of: key('text-picked:0'), matching: find.byIcon(Icons.close)));
        expect((sign.size, sign.center), (const Size(14, 14), first.topRight + const Offset(-14, 14)));
        // a finger just beside the cross's room, on the edge of the sign, is on the picture
        final opens = find.descendant(of: key('text-picked:0'), matching: find.byType(InkWell)).first;
        expect(lands(tester, opens, Offset(cross.left - 1, sign.center.dy)), isTrue);
        // a finger in the middle of a picture opens it large, and takes nothing off
        await tester.tapAt(first.center);
        await tester.pumpAndSettle();
        expect(key('text-picture-large'), findsOneWidget);
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(key('text-picture-large'), findsNothing);
        expect(key('text-picked:2'), findsOneWidget);
        // a finger in the far corner of the cross's room takes the picture off
        await tester.tapAt(cross.bottomRight - const Offset(1, 1));
        await tester.pumpAndSettle();
        expect(key('text-picked:2'), findsNothing);
        expect(key('text-picked:1'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('leaves a file its name\'s room, and the file after a picture stands 20 from it', (tester) async {
      await picked(tester, usual);
      final second = pictureAt(tester, 1);
      final tile = tester.getRect(find.descendant(of: key('text-picked:2'), matching: find.byType(DecoratedBox)).first);
      expect((tile.width, tile.height, tile.top), (188, 64, second.top));
      expect(tile.left - second.right, 20);
      expect(second.left - pictureAt(tester, 0).right, 20);
      // the name has what it had: the tile less its sign in front and the cross's own 28 at its end
      final words = find.ancestor(of: find.text('menu.pdf'), matching: find.byType(Column)).first;
      expect(tester.getSize(words).width, 188 - 10 - 20 - 8 - 28);
      // and the file's cross takes a finger all around its sign
      final cross = tester.getRect(key('text-picked-off:2'));
      final sign = tester.getRect(find.descendant(of: key('text-picked:2'), matching: find.byIcon(Icons.close)));
      expect(sign.center, tile.topRight + const Offset(-14, 14));
      expect(cross.center, sign.center);
      await stop(tester);
    });
  });

  group('A list that is picked from in the settings keeps inside its box:', () {
    testWidgets('the station a printer prints for, with stations of long names', (tester) async {
      await printers(
        tester,
        small,
        type: large,
        stations: [for (final (code, name) in longStations) station(code, name)],
        toGo: 'sushi',
      );
      await scrollTo(tester, key('printer-station-add:p1'));
      // (Test print, further down the card, spills in a test's wide letters and not in a device's: it is
      // not what is looked at here, so the list is measured itself)
      tester.takeException();
      spillsNothing(tester, key('printer-station-add:p1'));
      final card = tester.getRect(find.ancestor(of: key('printer-station-add:p1'), matching: find.byType(Card)).first);
      final list = tester.getRect(key('printer-station-add:p1'));
      expect(list.left, greaterThanOrEqualTo(card.left));
      expect(list.right, lessThanOrEqualTo(card.right - 16));
      wholeWords(tester, find.text('Add a station'));
      // and a name in the open list is one line, cut with dots
      await tester.tap(key('printer-station-add:p1'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(linesOf(tester, find.textContaining('Expediter').last), 1);
    });

    testWidgets('the station a printer prints for is no wider than its names where they fit', (tester) async {
      await printers(tester, usual, stations: [station('bar', 'Bar', dishes: 30)], toGo: 'bar');
      await scrollTo(tester, key('printer-station-add:p1'));
      // as wide as its longest name ("A new station…") and its arrow: it is not stretched across the card
      final list = tester.getRect(key('printer-station-add:p1'));
      final chip = tester.getRect(key('printer-station:p1:wok1'));
      // (in a test's wide letters it stands under the station, where it stood before it could be cut)
      expect(list.top, greaterThan(chip.bottom));
      expect(list.left, 32);
      expect(list.height, greaterThanOrEqualTo(finger)); // it was 24: half of what a finger needs
      expect(list.width, moreOrLessEquals(252.7, epsilon: 0.1));
      expect(list.width, lessThan(390 - 2 * 32));
      expect(tester.takeException(), isNull);
    });

    testWidgets('where a to-go order prints whole, with a station of a long name picked', (tester) async {
      await printers(
        tester,
        small,
        type: large,
        stations: [for (final (code, name) in longStations) station(code, name)],
        toGo: 'sushi',
      );
      await scrollTo(tester, key('takeout-station'));
      tester.takeException(); // (Test print, as above)
      spillsNothing(tester, key('takeout-station'));
      final box = tester.getRect(key('takeout-station'));
      final name = find.descendant(of: key('takeout-station'), matching: find.text(longStations.first.$2));
      expect(linesOf(tester, name.hitTestable()), 1);
      expect(tester.getRect(name.hitTestable()).right, lessThanOrEqualTo(box.right - 12));
      // the arrow stands at the end of the box, inside it
      final arrow = tester.getRect(find.descendant(of: key('takeout-station'), matching: find.byType(Icon)));
      expect(arrow.right, lessThanOrEqualTo(box.right));
      expect(arrow.right, greaterThan(box.right - 24));
    });

    testWidgets('how long until a hands-free screen signs out goes under its words on a small phone', (tester) async {
      await handsFree(tester, small, type: large);
      await tester.ensureVisible(key('hands-free-away'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final row = tester.getRect(key('hands-free-away-row'));
      final title = tester.getRect(find.text('Sign out when the camera has not seen the person for'));
      final list = tester.getRect(key('hands-free-away'));
      // the words have the row's width, less the sign in front: no word of them is broken in two
      expect(title.width, greaterThan(row.width - 100));
      // the list stands under them, as wide as they are, inside the row
      expect(list.top, greaterThanOrEqualTo(title.bottom));
      expect((list.left, list.right), (title.left, title.right));
      expect(list.bottom, lessThanOrEqualTo(row.bottom));
      expect(list.height, greaterThanOrEqualTo(finger));
      wholeWords(tester, find.text('10 minutes').hitTestable());
      // and it still picks
      await tester.tap(key('hands-free-away'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 minutes').last);
      await tester.pumpAndSettle();
      expect(find.text('5 minutes').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a usual phone too: beside them it left them ten short lines', (tester) async {
      await handsFree(tester, usual);
      final title = tester.getRect(find.text('Sign out when the camera has not seen the person for'));
      final row = tester.getRect(key('hands-free-away-row'));
      final list = tester.getRect(key('hands-free-away'));
      expect(list.top, greaterThanOrEqualTo(title.bottom));
      expect((list.left, list.right), (title.left, title.right));
      expect(list.bottom, lessThanOrEqualTo(row.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('and with large type where usual letters stand beside them', (tester) async {
      for (final (type, beside) in [(1.0, true), (large, false)]) {
        await handsFree(tester, const Size(560, 900), type: type);
        final title = tester.getRect(find.text('Sign out when the camera has not seen the person for'));
        expect(tester.getRect(key('hands-free-away')).left > title.right, beside, reason: 'letters of $type');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('and beside them on a tablet', (tester) async {
      await handsFree(tester, const Size(820, 1180));
      final title = tester.getRect(find.text('Sign out when the camera has not seen the person for'));
      final row = tester.getRect(key('hands-free-away-row'));
      final list = tester.getRect(key('hands-free-away'));
      expect(list.left, greaterThan(title.right));
      expect(list.center.dy, moreOrLessEquals(row.center.dy, epsilon: 1));
      expect(tester.takeException(), isNull);
    });
  });

  group('Runs, in the bar of the Deliveries screen,', () {
    testWidgets('is a sign on a phone, with its name, and the title has the room of its word', (tester) async {
      for (final (size, type) in [(small, large), (usual, 1.0)]) {
        final t = await deliveries(tester, size, type: type);
        final runs = find.descendant(of: find.byType(AppBar), matching: key('deliveries-runs'));
        expect(find.descendant(of: find.byType(AppBar), matching: find.text('Runs')), findsNothing);
        expect(tester.widget(runs), isA<IconButton>());
        expect(find.byTooltip('Runs'), findsOneWidget);
        expect(tester.getSize(runs).width, 48);
        // the title, and the line under it that says the hub is away, have all but the two signs (a test's
        // wide letters fill that on a small phone; the word left it 139)
        if (size == small) expect(tester.getSize(find.byType(BarTitle)).width, 320 - 16 - 2 * 48 - 4 - 16);
        expect(tester.takeException(), isNull);
        if (size == small) {
          await tester.tap(runs);
          await tester.pumpAndSettle();
          expect(find.byType(RunsScreen), findsOneWidget);
          expect(t.hub.requests.where((r) => r.contains('/runs')), isNotEmpty);
        }
        await stop(tester);
      }
    });

    testWidgets('keeps its word on a tablet', (tester) async {
      await deliveries(tester, const Size(820, 1180));
      final runs = find.descendant(of: find.byType(AppBar), matching: key('deliveries-runs'));
      expect(tester.widget(runs), isA<TextButton>());
      expect(find.descendant(of: runs, matching: find.text('Runs')), findsOneWidget);
      await stop(tester);
    });
  });

  group('The buttons of a box that asks why, or which', () {
    // (as wide as such a box is inside on a small phone: two buttons side by side)
    const inside = 240.0;

    Future<(Size, double)> grid(WidgetTester tester, double type, {String long = 'Left without paying'}) async {
      phone(tester, small, type: type);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: inside,
              child: ChoiceGrid(
                children: [
                  for (final name in [long, 'Other'])
                    ChoiceTile(
                      key: ValueKey(name),
                      groupLabel: 'Not paid',
                      name: name,
                      available: true,
                      selected: false,
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      final size = tester.getSize(key(long));
      expect(tester.getSize(key('Other')), size); // every button of a box is the same size
      return (size, tester.getSize(find.text(long)).height);
    }

    testWidgets('are as wide as the menu\'s own tiles and as tall as their words with the usual type', (tester) async {
      final (:columns, :width, height: _) = ChoiceTile.grid(inside);
      expect(columns, 2);
      // (a shorter name than the one below: a test's letters are twice as wide as a device's, and a name too long for
      // two lines is drawn smaller)
      final (size, words) = await grid(tester, 1, long: 'Left unpaid');
      expect(size, Size(width, 78));
      expect(words, closeTo(2 * 14 * 1.15, 0.5)); // two lines
    });

    testWidgets('hold two lines of a name with large type: "Left without paying" does not say "Left"', (tester) async {
      final (size, words) = await grid(tester, large);
      expect(size, const Size(inside, 78 * large)); // one to a row: side by side the longest word would be cut
      expect(words, closeTo(2 * 14 * 1.15 * large, 0.5));
    });
  });

  group('What the audit named and holds on a small phone with large type:', () {
    testWidgets('the days of the reservation book are whole chips in their strip', (tester) async {
      final t = await terminal(tester);
      phone(tester, small, type: large);
      t.hub
        ..clockNow = five
        ..bookings = week();
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => five),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final strip = tester.getRect(key('book-days'));
      final chip = find.byType(ChoiceChip).first;
      final words = find.descendant(of: chip, matching: find.byType(RichText));
      wholeWords(tester, words);
      // the chip's own frame, drawn around its words, is inside the strip with room over and under it
      final frame = tester.getRect(find.descendant(of: chip, matching: find.byType(Ink)).first);
      expect(frame.top, greaterThanOrEqualTo(strip.top + 6));
      expect(frame.bottom, lessThanOrEqualTo(strip.bottom - 6));
      expect(frame.height, greaterThanOrEqualTo(tester.getSize(words).height + 8));
      await stop(tester);
    });

    testWidgets('the rooms over the floor are whole chips in their bar', (tester) async {
      final t = await terminal(tester);
      t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
      t.hub
        ..clockNow = seven
        ..floor = floorThatMoves()
        ..parties = []
        ..bookings = [];
      phone(tester, small, type: large);
      await pumpOrdersOn(tester, t, theme: PosTheme.light());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Floor map'), warnIfMissed: false);
      await tester.pumpAndSettle();
      final chip = find.widgetWithText(ChoiceChip, 'Whole floor');
      final words = find.descendant(of: chip, matching: find.byType(RichText));
      wholeWords(tester, words);
      final frame = tester.getRect(find.descendant(of: chip, matching: find.byType(Ink)).first);
      final bar = tester.getRect(find.ancestor(of: chip, matching: find.byType(Container)).last);
      expect(bar.height, 54);
      expect(frame.top, greaterThanOrEqualTo(bar.top + 8));
      expect(frame.bottom, lessThanOrEqualTo(bar.bottom - 8));
      expect(frame.height, greaterThanOrEqualTo(tester.getSize(words).height + 8));
      await stop(tester);
    });

    testWidgets('how many a party is stands whole in its square on the waitlist', (tester) async {
      final t = await terminal(tester);
      phone(tester, small, type: large);
      t.hub
        ..clockNow = seven
        ..parties = three(seven);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => seven),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // (one figure: a test's letters are squares, and two of them are wider than the square that holds
      // "12" and "100" in a device's letters. docs/how-much-fits.md, "What holds as it is", has those)
      final six = find.text('6');
      wholeWords(tester, six);
      expect(tester.getSize(six).height, lessThanOrEqualTo(40));
      await stop(tester);
    });
  });
}
