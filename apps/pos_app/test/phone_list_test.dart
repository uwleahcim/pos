import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/phone_list.dart';
import 'package:pos_app/reservations.dart';
import 'package:pos_app/screens/booking_dialog.dart';
import 'package:pos_app/screens/guest_number_dialog.dart';
import 'package:pos_app/screens/one_line.dart';
import 'package:pos_app/screens/party_dialog.dart';
import 'package:pos_app/screens/phone_box.dart';
import 'package:pos_app/screens/tap_focus.dart';
import 'package:pos_app/screens/text_arrows.dart';
import 'package:pos_app/screens/theme.dart';

import 'customers_test.dart' show linda, openForm, text;
import 'details.dart';
import 'hub.dart';
import 'texts_test.dart' show pumpTexts;
import 'waitlist_test.dart' show key, tapKey;

/// A list of numbers while a guest's phone number is typed (Mike, 2026-12-05; docs/customers.md, "A list
/// of numbers while typing"): under every box a guest's number is typed in, the numbers the restaurant
/// knows that the digits could become, each with the guest's name. A tap on a line puts the number in the
/// box whole and the name in the name box; a number typed to its end fills the name the same way; a name
/// somebody typed is left alone. What is listed and in which order is the hub's
/// (backend/tests/orders/test_phone_list.py); these tests are about the box and the forms it is on.

const lindaNumber = '7815550142';

/// Digits typed in a phone box, and the pause after which the hub is asked.
Future<void> type(WidgetTester tester, String digits, {String box = 'phone'}) async {
  await tester.enterText(key(box), digits);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

/// The lines of the list under the box as they read, the top one first. Empty when there is no list.
List<String> lines(WidgetTester tester) => [
  for (final line in tester.widgetList<Text>(find.descendant(of: key('phone-list'), matching: find.bySubtype<Text>())))
    if (line.textSpan != null) line.textSpan!.toPlainText().replaceAll(' ', ' '),
];

/// The little picture before a line.
IconData? pictured(WidgetTester tester, int line) =>
    tester.widget<Icon>(find.descendant(of: key('phone-match:$line'), matching: find.byType(Icon))).icon;

/// Whether the keyboard is in the box.
bool inBox(WidgetTester tester, String box) => tester.widget<TextField>(key(box)).focusNode!.hasPrimaryFocus;

Future<void> press(WidgetTester tester, LogicalKeyboardKey pressed) async {
  await tester.sendKeyEvent(pressed);
  await tester.pumpAndSettle();
}

/// A phone box by itself over a hub, with another box over it to leave it for and one under it for its
/// list to lie on, and what it told the form around it.
class Box {
  Box(this.t);

  final Terminal t;
  final controller = TextEditingController();
  final changed = <String>[];
  final picked = <PhoneMatch>[];
  final known = <PhoneMatch>[];
  int done = 0;

  /// The digits the hub was asked about, in the order it was asked.
  List<String> get asked => [for (final ask in t.hub.numberAsks) ask['typed'] as String];
}

Future<Box> pumpBox(
  WidgetTester tester, {
  bool listed = true,
  bool keys = false,
  String text = '',
  ThemeData? theme,
  Size? size,
  double? type,
}) async {
  final t = await terminal(tester);
  if (size != null) tester.view.physicalSize = size; // after the terminal, which sets its own
  if (type != null) {
    tester.platformDispatcher.textScaleFactorTestValue = type;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  t.hub.numbers = listed ? Hub.guestNumbers : null;
  final box = Box(t)..controller.text = text;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      // the rules of the keyboard's focus that sit around the whole app (main.dart)
      builder: keys ? (context, child) => TapTakesFocus(child: ArrowsLeaveTextBoxes(child: child!)) : null,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // over the number, where its list does not lie on it
              const TextField(key: ValueKey('other')),
              const SizedBox(height: 8),
              PhoneBox(
                fieldKey: const ValueKey('phone'),
                controller: box.controller,
                source: t.api.matchNumbers,
                decoration: const InputDecoration(labelText: 'Phone'),
                onChanged: box.changed.add,
                onSubmitted: (_) => box.done++,
                onPicked: box.picked.add,
                onKnown: box.known.add,
              ),
              const TextField(key: ValueKey('under')),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return box;
}

/// One of the forms with a phone box, by itself over a hub that knows [Hub.guestNumbers].
Future<Terminal> pumpForm(WidgetTester tester, Widget Function(Terminal t) form, {Size? size}) async {
  final t = await terminal(tester);
  if (size != null) tester.view.physicalSize = size;
  t.hub.numbers = Hub.guestNumbers;
  await tester.pumpWidget(const SizedBox()); // a form a test had up before is gone, with what was typed in it
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: form(t))));
  await tester.pumpAndSettle();
  return t;
}

