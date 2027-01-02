import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/check_history.dart';
import 'package:pos_app/clock.dart' show clockTime;
import 'package:pos_app/shipday.dart';

import 'check_history_test.dart' show step;
import 'coursing_test.dart' show pumpLocation;
import 'drivers_test.dart' show bag;
import 'hub.dart';
import 'location_rows.dart';
import 'shipday_test.dart' show at, evening, pumpShipday, richOf, tapKey, textOf;

/// A delivery taken at the POS, sent to Shipday (docs/shipday.md, "Sending a POS delivery to Shipday"; the
/// owner, 2026-11-28: "By a tap on the delivery"): on the Deliveries screen a check that is not in Shipday
/// has Send to Shipday on its card, which asks first and says what Shipday is sent. Nothing goes by itself.
/// The hub does the sending (backend/tests/shipday/test_api.py, test_send.py); these tests are about what
/// the screens show and say: the card, the question, what came of it, the check's history, and the
/// restaurant's name and address under Location. Every Shipday here is the test hub's own picture: nothing
/// in these tests goes anywhere near Shipday.

const tall = Size(390, 3200);

/// The evening of the other tests, on a hub that sends: two phone orders are on the POS and not in Shipday,
/// Raj Patel's with money to collect and Mei Wong's paid and wanted for 7:15 PM.
Map<String, dynamic> sending({List<Map<String, dynamic>>? unsent, Map<String, String>? pickup}) => {
  ...evening(),
  'can': Hub.shipdayCanSend,
  'unsent':
      unsent ??
      [
        Hub.shipdayUnsent('o-14', 14),
        Hub.shipdayUnsent(
          'o-15',
          15,
          name: 'Mei Wong',
          address: '9 Mill Rd, Winchester, MA 01890',
          phone: '7815550177',
          promisedMs: at(19, 15),
          total: '18.40',
          due: '0.00',
          items: 1,
        ),
      ],
  'pickup': pickup ?? Hub.shipdayPickupUsual,
};

/// The checks [picture] lists as not in Shipday, as the POS has them: open deliveries, packed and waiting.
List<Map<String, dynamic>> checksOf(Map<String, dynamic> picture) => [
  for (final row in (picture['unsent'] as List).cast<Map<String, dynamic>>())
    bag(
      row['order_id'] as String,
      row['order_no'] as int? ?? 0,
      name: row['name'] as String,
      address: row['address'] as String,
      due: row['due'] as String,
    ),
];

/// The Deliveries screen on a hub that answers [picture] and has the checks it lists as not in Shipday.
Future<Terminal> pumpSending(
  WidgetTester tester, {
  Map<String, dynamic>? picture,
  Size size = tall,
  double textScale = 1,
  String? staffId = 's3',
  List<String>? opened,
}) => pumpShipday(
  tester,
  picture: picture ?? sending(),
  size: size,
  textScale: textScale,
  staffId: staffId,
  opened: opened,
  orders: checksOf(picture ?? sending()),
);

String said(WidgetTester tester) => textOf(tester, 'shipday-said-words');

Finder key(String value) => find.byKey(ValueKey(value));

