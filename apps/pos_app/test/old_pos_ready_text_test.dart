import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/order_fields.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/texts.dart';

import 'counter_test.dart' show takeout;
import 'hub.dart';
import 'table_servers_test.dart' show amy, mike;

/// What became of the ready text of an order from the old DOS POS (docs/text-inbox.md): the program that
/// prints the website's orders sends it, and the order's own line says whether it arrived.

const pat = '+17815550142';
const day = '2026-11-16';

int at(int hour, [int minute = 0, int date = 16]) => DateTime(2026, 11, date, hour, minute).millisecondsSinceEpoch;

String ready(int number) =>
    'Pat,\n\nYour China Sky order #: $number is ready for pick up now.\n\nHave your order number or phone number '
    'ready\n\nThank you';

Map<String, dynamic> sent(
  String id,
  String body, {
  required int atMs,
  String state = 'delivered',
  String said = '',
  String kind = 'elsewhere',
  String orderId = '',
}) => Hub.aText(id, pat, body, atMs: atMs, inbound: false, state: state, said: said, kind: kind, orderId: orderId);

TextPage page(List<Map<String, dynamic>> texts, {bool more = false}) => TextPage(
  on: true,
  thread: const TextThread(phone: pat),
  texts: [for (final text in texts) TextMessage.fromJson(text)],
  more: more,
);

ReadyText? about(List<Map<String, dynamic>> texts, {String number = '14', bool more = false, bool open = true}) =>
    readyTextOf(
      page(texts, more: more),
      number: number,
      day: day,
      orderId: 'o1',
      open: open,
    );

Finder get strip => find.byKey(const ValueKey('text-strip'));