/// The list of checks over a hub that knows [Hub.guestNumbers], and Linda's card at her number.
Future<Terminal> pumpToGo(WidgetTester tester, {Size? size}) async {
  final t = await terminal(tester);
  if (size != null) tester.view.physicalSize = size;
  t.hub
    ..numbers = Hub.guestNumbers
    ..customers[lindaNumber] = {...linda(), 'phone': lindaNumber};
  await pumpOrdersOn(tester, t);
  return t;
}

/// The numbers the hub was asked for the customer of (`GET /customers/lookup`), in the order it was asked.
List<String> lookedUp(Hub hub) => [
  for (final asked in hub.requests)
    if (asked.startsWith('GET /customers/lookup?phone=')) asked.split('=').last,
];

void main() {
  group('what the hub says', () {
    test('a line: the number by its digits, the name on one line, and how the number reads', () {
      final linda = PhoneMatch.of(const {'phone': '+1 (781) 555-0142', 'name': '  Linda   Chen '})!;
      expect((linda.phone, linda.name, linda.number), (lindaNumber, 'Linda Chen', '781 555 0142'));
      // a number the hub knows no name for, and one that is not ten digits long: as it is
      final bare = PhoneMatch.of(const {'phone': '5550199'})!;
      expect((bare.phone, bare.name, bare.number), ('5550199', '', '5550199'));
      expect(PhoneMatch.of(const {'phone': '7815550199', 'name': 7})?.name, '');
      // and what is no line is none
      expect(PhoneMatch.of(const {'name': 'Nobody'}), isNull);
      expect(PhoneMatch.of(const {'phone': ' - '}), isNull);
      expect(PhoneMatch.of('7815550142'), isNull);
    });

    test('a list: its lines in the hub\'s order, and nothing for what is no list', () {
      final list = PhoneMatches.fromJson(const {
        'typed': '781555',
        'matches': [
          {'phone': '7815550142', 'name': 'Linda Chen'},
          'junk',
          {'phone': '7815550187', 'name': 'Wei Zhang'},
        ],
      });
      expect(list.typed, '781555');
      expect([for (final one in list.matches) one.name], ['Linda Chen', 'Wei Zhang']);
      expect(PhoneMatches.fromJson(const {'matches': 'none'}).matches, isEmpty);
      expect(PhoneMatches.fromJson(const {}).matches, isEmpty);
    });

    test('a number that stands whole in the box is found, however it was typed', () {
      const list = PhoneMatches(
        matches: [
          PhoneMatch(phone: lindaNumber, name: 'Linda Chen'),
          PhoneMatch(phone: '78155501420', name: 'Longer'),
        ],
      );
      expect(list.whole('(781) 555-0142')?.name, 'Linda Chen');
      expect(list.whole('+1 781 555 0142')?.name, 'Linda Chen');
      expect(list.whole('781 555 014'), isNull);
      // two lines are a list worth showing; one line that only repeats the box is not
      expect(list.under('781 555 0142'), hasLength(2));
      const alone = PhoneMatches(
        matches: [PhoneMatch(phone: lindaNumber, name: 'Linda Chen')],
      );
      expect(alone.under('781-555-0142'), isEmpty);
      expect(alone.under('781-555-01'), hasLength(1));
    });

    testWidgets('the hub is asked with the digits alone, and not for fewer than three', (tester) async {
      final t = await terminal(tester);
      t.hub.numbers = Hub.guestNumbers;
      t.api.signedInToken = 'amy-is-signed-in';
      expect(await tester.runAsync(() => t.api.matchNumbers('78')), isNull);
      expect(await tester.runAsync(() => t.api.matchNumbers('(7) 8')), isNull);
      expect(t.hub.numberAsks, isEmpty);
      final list = (await tester.runAsync(() => t.api.matchNumbers('(781) 555-01')))!;
      expect(t.hub.numberAsks, [
        {'typed': '78155501'},
      ]);
      expect(
        [for (final one in list.matches) (one.number, one.name)],
        [
          ('781 555 0142', 'Linda Chen'),
          ('781 555 0187', 'Wei Zhang'),
          ('781 555 0199', ''),
          ('781 555 0110', 'Dana Whitfield'),
        ],
      );
      // the hub answers it only to somebody signed in: the call says who is
      expect(t.hub.numberAuths, ['Bearer amy-is-signed-in']);
    });

    testWidgets('a hub older than the list is asked once and then left alone; no hub is no list', (tester) async {
      final t = await terminal(tester);
      expect(await tester.runAsync(() => t.api.matchNumbers('781555')), isNull); // 405: it has no such call
      t.hub.numbers = Hub.guestNumbers; // (a hub would not learn it this fast: the app does not ask to see)
      expect(await tester.runAsync(() => t.api.matchNumbers('781555')), isNull);
      expect(t.hub.numberAsks, isEmpty);

      final other = await terminal(tester);
      other.hub
        ..numbers = Hub.guestNumbers
        ..numbersDown = true;
      expect(await tester.runAsync(() => other.api.matchNumbers('781555')), isNull);
      other.hub.numbersDown = false; // nothing answered: that is no word about the hub, and it is asked again
      expect((await tester.runAsync(() => other.api.matchNumbers('781555')))!.matches, isNotEmpty);
    });
  });

  group('the box', () {
    testWidgets('three digits bring the numbers they could become, each with its name', (tester) async {
      final box = await pumpBox(tester);
      await type(tester, '78');
      expect(key('phone-list'), findsNothing);
      expect(box.asked, isEmpty); // two digits could be anybody's
      await type(tester, '781');
      expect(box.asked, ['781']);
      expect(lines(tester), [
        '781 555 0142  Linda Chen',
        '781 555 0187  Wei Zhang',
        '781 555 0199',
        '781 555 9321  Rosa Alvarez',
        '781 555 0110  Dana Whitfield',
      ]);
      // a guest is a person, a number nobody is named for is a number
      expect((pictured(tester, 0), pictured(tester, 2)), (Icons.person_outline, Icons.phone_outlined));
      // more digits, fewer lines; and the digits after an area code find the number too
      await type(tester, '781 555 93');
      expect(lines(tester), ['781 555 9321  Rosa Alvarez']);
      await type(tester, '555-0142');
      expect(lines(tester), ['781 555 0142  Linda Chen', '617 555 0142  Sam Okafor']);
      // digits nobody has: no list
      await type(tester, '781 444');
      expect(key('phone-list'), findsNothing);
      expect(box.changed, ['78', '781', '781 555 93', '555-0142', '781 444']);
    });

    testWidgets('the hub is asked once the typing pauses, and an answer for other digits is dropped', (tester) async {
      final box = await pumpBox(tester);
      await tester.enterText(key('phone'), '781');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(key('phone'), '7815');
      await tester.pump(const Duration(milliseconds: 200));
      expect(box.asked, isEmpty); // still typing
      await tester.pump(const Duration(milliseconds: 100));
      expect(box.asked, ['7815']);
      await tester.pumpAndSettle();
      expect(lines(tester), hasLength(5));

      // the hub is slow, and the number is typed on meanwhile: its late answer is not listed
      box.t.hub.numberWaits = Completer<void>();
      await type(tester, '781 555 93');
      await tester.enterText(key('phone'), '617');
      box.t.hub.numberWaits!.complete();
      box.t.hub.numberWaits = null;
      await tester.pump();
      expect(lines(tester), hasLength(5), reason: 'the list for 7815 stands until the one for 617 comes');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(lines(tester), ['617 555 0142  Sam Okafor']);
    });

    testWidgets('the list lies over what is under the box and moves nothing', (tester) async {
      await pumpBox(tester);
      final before = (tester.getRect(key('other')), tester.getRect(key('phone')), tester.getRect(key('under')));
      await type(tester, '781');
      expect((tester.getRect(key('other')), tester.getRect(key('phone')), tester.getRect(key('under'))), before);
      final list = tester.getRect(key('phone-list')), field = tester.getRect(key('phone'));
      expect(list.top, greaterThanOrEqualTo(field.bottom));
      expect(list.overlaps(tester.getRect(key('under'))), isTrue);
      expect((list.left, list.width), (field.left, field.width)); // as wide as its box, where that is wide enough
      // it is the card the list of addresses is, line for line
      final card = tester.widget<Material>(key('phone-list'));
      expect(card.elevation, 6);
      expect(tester.getSize(key('phone-match:0')).height, 40);
    });

    testWidgets('a tap on a line puts the number in the box, whole, and says who it is', (tester) async {
      final box = await pumpBox(tester);
      await type(tester, '555 01');
      await tapKey(tester, 'phone-match:1');
      expect(box.controller.text, '781 555 0187');
      expect(box.controller.selection, const TextSelection.collapsed(offset: 12));
      expect(box.picked, [const PhoneMatch(phone: '7815550187', name: 'Wei Zhang')]);
      expect(box.changed.last, '781 555 0187');
      expect(key('phone-list'), findsNothing);
      expect(inBox(tester, 'phone'), isTrue, reason: 'the keyboard stays where the number is');
      // the form was told by the tap: leaving the box does not ask the hub who it is again
      final asked = box.asked.length;
      await tester.tap(key('other'));
      await tester.pumpAndSettle();
      expect(box.asked, hasLength(asked));
      expect(box.known, isEmpty);
    });

    testWidgets('a number typed to its end is said to the form once, and has no list', (tester) async {
      final box = await pumpBox(tester);
      await type(tester, '(781) 555-0142');
      expect(key('phone-list'), findsNothing); // the one line would only repeat the box
      expect(box.known, [const PhoneMatch(phone: lindaNumber, name: 'Linda Chen')]);
      await tester.tap(key('other'));
      await tester.pumpAndSettle();
      expect(box.known, hasLength(1));
      // a number nobody has is nobody
      await type(tester, '781 555 0000');
      expect(box.known, hasLength(1));
      // and back at hers, typed another way, it is said again: the form may have changed since
      await type(tester, '781.555.0142');
      expect(box.known, hasLength(2));
    });

    testWidgets('a number typed to its end and left at once is still said to the form', (tester) async {
      final box = await pumpBox(tester);
      await tester.tap(key('phone'));
      await tester.enterText(key('phone'), '781 555 0187');
      await tester.tap(key('other')); // before the pause ran out
      await tester.pumpAndSettle();
      expect(key('phone-list'), findsNothing);
      expect(box.known, [const PhoneMatch(phone: '7815550187', name: 'Wei Zhang')]);
      // half a number left like that is nothing to ask about
      await tester.tap(key('phone'));
      await tester.enterText(key('phone'), '781 55');
      final asked = box.asked.length;
      await tester.tap(key('other'));
      await tester.pumpAndSettle();
      expect(box.asked, hasLength(asked));
    });

    testWidgets('the list goes when the box is left, and when something else is touched', (tester) async {
      await pumpBox(tester);
      await tester.tap(key('phone'));
      await type(tester, '781');
      expect(key('phone-list'), findsOneWidget);
      await tester.tap(key('other'));
      await tester.pumpAndSettle();
      expect(key('phone-list'), findsNothing);
      // a number the form put in the box is not asked about: nobody typed
      final box = await pumpBox(tester, text: '781 555');
      await tester.pump(const Duration(seconds: 1));
      expect(box.asked, isEmpty);
    });

    testWidgets('with a keyboard: the arrow goes into the list, Enter takes the line, Escape closes it', (
      tester,
    ) async {
      final box = await pumpBox(tester, keys: true);
      await tester.tap(key('phone'));
      await type(tester, '781555');
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(inBox(tester, 'phone'), isFalse);
      await press(tester, LogicalKeyboardKey.enter);
      expect(box.controller.text, '781 555 0187');
      expect(inBox(tester, 'phone'), isTrue);
      // Escape puts a list away and leaves the box as it was typed
      await type(tester, '781555');
      expect(key('phone-list'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(key('phone-list'), findsNothing);
      expect((box.controller.text, inBox(tester, 'phone')), ('781555', true));
      // and Enter in the box says the number is done as it is typed
      await type(tester, '781');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect((box.done, box.controller.text), (1, '781'));
      expect(key('phone-list'), findsNothing);
    });

    testWidgets('a hub older than the list, or none answering: the box is a box', (tester) async {
      final box = await pumpBox(tester, listed: false);
      await type(tester, '781 555');
      await type(tester, '781 555 0142');
      expect(key('phone-list'), findsNothing);
      expect(box.known, isEmpty);
      expect(box.controller.text, '781 555 0142');
      expect(tester.takeException(), isNull);
    });

    for (final (name, theme) in [('light', PosTheme.light()), ('dark', PosTheme.dark())]) {
      testWidgets('on a small phone with large type, in the $name theme, the list stays on the screen', (tester) async {
        await pumpBox(tester, theme: theme, size: const Size(320, 568), type: 2);
        await type(tester, '781');
        expect(tester.takeException(), isNull);
        final list = tester.getRect(key('phone-list'));
        expect(list.left, greaterThanOrEqualTo(0));
        expect(list.right, lessThanOrEqualTo(320));
        // a number is never broken over two lines: the name goes under it
        expect(lines(tester).first, '781 555 0142  Linda Chen');
        final card = tester.widget<Material>(key('phone-list'));
        expect(card.color, theme.colorScheme.surfaceContainerLow);
      });
    }
  });

  group('on a to-go order', () {
    testWidgets('a tap on a line fills the number and the name, and the customer is looked up at once', (tester) async {
      final t = await pumpToGo(tester);
      await openForm(tester);
      final under = tester.getRect(key('order-details-more'));
      await type(tester, '781 555', box: 'takeout-phone');
      expect(lines(tester).first, '781 555 0142  Linda Chen');
      expect(tester.getRect(key('order-details-more')), under, reason: 'the list lies over the details');
      expect(lookedUp(t.hub), isEmpty); // half a number is nobody yet
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'takeout-phone'), '781 555 0142');
      expect(text(tester, 'takeout-name'), 'Linda Chen');
      expect(key('phone-list'), findsNothing);
      expect(lookedUp(t.hub), [lindaNumber]); // with no wait for a pause in the typing
      expect(find.byKey(const ValueKey('customer-card')), findsOneWidget);
      // the order is kept for her when it is left
      await leaveOrder(tester);
      final data = (t.hub.sent.first.$2['data'] as Map).cast<String, dynamic>();
      expect((data['phone'], data['customer_name']), ('781 555 0142', 'Linda Chen'));
      await stop(tester);
    });

    testWidgets('a name somebody typed stays when a line is tapped', (tester) async {
      final t = await pumpToGo(tester);
      await openForm(tester);
      await tester.enterText(key('takeout-name'), 'Mrs Chen');
      await type(tester, '781 555 01', box: 'takeout-phone');
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'takeout-phone'), '781 555 0142');
      expect(text(tester, 'takeout-name'), 'Mrs Chen'); // she said so herself, just now
      expect(lookedUp(t.hub).last, lindaNumber); // her card is under the arrow all the same
      expect(find.byKey(const ValueKey('customer-card')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a number typed to its end fills the name as before, and shows no list', (tester) async {
      final t = await pumpToGo(tester);
      await openForm(tester);
      await tester.enterText(key('takeout-phone'), '781 555 0142');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(key('phone-list'), findsNothing);
      expect(text(tester, 'takeout-name'), 'Linda Chen');
      expect(lookedUp(t.hub).toSet(), {lindaNumber});
      expect(t.hub.numberAsks, [
        {'typed': '7815550142'},
      ]);
      await stop(tester);
    });

    testWidgets('on a phone the list is wider than its box, stays on the screen, and moves nothing', (tester) async {
      await pumpToGo(tester, size: const Size(390, 844));
      await tester.tap(find.text('To go'));
      await tester.pumpAndSettle();
      await tester.tap(key('takeout-phone-line')); // the slim line becomes the boxes
      await tester.pumpAndSettle();
      final field = tester.getRect(key('takeout-phone'));
      final line = tester.getRect(key('order-details'));
      await type(tester, '781', box: 'takeout-phone');
      expect(tester.takeException(), isNull);
      expect((tester.getRect(key('takeout-phone')), tester.getRect(key('order-details'))), (field, line));
      final list = tester.getRect(key('phone-list'));
      expect(list.width, PhoneBox.listWidth);
      expect(list.width, greaterThan(field.width));
      expect(list.right, lessThanOrEqualTo(390 - 8));
      expect(list.top, greaterThanOrEqualTo(field.bottom));
      // a tap on a line is not a tap away from the boxes: they stay boxes, with the number in
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'takeout-phone'), '781 555 0142');
      expect(text(tester, 'takeout-name'), 'Linda Chen');
      await stop(tester);
    });
  });

  group('on the other forms', () {
    testWidgets("a walk-in's number: a tap on a line fills both boxes, and a typed name stays", (tester) async {
      Widget form(Terminal t, {String name = ''}) =>
          GuestNumberDialog(name: name, lookup: t.api.customer, numbers: t.api.matchNumbers);
      await pumpForm(tester, form);
      final save = tester.getRect(key('guest-number-save')), name = tester.getRect(key('guest-number-name'));
      await type(tester, '555 93', box: 'guest-number-phone');
      expect(lines(tester), ['781 555 9321  Rosa Alvarez']);
      expect((tester.getRect(key('guest-number-save')), tester.getRect(key('guest-number-name'))), (save, name));
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'guest-number-phone'), '781 555 9321');
      expect(text(tester, 'guest-number-name'), 'Rosa Alvarez');
      expect(tester.widget<FilledButton>(key('guest-number-save')).onPressed, isNotNull);

      await pumpForm(tester, (t) => form(t, name: 'Rosie'));
      await type(tester, '555 93', box: 'guest-number-phone');
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'guest-number-name'), 'Rosie');
    });

    testWidgets('the waitlist: the name of the guest at the number goes into an empty name box', (tester) async {
      Widget form(Terminal t) => PartyDialog(api: t.api, staffId: 's4');
      await pumpForm(tester, form);
      expect(tester.widget<FilledButton>(key('party-save')).onPressed, isNull); // nobody is named yet
      final note = tester.getRect(key('party-note'));
      await type(tester, '781 555 01', box: 'party-phone');
      expect(lines(tester), hasLength(4));
      expect(tester.getRect(key('party-note')), note, reason: 'the list lies over the note');
      await tapKey(tester, 'phone-match:1');
      expect(text(tester, 'party-phone'), '781 555 0187');
      expect(text(tester, 'party-name'), 'Wei Zhang');
      expect(tester.widget<FilledButton>(key('party-save')).onPressed, isNotNull);
      // the number becomes somebody else's: the name the form put there goes with it
      await type(tester, '781 555 9321', box: 'party-phone');
      expect(key('phone-list'), findsNothing);
      expect(text(tester, 'party-name'), 'Rosa Alvarez');

      // a name the host typed is the name the party is called by, whoever the number is
      await pumpForm(tester, form);
      await tester.enterText(key('party-name'), 'Chen, the tall one');
      await type(tester, '781 555 0142', box: 'party-phone');
      expect(text(tester, 'party-name'), 'Chen, the tall one');
      await type(tester, '555 93', box: 'party-phone');
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'party-name'), 'Chen, the tall one');
      expect(text(tester, 'party-phone'), '781 555 9321');
    });

    testWidgets('a reservation: typed to its end or tapped, the number names an empty name box', (tester) async {
      Widget form(Terminal t) => BookingDialog(api: t.api, staffId: 's4', book: const Book());
      await pumpForm(tester, form);
      await type(tester, '6175550142', box: 'booking-phone');
      expect(text(tester, 'booking-name'), 'Sam Okafor');
      // a number with no name names nobody, and the name of the number before is not kept for it
      await type(tester, '781 555 019', box: 'booking-phone');
      expect(lines(tester), ['781 555 0199']);
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'booking-phone'), '781 555 0199');
      expect(text(tester, 'booking-name'), 'Sam Okafor');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new text: the number tapped opens with the guest\'s name', (tester) async {
      final (t, _) = await pumpTexts(tester);
      t.hub.numbers = Hub.guestNumbers;
      await tapKey(tester, 'text-new');
      final name = tester.getRect(key('text-new-name'));
      await type(tester, '781 555 93', box: 'text-new-number');
      expect(lines(tester), ['781 555 9321  Rosa Alvarez']);
      expect(tester.getRect(key('text-new-name')), name);
      await tapKey(tester, 'phone-match:0');
      expect(text(tester, 'text-new-number'), '781 555 9321');
      expect(text(tester, 'text-new-name'), 'Rosa Alvarez');
      await tapKey(tester, 'text-new-open');
      expect(tester.widget<OneLine>(key('text-thread-title')).words, 'Rosa Alvarez');
      await stop(tester);
    });
  });
}