void main() {
  group('a delivery taken at the POS, as the hub lists it', () {
    test('the hub says whether it sends, what is not in Shipday yet, and where the drivers pick up', () {
      final board = ShipdayBoard.fromJson(sending());
      expect(board.sends, isTrue);
      expect([for (final each in board.unsent) each.orderId], ['o-14', 'o-15']);
      expect(board.pickup!.words, 'China Sky, 12 Main Street, Winchester, MA 01890');
      expect((board.pickup!.known, board.pickup!.lacks), (true, null));
      // a hub from before it says none of it
      final older = ShipdayBoard.fromJson(evening());
      expect((older.sends, older.unsent.length, older.pickup), (false, 0, null));
      expect(const ShipdayPickup(name: 'China Sky').lacks, "the restaurant's address");
      expect(const ShipdayPickup(address: '12 Main Street').lacks, "the restaurant's name");
      expect(const ShipdayPickup().lacks, "the restaurant's name and address");
    });

    test('one in words: whose it is, what the driver takes at the door, and what it lacks', () {
      final [raj, mei] = ShipdayBoard.fromJson(sending()).unsent;
      expect((raj.title, raj.named, raj.canBeSent, raj.lacks), ('Raj Patel', 'Check #14', true, null));
      expect(raj.facts, '781 555 0102 · collect \$42.75 · 3 dishes');
      expect(raj.moneyTold, 'that the driver collects \$42.75');
      expect(mei.facts, '781 555 0177 · \$18.40 paid · wanted for ${clockTime(at(19, 15))} · 1 dish');
      expect(mei.moneyTold, 'that it is paid');
      // part of it is paid
      final part = ShipdayUnsent.fromJson(Hub.shipdayUnsent('o-16', 16, due: '12.00'))!;
      expect(
        (part.money, part.moneyTold),
        ('collect \$12.00 of \$42.75', 'that the driver collects \$12.00 of \$42.75'),
      );
      // no name: the check's number; no number yet either
      expect(ShipdayUnsent.fromJson(Hub.shipdayUnsent('o-17', 17, name: ' '))!.title, 'Check #17');
      expect(ShipdayUnsent.fromJson(Hub.shipdayUnsent('o-18', null, name: ''))!.title, 'Its check');
      final noPhone = ShipdayUnsent.fromJson(Hub.shipdayUnsent('o-19', 19, phone: '', why: 'no_phone'))!;
      expect(noPhone.canBeSent, isFalse);
      expect(noPhone.lacks, "Shipday needs the customer's phone number with its area code. Add it on the check.");
      expect(noPhone.facts, 'collect \$42.75 · 3 dishes');
      expect(ShipdayUnsent.fromJson(Hub.shipdayUnsent('o-20', 20, why: 'something new'))!.canBeSent, isFalse);
      expect(ShipdayUnsent.fromJson({'order_no': 3}), isNull, reason: 'a row without a check is no row');
    });

    test('what came of sending one, in words', () {
      String words(Map<String, dynamic> answer) => ShipdaySent.fromJson({'number': '14-K7QD', ...answer}).words;
      expect(
        words({'done': true, 'sent': true, 'shown': true}),
        'Sent to Shipday as no. 14-K7QD. It needs a driver now.',
      );
      expect(
        words({'done': true, 'sent': true, 'shown': false}),
        'Shipday took it as no. 14-K7QD. Its list does not show it yet.',
      );
      expect(
        words({'done': true, 'shown': true, 'reason': 'already'}),
        'It is in Shipday already as no. 14-K7QD. Nothing was sent again.',
      );
      // the hub sent nothing
      expect(words({'reason': 'left'}), 'It has left with a driver already. Nothing was sent.');
      expect(words({'reason': 'closed'}), 'That check is closed. Nothing was sent.');
      expect(words({'reason': 'listed'}), 'Shipday has a delivery for this check already. Nothing was sent.');
      expect(words({'reason': 'standby'}), 'This hub is standing by and sends nothing to Shipday. Nothing was sent.');
      expect(words({'reason': 'no_pickup'}), contains('A manager types them under Location, Shipday pickup.'));
      expect(
        words({'reason': 'unsure_sent'}),
        'It was sent a moment ago and Shipday did not answer. If Shipday made it, it shows up here by itself. It can '
        'be sent again in a few minutes.',
      );
      expect(words({'reason': 'unreachable'}), contains('Nothing was sent.'));
      // Shipday was asked, and would not
      expect(
        words({'sent': true, 'reason': 'rejected', 'told': 'Invalid customer address'}),
        'Shipday would not take it: "Invalid customer address" Nothing was made in Shipday.',
      );
      expect(words({'sent': true, 'reason': 'rejected'}), 'Shipday would not take it. Nothing was made in Shipday.');
      // or never answered: it may be there all the same
      expect(
        words({'sent': true, 'reason': 'slow', 'said': 'Shipday did not answer in time'}),
        'Shipday is taking too long to answer. Shipday may have made it all the same: if it did, it shows up here '
        'by itself.',
      );
      expect(ShipdaySent.fromJson({'done': true, 'sent': true, 'shown': true}).words, contains('Sent to Shipday.'));
    });

    test("the check beside it says it was sent from the POS, and the check's history who sent it", () {
      expect(ShipdayCheck.fromJson(Hub.shipdayCheck('o-14', 14, by: 'sent'))!.how, 'sent from the POS');
      expect(ShipdayCheck.fromJson(Hub.shipdayCheck('o-14', 14, by: 'phone'))!.how, 'matched by phone number');
      expect(ShipdayCheck.fromJson(Hub.shipdayCheck('gf-1', 12))!.how, isNull);
      List<String> history({required bool found, String by = 'Amy'}) {
        final words = wordsOf(
          HistoryStep.fromJson(
            step(
              'shipday_sent',
              0,
              by: by,
              device: 'shipday',
              said: {'number': '14-K7QD', 'sent_ms': 0, 'found': found},
            ),
          ),
          time: (ms) => 'at $ms',
        );
        return [words.title, ...words.under];
      }

      expect(history(found: false), ['Sent to Shipday', 'As Shipday no. 14-K7QD']);
      expect(history(found: true, by: 'Shipday'), [
        "Found in Shipday's list",
        'As Shipday no. 14-K7QD',
        'Sent from another hub, or before this one restarted',
      ]);
      expect(whoLine(HistoryStep.fromJson(step('shipday_sent', 0, by: 'Amy', device: 'shipday'))), 'Amy · shipday');
    });

    test('what the location says of the restaurant for Shipday, as the hub keeps it', () {
      final setting = ShipdaySetting.fromJson({
        'moves_checks': true,
        'tells_ready': true,
        'pickup_name': '',
        'pickup_address': '1 Side St',
        'pickup': {'name': 'China Sky', 'address': '1 Side St'},
        'pickup_default': {'name': 'China Sky', 'address': '12 Main Street'},
      });
      expect((setting.sends, setting.pickupName, setting.pickupAddress), (true, '', '1 Side St'));
      expect((setting.pickup!.words, setting.pickupDefault!.address), ('China Sky, 1 Side St', '12 Main Street'));
      final older = ShipdaySetting.fromJson({'moves_checks': true, 'tells_ready': true});
      expect((older.sends, older.pickup, older.pickupDefault), (false, null, null));
    });
  });

  group('on the Deliveries screen', () {
    testWidgets('a check that is not in Shipday says so on its card, with Send to Shipday', (tester) async {
      final opened = <String>[];
      await pumpSending(tester, opened: opened);
      // they wait with everything else nobody has: the two checks, and the one delivery Shipday has alone
      expect(find.text('Waiting · 3'), findsOneWidget);
      expect(
        find.text(
          'Tap the bags your own staff take, then hand them over. Give to a driver hands one to a Shipday driver.',
        ),
        findsOneWidget,
      );
      final raj = key('waiting-o-14');
      expect(find.descendant(of: raj, matching: find.text('#14 Raj Patel')), findsOneWidget);
      expect(find.descendant(of: raj, matching: find.text('4 Oak Road, Winchester, MA 01890')), findsOneWidget);
      expect(find.descendant(of: raj, matching: find.textContaining('\$42.75 due')), findsOneWidget);
      expect(find.descendant(of: raj, matching: key('shipday-not-o-14')), findsOneWidget);
      expect(textOf(tester, 'shipday-not-o-14'), 'Not in Shipday');
      expect(find.descendant(of: key('shipday-send-o-14'), matching: find.text('Send to Shipday')), findsOneWidget);
      expect(key('shipday-send-o-15'), findsOneWidget);
      // the POS's own first, then what only Shipday has
      expect(tester.getTopLeft(raj).dy, lessThan(tester.getTopLeft(key('shipday-order-7001')).dy));
      expect(tester.getTopLeft(raj).dy, greaterThan(tester.getTopLeft(key('shipday-drivers')).dy));
      expect(textOf(tester, 'shipday-foot'), contains('goes to Shipday only when somebody taps Send to Shipday'));
      expect(textOf(tester, 'shipday-foot'), contains('What changes on its check afterwards is not told to Shipday.'));
      // its check opens with a tap
      await tapKey(tester, 'open-o-15');
      expect(opened, ['o-15']);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('Send to Shipday asks first, says what Shipday is sent, and then the delivery needs a driver', (
      tester,
    ) async {
      final t = await pumpSending(tester);
      await tapKey(tester, 'shipday-send-o-14');
      expect(find.text('Send to Shipday?'), findsOneWidget);
      final asks = textOf(tester, 'shipday-send-words');
      expect(asks, contains('This makes a real delivery in Shipday for Raj Patel (check #14).'));
      expect(asks, contains("Shipday gets the customer's name, address and phone number, the dishes and the total"));
      expect(asks, contains('that the driver collects \$42.75.'));
      expect(asks, contains('The driver picks it up at China Sky, 12 Main Street, Winchester, MA 01890.'));
      expect(asks, contains('Shipday may text the customer'));
      expect(t.hub.shipdayChanges, isEmpty, reason: 'nothing is sent before the answer');
      // Cancel sends nothing
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.shipdayChanges, isEmpty);
      expect(key('shipday-send-o-14'), findsOneWidget);

      await tapKey(tester, 'shipday-send-o-14');
      await tester.tap(key('shipday-send-yes'));
      await tester.pumpAndSettle();
      expect(t.hub.shipdayChanges, ['send o-14 s3']);
      expect(said(tester), 'Sent to Shipday as no. 14-K7QD. It needs a driver now.');
      // the same card, once: it is in Shipday now, under its number, and waits for a driver there
      expect(find.text('Waiting · 3'), findsOneWidget);
      expect(key('shipday-send-o-14'), findsNothing);
      expect(key('shipday-not-o-14'), findsNothing);
      expect(key('shipday-order-7101'), findsNothing, reason: 'no second card for the same delivery');
      final made = key('waiting-o-14');
      expect(richOf(tester, 'shipday-progress-7101'), startsWith('Shipday: No driver'));
      expect(find.descendant(of: made, matching: find.text('Shipday no. 14-K7QD · sent from the POS')), findsOneWidget);
      expect(
        find.descendant(of: made, matching: key('shipday-give-7101')),
        findsOneWidget,
        reason: 'like any delivery in Shipday from here on',
      );

      // one that is paid says so in the question
      await tester.pump(const Duration(seconds: 5));
      await tapKey(tester, 'shipday-send-o-15');
      expect(textOf(tester, 'shipday-send-words'), contains('and that it is paid.'));
      await tester.tap(key('shipday-send-yes'));
      await tester.pumpAndSettle();
      expect(t.hub.shipdayChanges, ['send o-14 s3', 'send o-15 s3']);
      expect(find.text('Send to Shipday'), findsNothing, reason: 'nothing is left to send');
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('one that lacks something says what, and offers no button', (tester) async {
      final lacking = sending(
        unsent: [
          Hub.shipdayUnsent('o-14', 14),
          Hub.shipdayUnsent('o-19', 19, name: 'Walk-in', phone: '', why: 'no_phone'),
        ],
      );
      await pumpSending(tester, picture: lacking);
      expect(key('shipday-send-o-14'), findsOneWidget);
      expect(key('shipday-send-o-19'), findsNothing);
      expect(
        textOf(tester, 'shipday-unsent-lacks-o-19'),
        "Shipday needs the customer's phone number with its area code. Add it on the check.",
      );
      expect(key('open-o-19'), findsOneWidget, reason: 'the check is where it is put right');
      expect(key('shipday-unsent-lacks-o-14'), findsNothing);
      expect(key('shipday-pickup-lacks'), findsNothing);

      // the hub does not know the restaurant's name and address: said once, under the heading
      await tester.pumpWidget(const SizedBox());
      final nowhere = sending(
        unsent: [
          Hub.shipdayUnsent('o-14', 14, why: 'no_pickup'),
          Hub.shipdayUnsent('o-15', 15, why: 'no_pickup'),
        ],
        pickup: {'name': 'China Sky', 'address': ''},
      );
      await pumpSending(tester, picture: nowhere);
      expect(
        textOf(tester, 'shipday-pickup-lacks'),
        "Shipday needs the restaurant's address before a delivery can be sent to it. A manager types it under "
        'Location, Shipday pickup.',
      );
      expect(key('shipday-send-o-14'), findsNothing);
      expect(key('shipday-unsent-lacks-o-14'), findsNothing);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('nothing is offered with nobody signed in, nor by a hub that does not send', (tester) async {
      await pumpSending(tester, staffId: null);
      expect(key('waiting-o-14'), findsOneWidget);
      expect(textOf(tester, 'shipday-not-o-14'), 'Not in Shipday');
      expect(key('shipday-send-o-14'), findsNothing);
      expect(key('open-o-14'), findsOneWidget);
      // a hub from before sending: the check says it is not in Shipday, and that is all
      await tester.pumpWidget(const SizedBox());
      await pumpShipday(tester, picture: evening(), size: tall, staffId: 's3', orders: checksOf(sending()));
      expect(textOf(tester, 'shipday-not-o-14'), 'Not in Shipday');
      expect(find.text('Send to Shipday'), findsNothing);
      expect(textOf(tester, 'shipday-foot'), isNot(contains('Send to Shipday')));
      await stop(tester);
    });

    testWidgets('what the hub or Shipday would not take is said, and one Shipday had already is not sent again', (
      tester,
    ) async {
      final t = await pumpSending(tester);
      Future<void> send(String orderId) async {
        await tester.pump(const Duration(seconds: 9)); // what was said before has gone
        await tapKey(tester, 'shipday-send-$orderId');
        await tester.tap(key('shipday-send-yes'));
        await tester.pumpAndSettle();
      }

      // it left with one of the POS's own drivers meanwhile: the hub looked first and sent nothing
      t.hub.shipdayChangeSays = {'reason': 'left'};
      await send('o-14');
      expect(said(tester), 'It has left with a driver already. Nothing was sent.');
      // Shipday itself would not: its own words
      t.hub.shipdayChangeSays = {'sent': true, 'reason': 'rejected', 'told': 'Invalid customer address'};
      await send('o-14');
      expect(said(tester), 'Shipday would not take it: "Invalid customer address" Nothing was made in Shipday.');
      expect(key('shipday-send-o-14'), findsOneWidget, reason: 'it can be put right and sent again');
      // Shipday's answer never came: it may be there, and the hub holds the check back a while
      t.hub.shipdayChangeSays = {'sent': true, 'reason': 'slow', 'said': 'Shipday did not answer in time'};
      await send('o-14');
      expect(said(tester), contains('Shipday may have made it all the same'));
      t.hub.shipdayChangeSays = {'reason': 'unsure_sent'};
      await send('o-14');
      expect(said(tester), contains('It can be sent again in a few minutes.'));
      // it was there all along (the other hub sent it): nothing goes a second time
      t.hub.shipdayChangeSays = {'done': true, 'shown': true, 'reason': 'already'};
      await send('o-14');
      expect(said(tester), 'It is in Shipday already as no. 14-K7QD. Nothing was sent again.');
      // a hub that breaks on it may have sent it first; one that nothing can reach has sent nothing
      t.hub
        ..shipdayChangeSays = null
        ..shipdayChangeStatus = 500;
      await send('o-14');
      expect(said(tester), 'Something went wrong on the hub. It may have been sent: look before sending again.');
      t.hub
        ..shipdayChangeStatus = null
        ..shipdayDown = true;
      await send('o-14');
      expect(said(tester), 'The hub is not answering: nothing was sent.');
      t.hub.shipdayDown = false;
      // and a hub from before sending, should a screen ever ask one
      t.hub.shipdayChangeStatus = null;
      await tester.pump(const Duration(seconds: 9));
      await tapKey(tester, 'shipday-send-o-14');
      t.hub.shipday = {
        ...t.hub.shipday!,
        'can': ['driver', 'status', 'ready'],
      };
      await tester.tap(key('shipday-send-yes'));
      await tester.pumpAndSettle();
      expect(said(tester), 'This hub is older than sending to Shipday. Update it first (sudo hubctl update).');
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('while it is being sent the card says so and takes no second tap', (tester) async {
      final t = await pumpSending(tester);
      t.hub.shipdayChangeHeld = Completer<void>();
      await tapKey(tester, 'shipday-send-o-14');
      await tester.tap(key('shipday-send-yes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(key('shipday-sending-o-14'), findsOneWidget);
      expect(find.text('Sending to Shipday…'), findsOneWidget);
      expect(key('shipday-send-o-14'), findsNothing);
      expect(key('shipday-send-o-15'), findsOneWidget, reason: 'the other one is not held up');
      t.hub.shipdayChangeHeld!.complete();
      await tester.pumpAndSettle();
      expect(t.hub.shipdayChanges, ['send o-14 s3']);
      expect(said(tester), 'Sent to Shipday as no. 14-K7QD. It needs a driver now.');
      await stop(tester);
    });

    for (final (name, size, scale) in [
      ('the narrowest phone with large type', const Size(320, 640), 1.6),
      ('a phone', const Size(390, 844), 1.0),
      ('a tablet', const Size(1180, 820), 1.0),
    ]) {
      testWidgets('the card, the question and what is said afterwards fit $name', (tester) async {
        final t = await pumpSending(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        // on a small phone the drivers fill the first screen: the list builds a card once it is scrolled to
        await tester.scrollUntilVisible(key('shipday-send-o-14'), 200, scrollable: find.byType(Scrollable).first);
        await tapKey(tester, 'shipday-send-o-14');
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(key('shipday-send-yes'));
        await tester.tap(key('shipday-send-yes'));
        await tester.pumpAndSettle();
        expect(t.hub.shipdayChanges, ['send o-14 s3']);
        expect(said(tester), 'Sent to Shipday as no. 14-K7QD. It needs a driver now.');
        expect(key('shipday-send-o-14'), findsNothing);
        expect(key('shipday-give-7101'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });

  group('under Location', () {
    String row(WidgetTester tester) => (tester.widget<ListTile>(key('shipday-pickup')).subtitle! as Text).data!;

    testWidgets('the row says where the drivers pick up; a manager types another name and address', (tester) async {
      final t = await pumpLocation(tester);
      await bringUp(tester, 'shipday-pickup');
      expect(find.text('Shipday pickup'), findsOneWidget);
      // nothing typed: what the hub knows anyway stands in
      expect(
        row(tester),
        'A delivery sent to Shipday from the POS is picked up at China Sky, 12 Main Street, Winchester, MA 01890',
      );
      // under the other things the location says of Shipday
      expect(tester.getTopLeft(key('shipday-pickup')).dy, greaterThan(tester.getTopLeft(key('shipday-ready')).dy));
      expect(tester.getTopLeft(key('shipday-pickup')).dy, lessThan(tester.getTopLeft(key('kitchen-notes')).dy));

      await tester.tap(key('shipday-pickup'));
      await tester.pumpAndSettle();
      expect(find.text("Restaurant's name"), findsOneWidget);
      expect(find.text('Pickup address'), findsOneWidget);
      expect(find.text("Left empty: China Sky (the hub's name)"), findsOneWidget);
      expect(
        find.text("Left empty: 12 Main Street, Winchester, MA 01890 (the delivery fee's address)"),
        findsOneWidget,
      );
      await tester.enterText(key('shipday-pickup-name'), ' China Sky Winchester ');
      await tester.enterText(key('shipday-pickup-address'), '14 Main Street, rear door, Winchester, MA 01890');
      expect(t.hub.shipdaySaved, isEmpty);
      await tester.tap(key('shipday-pickup-save'));
      await tester.pumpAndSettle();
      expect(t.hub.shipdaySaved, [
        {'pickup_name': 'China Sky Winchester', 'pickup_address': '14 Main Street, rear door, Winchester, MA 01890'},
      ], reason: 'the two switches are not sent with it');
      expect(t.hub.shipdayMovesAuth, 'Bearer tok-admin');
      expect(find.text('Shipday pickup saved'), findsOneWidget);
      expect(saveWaiting(tester), isNull, reason: 'the dialog saved it: nothing waits for the Save bar');
      expect(
        row(tester),
        'A delivery sent to Shipday from the POS is picked up at China Sky Winchester, 14 Main Street, rear door, '
        'Winchester, MA 01890',
      );

      // emptied again, the hub's own stand in; Cancel keeps what is there
      await tester.tap(key('shipday-pickup'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(key('shipday-pickup-name')).controller!.text, 'China Sky Winchester');
      await tester.enterText(key('shipday-pickup-name'), '');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(t.hub.shipdaySaved, hasLength(1));
      await tester.tap(key('shipday-pickup'));
      await tester.pumpAndSettle();
      await tester.enterText(key('shipday-pickup-name'), '');
      await tester.tap(key('shipday-pickup-save'));
      await tester.pumpAndSettle();
      expect(row(tester), contains('is picked up at China Sky, 14 Main Street, rear door'));
      await stop(tester);
    });

    testWidgets('a hub that knows neither says so, and what the hub refuses is said in the dialog', (tester) async {
      final t = await pumpLocation(tester, setUp: (hub) => hub.shipdayPickupKnown = {'name': '', 'address': ''});
      await bringUp(tester, 'shipday-pickup');
      expect(
        row(tester),
        "Shipday needs the restaurant's name and address before a delivery can be sent to it from the POS",
      );
      await tester.tap(key('shipday-pickup'));
      await tester.pumpAndSettle();
      expect(find.text('The hub has no name of its own for the restaurant'), findsOneWidget);
      expect(find.text('No address is set for the delivery fee either'), findsOneWidget);
      await tester.enterText(key('shipday-pickup-name'), 'China Sky');
      await tester.tap(key('shipday-pickup-save'));
      await tester.pumpAndSettle();
      expect(row(tester), "Shipday needs the restaurant's address before a delivery can be sent to it from the POS");
      expect(t.hub.shipdayPickup, {'name': 'China Sky', 'address': ''});
      await stop(tester);
    });

    testWidgets('a hub from before sending shows no such row, and is never sent a name', (tester) async {
      final t = await pumpLocation(tester, setUp: (hub) => hub.shipdayPickup = null);
      await bringUp(tester, 'shipday-ready');
      expect(key('shipday-pickup'), findsNothing);
      await tester.tap(key('shipday-ready'));
      await tester.pumpAndSettle();
      await saveLocation(tester);
      expect(t.hub.shipdaySaved, [
        {'tells_ready': false},
      ]);
      expect(key('shipday-pickup'), findsNothing);
      await stop(tester);
    });
  });
}