void main() {
  test('says what became of the text that names the order', () {
    String? words(String state, {String said = ''}) =>
        about([sent('t', ready(14), atMs: at(18, 12), state: state, said: said)])?.words;
    expect(words('delivered'), 'Ready text delivered 6:12 PM');
    expect(words('sent'), 'Ready text sent 6:12 PM');
    expect(words('read'), 'Ready text read, sent 6:12 PM');
    expect(words('waiting'), 'Ready text is going out');
    expect(words('failed'), 'Ready text failed 6:12 PM');
    expect(words('failed', said: 'a landline'), 'Ready text failed 6:12 PM: a landline');
    expect(about([sent('t', ready(14), atMs: at(18, 12), state: 'failed')])!.failed, isTrue);
    final driver = 'Your China Sky order #: 14 is on its way for delivery now.';
    expect(about([sent('t', driver, atMs: at(18, 12))])!.words, 'Ready text delivered 6:12 PM');
  });

  test('takes no other text for it', () {
    const none = 'Not scanned: no text yet';
    expect(about([])!.words, none);
    for (final (body, atMs) in [
      (ready(4), at(18)), // the number is part of another
      (ready(140), at(18)),
      (ready(114), at(18)),
      (ready(1277291814), at(18)), // the website's order of the same customer
      (ready(14), at(18, 0, 15)), // the 14 of the day before
      (ready(14), at(18, 0, 17)), // and of the day after
      ('CANCELED China Sky order #: 14 for a 6:00 PM pickup', at(18)),
    ]) {
      expect(about([sent('t', body, atMs: atMs)])!.words, none, reason: body);
    }
    expect(about([Hub.aText('t', pat, ready(14), atMs: at(18))])!.words, none, reason: 'the customer quoted it');
    expect(about([], open: false)!.words, 'No ready text was sent');
  });

  test('the newest of several counts, the day goes on past midnight, and the hub\'s own text counts', () {
    final twice = [sent('t1', ready(14), atMs: at(18), state: 'failed'), sent('t2', ready(14), atMs: at(18, 20))];
    expect(about(twice)!.words, 'Ready text delivered 6:20 PM');
    expect(about([sent('t', ready(14), atMs: at(0, 30, 17))])!.words, 'Ready text delivered 12:30 AM');
    final own = sent('t', 'Order #14 at China Sky is ready.', atMs: at(18), kind: 'ready', orderId: 'o1');
    expect(about([own])!.words, 'Ready text delivered 6:00 PM');
  });

  test('says nothing where it cannot know', () {
    expect(about([sent('t', 'hello', atMs: at(18))], more: true), isNull, reason: 'older ones are not on the page');
    expect(about([sent('t', 'hello', atMs: at(18, 0, 15))], more: true), isNotNull);
    expect(readyTextOf(page([]), number: '14', day: ''), isNull);
    expect(oldPosOrigin({'old_pos': null}), isNull);
    expect(oldPosOrigin({'phone': pat}), isNull);
  });

  group('on the order', () {
    Future<Terminal> pump(
      WidgetTester tester, {
      String phone = pat,
      bool dos = true,
      Staff who = mike,
      void Function(Hub hub)? hub,
    }) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(390, 844);
      t.session.staff = who;
      final order = takeout('o1', name: 'Pat', channel: 'counter');
      t.hub.orders.add({
        ...order,
        'fields': {
          ...order['fields'] as Map<String, dynamic>,
          'phone': phone,
          if (dos) 'old_pos': {'number': '14', 'day': day},
        },
      });
      t.hub.textThreads = [];
      hub?.call(t.hub);
      await t.api.readPowers();
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return t;
    }

    testWidgets('the line says it, and opens the conversation', (tester) async {
      await pump(
        tester,
        hub: (hub) => hub.conversation(pat, name: 'Pat', [
          sent('t1', ready(14), atMs: at(18, 12)),
          sent('t2', ready(1277291814), atMs: at(18, 40)), // a later text about another order does not hide it
        ]),
      );
      expect(find.text('Ready text delivered 6:12 PM'), findsOneWidget);
      await tester.tap(strip);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('text-thread-title')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a failed one is in the colour of a fault', (tester) async {
      await pump(
        tester,
        hub: (hub) => hub.conversation(pat, [sent('t1', ready(14), atMs: at(18, 12), state: 'failed')]),
      );
      final words = tester.widget<Text>(find.text('Ready text failed 6:12 PM'));
      expect(words.style!.color, Theme.of(tester.element(strip)).colorScheme.error);
      await stop(tester);
    });

    testWidgets('with a number and no text it says the receipt was not scanned', (tester) async {
      await pump(tester);
      expect(find.text('Not scanned: no text yet'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('without a number it says so, opens nothing and asks nobody', (tester) async {
      final t = await pump(tester, phone: '');
      expect(find.text('No phone number: no ready text'), findsOneWidget);
      await tester.tap(strip);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('text-thread-title')), findsNothing);
      expect(t.hub.requests.where((r) => r.startsWith('GET /texts')), isEmpty);
      await stop(tester);
    });

    testWidgets('what the customer wrote and nobody read comes first', (tester) async {
      await pump(
        tester,
        hub: (hub) => hub.conversation(pat, unread: 1, [
          sent('t1', ready(14), atMs: at(18, 12)),
          Hub.aText('t2', pat, '5 minutes away', atMs: at(18, 20)),
        ]),
      );
      expect(find.text('New text: 5 minutes away'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('an order that is not from the old POS keeps its line', (tester) async {
      await pump(tester, dos: false);
      expect(find.text('Text Pat'), findsOneWidget);
      await stop(tester);
      await pump(tester, dos: false, phone: '');
      expect(strip, findsNothing);
      await stop(tester);
    });

    testWidgets('somebody who may not read the texts sees no line', (tester) async {
      for (final phone in [pat, '']) {
        await pump(tester, phone: phone, who: amy, hub: (hub) => hub.powers = {...?hub.powers, 'texts': []});
        expect(strip, findsNothing);
        await stop(tester);
      }
    });
  });
}
