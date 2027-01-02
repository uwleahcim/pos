import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/party_text.dart';
import 'package:pos_app/powers.dart';
import 'package:pos_app/screens/party_text.dart';
import 'package:pos_app/screens/texts_screen.dart';
import 'package:pos_app/screens/waitlist_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:pos_app/texts.dart';
import 'package:pos_app/waitlist.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'every_look.dart' show contrast, looks;
import 'hub.dart';
import 'say_test.dart' show seconds;
import 'table_servers_test.dart' show amy, holly;
import 'waitlist_test.dart' show key, minute, pumpFloorWith, seven, tapKey;

/// A waiting guest is texted that the table is ready (docs/waitlist.md, "A text when the table is ready"):
/// one tap beside Seat, a few seconds to take it back, and what became of it and what the guest answers
/// beside the name, where nothing on the list moves for it.

const garcia = '+17815550102', chen = '+17815550142', nguyen = '+17815550143';
const patel = '+17815550144', rossi = '+17815550145';

const why = 'that number is no mobile number';
const answer = 'Be there in 5 minutes, please hold it for us!';

/// What the POS writes to [name]. The first text ever to a number says how to stop them, too.
String words(String name, {bool first = false}) =>
    'Hi $name, your table at China Sky is ready. Please see the host. '
    'Need a few more minutes? Reply to this text.${first ? '\nReply STOP to opt out.' : ''}';

/// A text that told [name] that the table is ready, [ago] minutes before seven, and what became of it.
Map<String, dynamic> told(String phone, String name, int ago, String state, {String said = '', int now = 0}) =>
    Hub.aText(
      'told-$name',
      phone,
      words(name),
      atMs: (now == 0 ? seven : now) - ago * minute,
      inbound: false,
      state: state,
      kind: 'table',
      by: 'Holly',
      said: said,
    );

/// Chen (p2) was told nothing yet, and Okafor (p3) left no number.
List<Map<String, dynamic>> two([int? at]) {
  final now = at ?? seven;
  return [
    Hub.waitParty('p2', 'Chen', 4, atMs: now - 12 * minute, quoted: 20, phone: '781 555 0142'),
    Hub.waitParty('p3', 'Okafor', 6, atMs: now - 4 * minute, by: 'Amy'),
  ];
}

/// A party for everything that can become of a text: Garcia's (p1) was delivered 3 minutes ago, Nguyen (p4)
/// answered and nobody read it, Chen (p2) was told nothing yet, Patel's (p5) did not go, Rossi (p6)
/// answered STOP a month ago, Okafor (p3) left no number.
void evening(Hub hub) => hub
  ..parties = [
    Hub.waitParty('p1', 'Garcia', 2, atMs: seven - 31 * minute, quoted: 30, phone: '781 555 0102'),
    Hub.waitParty('p4', 'Nguyen', 3, atMs: seven - 18 * minute, quoted: 25, phone: '781 555 0143'),
    ...two(),
    Hub.waitParty('p5', 'Patel', 2, atMs: seven - 3 * minute, quoted: 15, phone: '781 555 0144'),
    Hub.waitParty('p6', 'Rossi', 5, atMs: seven - 2 * minute, quoted: 45, phone: '781 555 0145'),
  ]
  ..conversation(garcia, [told(garcia, 'Garcia', 3, 'delivered')], name: 'Garcia')
  ..conversation(
    nguyen,
    [told(nguyen, 'Nguyen', 2, 'read'), Hub.aText('in', nguyen, answer, atMs: seven - minute)],
    name: 'Nguyen',
    unread: 1,
  )
  ..conversation(patel, [told(patel, 'Patel', 1, 'failed', said: why)], name: 'Patel')
  ..conversation(rossi, [], name: 'Rossi', stoppedMs: seven - 30 * 24 * 60 * minute);

/// The waitlist for [who] over a page that stands for the floor map, on a hub with a Twilio account where
/// Chen and Okafor wait, as far as [hub] says nothing else. The hub's clock and the screen's read seven.
///
/// The letters of a test are squares, twice as wide as the app's: at half their size the words take the room
/// that they take on a device.
Future<Terminal> pumpWaiting(
  WidgetTester tester, {
  Staff who = holly,
  void Function(Hub hub)? hub,
  Size size = const Size(1100, 800),
  bool texts = true,
}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = 0.5;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  t.session.staff = who;
  t.hub
    ..clockNow = seven
    ..textThreads = []
    ..parties = two();
  hub?.call(t.hub);
  await openList(tester, t.api, who: who, texts: texts);
  return t;
}

Future<void> openList(
  WidgetTester tester,
  PosApi api, {
  Staff who = holly,
  bool texts = true,
  Waitlist? list, // as the device kept it
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<Object?>(
              MaterialPageRoute(
                builder: (_) => WaitlistScreen(
                  api: api,
                  staffId: who.staffId,
                  list: list,
                  nowMs: () => seven,
                  device: 'mac1',
                  texts: texts,
                ),
              ),
            ),
            child: const Text('the floor map'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('the floor map'));
  await tester.pumpAndSettle();
}

/// The screen asks the hub again, as it does by itself while nothing tells it of news.
Future<void> news(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Finder _in(String id, Type type) => find.descendant(of: key('party:$id'), matching: find.byType(type));

/// The line of [party] with its name: the name, and what is said beside it.
String line(WidgetTester tester, String party) => lineOf(tester, _in(party, PartyName));

String lineOf(WidgetTester tester, Finder name) => tester
    .widget<RichText>(find.descendant(of: name, matching: find.byType(RichText)))
    .text
    .toPlainText()
    .replaceAll('\u00A0', ' '); // (a time is in one piece)

/// The colour of what is said beside the name of [party], and the colours it may have.
(Color?, ColorScheme) colour(WidgetTester tester, String party) {
  final rich = tester.widget<Text>(find.descendant(of: _in(party, PartyName), matching: find.byType(Text)));
  final beside = (rich.textSpan! as TextSpan).children!.single as TextSpan;
  return (beside.style!.color, Theme.of(tester.element(key('party:$party'))).colorScheme);
}

/// What the button of [party] says it does, whether it is lit, and the count on it.
({String does, bool lit, String? count}) button(WidgetTester tester, String party) {
  Finder inside(Type type) => find.descendant(of: key('party-text:$party'), matching: find.byType(type));
  final scheme = Theme.of(tester.element(key('party-text:$party'))).colorScheme;
  final badge = tester.widget<Badge>(inside(Badge));
  final material = tester.widget<Material>(inside(Material).first);
  expect(material.color, anyOf(scheme.primaryContainer, Colors.transparent));
  final does = tester.widget<Tooltip>(inside(Tooltip).first).message!;
  // (its sign, which stands alone on a phone, says the same)
  final sign = does.startsWith('Text ') ? Icons.send_to_mobile_outlined : Icons.sms_outlined;
  expect(tester.widget<Icon>(inside(Icon)).icon, sign, reason: does);
  return (
    does: does,
    lit: material.color == scheme.primaryContainer,
    count: badge.isLabelVisible ? (badge.label! as Text).data : null,
  );
}

const tells = (does: 'Text Chen that the table is ready', lit: false, count: null);
const wasTold = (does: 'Texts with Chen', lit: true, count: null);

/// The message at the foot of the screen.
String said(WidgetTester tester, String bar) =>
    tester.widget<Text>(find.descendant(of: key(bar), matching: find.byType(Text)).first).data!;

/// Opens [party]: a tap on its row, away from its buttons.
Future<void> open(WidgetTester tester, String party) async {
  await tester.tapAt(tester.getTopLeft(key('party:$party')) + const Offset(30, 20));
  await tester.pumpAndSettle();
}

/// The texts that were asked for and taken back, as they came: what each carried.
List<Map<String, dynamic>> sent(Hub hub, [String party = 'p2']) => [
  for (final (call, body) in hub.waitPosts)
    if (call == 'POST /waitlist/$party/text') body,
];

PartyText text({
  bool can = true,
  bool stopped = false,
  String state = '',
  int ago = 3 * minute,
  String said = '',
  String? wrote,
  int unread = 0,
}) => PartyText(
  can: can,
  stopped: stopped,
  state: state,
  atMs: state.isEmpty ? 0 : seven - ago,
  said: said,
  wrote: wrote == null ? null : TextLast(body: wrote, atMs: seven - minute, inbound: true),
  unread: unread,
);

void main() {
  group('the words', () {
    test('a party has its texts as the hub says them, and none from a hub that says nothing of them', () {
      final party = WaitParty.fromJson({
        'id': 'p2',
        'name': 'Chen',
        'text': {
          'can': true,
          'stopped': false,
          'state': 'sent',
          'at_ms': seven,
          'said': '',
          'wrote': {
            'body': answer,
            'at_ms': seven + 1,
            'inbound': true,
            'state': 'received',
            'pictures_n': 0,
            'kinds': <String>[],
            'kind': '',
          },
          'unread': 1,
        },
      });
      final text = party.text!;
      expect((text.can, text.stopped, text.state, text.atMs, text.said), (true, false, 'sent', seven, ''));
      expect((text.wrote!.body, text.wrote!.inbound, text.unread), (answer, true, 1));
      for (final older in [
        {'id': 'p2', 'name': 'Chen'},
        {'id': 'p2', 'name': 'Chen', 'text': null},
      ]) {
        expect(WaitParty.fromJson(older).text, isNull);
      }
    });

    test('a guest was told by a text that went, and by no other', () {
      for (final (state, told, failed, sends) in [
        ('', false, false, true),
        ('waiting', true, false, false),
        ('sent', true, false, false),
        ('delivered', true, false, false),
        ('read', true, false, false),
        ('failed', false, true, true), // it told nobody: the next tap sends one
      ]) {
        final was = text(state: state);
        expect((was.told, was.failed, was.sends), (told, failed, sends), reason: state);
      }
    });

    test('nothing is sent over what a guest wrote and nobody read, nor to one who answered STOP', () {
      expect(text(unread: 1).sends, isFalse);
      expect(text(state: 'failed', unread: 2).sends, isFalse);
      expect(text(stopped: true).sends, isFalse);
    });

    test('beside the name stands what became of the text, in fewer words for a row with less room', () {
      List<String> beside(PartyText text) => text.beside(seven);
      expect(beside(text()), isEmpty);
      expect(beside(text(state: 'waiting')), ['text going out']);
      expect(beside(text(state: 'sent')), ['text sent 3 min ago', 'text 3 min ago', 'text 3 min']);
      expect(beside(text(state: 'delivered')), [
        'text sent 3 min ago · delivered',
        'text sent 3 min ago',
        'text 3 min ago',
        'text 3 min',
      ]);
      expect(beside(text(state: 'read')).first, 'text sent 3 min ago · read');
      expect(beside(text(state: 'sent', ago: 75 * minute)).first, 'text sent 1 h 15 min ago');
      expect(beside(text(state: 'sent', ago: 20000)), ['text sent just now', 'text sent']);
      // (this device's clock is behind the hub's)
      expect(beside(text(state: 'delivered', ago: -minute)).first, 'text sent just now · delivered');
      expect(beside(text(state: 'failed', said: why)), ['text not sent: $why', 'text not sent', 'not sent']);
      expect(beside(text(state: 'failed')), ['text not sent', 'not sent']);
    });

    test("the guest's own words take the place of what became of the text, and STOP that of both", () {
      expect(text(state: 'read', wrote: 'Ten more\n minutes?', unread: 1).beside(seven), ['“Ten more minutes?”']);
      expect(text(state: 'failed', wrote: 'Where is my table').beside(seven), ['“Where is my table”']);
      expect(text(state: 'sent', wrote: 'STOP', stopped: true).beside(seven), ['answered STOP', 'STOP']);
    });

    test("the opened party says it in full, as an order's ready text is said", () {
      String? became(PartyText text) => text.became?.words;
      expect(became(text()), isNull);
      expect(became(text(state: 'waiting')), 'Ready text is going out');
      expect(became(text(state: 'sent')), 'Ready text sent 6:57 PM');
      expect(became(text(state: 'delivered')), 'Ready text delivered 6:57 PM');
      expect(became(text(state: 'read')), 'Ready text read, sent 6:57 PM');
      expect(became(text(state: 'failed', said: why)), 'Ready text failed 6:57 PM: $why');
      expect(text(state: 'failed').became!.failed, isTrue);
      // then the line has something else to say
      expect(became(text(state: 'sent', wrote: answer)), isNull);
      expect(became(text(state: 'sent', stopped: true)), isNull);
    });

    test('in the conversation it says who told them', () {
      TextMessage message(String by) => TextMessage.fromJson({...told(chen, 'Chen', 3, 'sent'), 'by': by});
      expect(senderWords(message('Holly')), 'Holly: table ready');
      expect(senderWords(message('')), 'The POS: table ready');
    });

    test('a text can be taken back while the hub holds it, and it says which', () {
      Map<String, dynamic> answered(Object? held) => {
        'waiting': <Object>[],
        'earlier': <Object>[],
        'party': two().first,
        'held': held,
      };
      final held = PartyTexted.fromJson(answered({'id': 'a1', 'words': words('Chen'), 'seconds': 5}));
      expect((held.held!.id, held.held!.words, held.held!.seconds), ('a1', words('Chen'), 5));
      expect(held.list.party!.name, 'Chen');
      expect(PartyTexted.fromJson(answered(null)).held, isNull);
      expect(PartyTexted.fromJson(answered({'words': 'Hi', 'seconds': 5})).held, isNull);
    });
  });

  group('the button', () {
    testWidgets('a party with a number a text can go to has it beside Seat, and nobody else', (tester) async {
      await pumpWaiting(tester);
      expect(button(tester, 'p2'), tells);
      expect(find.descendant(of: key('party-text:p2'), matching: find.text('Table ready')), findsOneWidget);
      expect(line(tester, 'p2'), 'Chen');
      expect(key('party-text:p3'), findsNothing);
      expect(key('party-seat:p3'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub with no Twilio account, and one older than this, have no such button', (tester) async {
      for (final hub in <void Function(Hub)>[(hub) => hub.textsOn = false, (hub) => hub.textThreads = null]) {
        await pumpWaiting(tester, hub: hub);
        expect(key('party-text:p2'), findsNothing);
        expect(key('party-seat:p2'), findsOneWidget);
        await open(tester, 'p2');
        expect(find.byType(TextStrip), findsNothing);
        expect(key('party-do:ready'), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('one tap texts the guest, and the message shows what they will read', (tester) async {
      final t = await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      final post = sent(t.hub).single;
      expect(post..remove('id'), {'staff_id': 's4', 'again': false});
      expect(t.hub.textsOf[chen]!.single['body'], words('Chen', first: true));
      expect(said(tester, 'party-texted'), 'To Chen: ${words('Chen', first: true)}');
      expect(find.widgetWithText(SnackBarAction, 'Undo'), findsOneWidget);
      expect(line(tester, 'p2'), 'Chen  text going out');
      expect(button(tester, 'p2'), wasTold);
      expect(find.descendant(of: key('party-text:p2'), matching: find.text('Texts')), findsOneWidget);
      // what becomes of it shows by itself
      t.hub.textBecame(chen, 'delivered');
      await news(tester);
      expect(line(tester, 'p2'), 'Chen  text sent just now · delivered');
      await stop(tester);
    });

    testWidgets('Undo takes the text back as if nobody had sent it, and the next tap is another text', (tester) async {
      final t = await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      final id = sent(t.hub).single['id'];
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(sent(t.hub).last, {'staff_id': 's4', 'on': false, 'id': id});
      expect(t.hub.textsOf[chen], isEmpty);
      expect(said(tester, 'party-untexted'), 'Taken back: Chen was not texted');
      expect(line(tester, 'p2'), 'Chen');
      expect(button(tester, 'p2'), tells);
      // both are answered with the bonus that is due each guest, which the list goes on showing
      expect(t.hub.bonusAsks.where((call) => call == 'POST /waitlist/p2/text'), hasLength(2));

      await tester.pump(const Duration(milliseconds: 500));
      await tapKey(tester, 'party-text:p2');
      expect(sent(t.hub), hasLength(3));
      expect(sent(t.hub).last['id'], isNot(id));
      expect(t.hub.textsOf[chen], hasLength(1));
      await stop(tester);
    });

    testWidgets('Undo after the text went says so, and the list says what became of it', (tester) async {
      final t = await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      t.hub.textBecame(chen, 'sent');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(said(tester, 'party-untexted'), 'The text has gone already.');
      expect(t.hub.textsOf[chen], hasLength(1));
      await news(tester);
      expect(line(tester, 'p2'), 'Chen  text sent just now');
      expect(button(tester, 'p2'), wasTold);
      await stop(tester);
    });

    testWidgets('Undo that no hub answers says that the text may go out all the same', (tester) async {
      final t = await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      t.hub.waitDown = true;
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(said(tester, 'party-untexted'), 'The hub is not answering. The text to Chen may go out all the same.');
      await stop(tester);
    });

    testWidgets('Undo is offered for as long as the hub says, and no longer', (tester) async {
      await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      await seconds(tester, 4);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Undo'), findsOneWidget); // (five seconds, and the message took a moment to come up)
      await seconds(tester, 2);
      expect(find.text('Undo'), findsNothing);
      await stop(tester);
    });

    testWidgets('a tap nothing answered is the same text when it is tapped again', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.deaf = true; // the text gets there; the answer does not
      await tapKey(tester, 'party-text:p2');
      expect(
        said(tester, 'waitlist-problem'),
        'The hub took too long to answer. It may be done all the same: try again to be sure.',
      );
      expect(t.hub.textsOf[chen], hasLength(1));
      t.hub.deaf = false;
      await tapKey(tester, 'party-text:p2');
      expect(sent(t.hub), hasLength(2));
      expect(sent(t.hub).first, sent(t.hub).last); // under the same id
      expect(t.hub.textsOf[chen], hasLength(1)); // and the guest has one
      expect(find.text('Undo'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('after a tap nothing answered, Text again in the opened party is another text', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.deaf = true;
      await tapKey(tester, 'party-text:p2');
      t.hub.deaf = false;
      await news(tester); // the list says that the first one got there
      expect(button(tester, 'p2'), wasTold);
      await open(tester, 'p2');
      await tapKey(tester, 'party-do:ready');
      expect(t.hub.textsOf[chen], hasLength(2));
      await stop(tester);
    });

    testWidgets('while a tap is on its way the row takes no other', (tester) async {
      final t = await pumpWaiting(tester);
      bool taken(String party) {
        final texts = find.descendant(of: key('party-text:$party'), matching: find.byType(OutlinedButton));
        final seat = tester.widget<FilledButton>(key('party-seat:$party'));
        expect(tester.widget<OutlinedButton>(texts).onPressed == null, seat.onPressed == null);
        return seat.onPressed != null;
      }

      expect(taken('p2'), isTrue);
      t.hub.partyTextHeld = Completer<void>();
      await tester.tap(key('party-text:p2'));
      await tester.pump();
      expect(taken('p2'), isFalse);
      t.hub.partyTextHeld!.complete();
      await tester.pumpAndSettle();
      expect((taken('p2'), button(tester, 'p2')), (true, wasTold));
      // nor does the one that opens the conversation by now
      t.hub.partyTextHeld = Completer<void>();
      await open(tester, 'p2');
      await tapKey(tester, 'party-do:ready');
      expect(taken('p2'), isFalse);
      t.hub.partyTextHeld!.complete();
      await tester.pumpAndSettle();
      expect(taken('p2'), isTrue);
      await stop(tester);
    });

    testWidgets('the second of two quick taps neither texts again nor opens anything', (tester) async {
      final t = await pumpWaiting(tester);
      await tester.tap(key('party-text:p2'));
      await tester.pump(const Duration(milliseconds: 60)); // the hub answered, and the button opens the texts now
      expect(button(tester, 'p2'), wasTold);
      await tester.tap(key('party-text:p2'));
      await tester.pumpAndSettle();
      expect(sent(t.hub), hasLength(1));
      expect(find.byType(TextsScreen), findsNothing);
      // (a tap that was meant)
      await tapKey(tester, 'party-text:p2');
      expect(find.byType(TextsScreen), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a party another host texted is texted no second time, and the message says so', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.conversation(chen, [told(chen, 'Chen', 0, 'sent')], name: 'Chen'); // (this screen has not read it yet)
      expect(button(tester, 'p2'), tells);
      await tapKey(tester, 'party-text:p2');
      expect(t.hub.textsOf[chen], hasLength(1));
      expect(said(tester, 'party-texted'), 'Chen was texted already');
      expect(find.text('Undo'), findsNothing);
      expect(button(tester, 'p2'), wasTold);
      await stop(tester);
    });

    testWidgets('a text that did not go is said in red, and the button sends one again', (tester) async {
      final t = await pumpWaiting(
        tester,
        hub: (hub) => hub.conversation(chen, [told(chen, 'Chen', 1, 'failed', said: why)], name: 'Chen'),
      );
      expect(line(tester, 'p2'), 'Chen  text not sent: $why');
      final (red, scheme) = colour(tester, 'p2');
      expect(red, scheme.error);
      expect(button(tester, 'p2'), tells);
      await tapKey(tester, 'party-text:p2');
      expect(sent(t.hub).single['again'], isFalse);
      expect(t.hub.textsOf[chen], hasLength(2));
      expect(line(tester, 'p2'), 'Chen  text going out');
      await stop(tester);
    });

    testWidgets('a text that fails at the hub at once is said with its reason', (tester) async {
      late ScaffoldMessengerState messenger;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const Scaffold();
            },
          ),
        ),
      );
      final party = WaitParty.fromJson(two().first);
      Future<void> says(PartyText became, String words) async {
        final list = Waitlist(
          party: WaitParty(id: 'p2', name: 'Chen', size: 4, text: became),
        );
        sayTexted(messenger, party, PartyTexted(list, null), onUndo: (_) async {});
        await tester.pumpAndSettle();
        expect(said(tester, 'party-texted'), words);
      }

      await says(text(state: 'failed', said: why), 'Not sent to Chen: $why');
      await says(text(state: 'failed'), 'Not sent to Chen');
      await says(text(state: 'sent'), 'Chen was texted already');
    });

    testWidgets('what the hub refuses is said in its words, and who may when it is the power', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.conversation(chen, [], name: 'Chen', stoppedMs: seven); // they answered STOP a moment ago
      await tester.tap(key('party-text:p2'));
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(key('party-not-texted'), findsNothing); // once is enough, and nothing flashes up before it
      }
      expect(said(tester, 'waitlist-problem'), 'They answered STOP: no text goes to them until they text START.');
      expect(t.hub.textsOf[chen], isEmpty);
      await stop(tester);
    });

    testWidgets('the power was taken from hosts a moment ago: the message says whose it is', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.mayText = false;
      t.api.powers.value = Powers({
        ...t.api.powers.value.roles,
        'texts': ['server'],
      });
      await tapKey(tester, 'party-text:p2');
      expect(said(tester, 'waitlist-problem'), 'Only a manager or a server can text with guests.');
      expect(key('party-text:p2'), findsNothing); // and the list was read again
      await stop(tester);
    });
  });

  group('after the page was left', () {
    Future<void> leave(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(WaitlistScreen), findsNothing);
    }

    testWidgets('Undo on the floor map takes the text back all the same', (tester) async {
      final t = await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      await leave(tester);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(t.hub.textsOf[chen], isEmpty);
      expect(said(tester, 'party-untexted'), 'Taken back: Chen was not texted');
      await stop(tester);
    });

    testWidgets('a host who went on before the hub answered is told there, with the way back', (tester) async {
      final t = await pumpWaiting(tester);
      t.hub.partyTextHeld = Completer<void>();
      await tester.tap(key('party-text:p2'));
      await tester.pump();
      await leave(tester);
      expect(key('party-texted'), findsNothing);
      t.hub.partyTextHeld!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(said(tester, 'party-texted'), startsWith('To Chen: Hi Chen'));
      expect(find.text('Undo'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('and is told that the text did not go, or that nobody can tell', (tester) async {
      for (final (fails, words) in <(void Function(Hub), String)>[
        (
          (hub) => hub.refuseWait = (409, 'stopped', 'They answered STOP: no text goes to them.'),
          'Chen was not texted. The hub said: They answered STOP: no text goes to them.',
        ),
        ((hub) => hub.waitDown = true, 'Chen was not texted. The hub is not answering.'),
      ]) {
        final t = await pumpWaiting(tester);
        t.hub.partyTextHeld = Completer<void>();
        await tester.tap(key('party-text:p2'));
        await tester.pump();
        await leave(tester);
        fails(t.hub);
        t.hub.partyTextHeld!.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(said(tester, 'party-not-texted'), words);
        await stop(tester);
      }
    });

    testWidgets('Put back on the floor map puts a party back on the list, or says that it could not', (tester) async {
      final t = await pumpWaiting(tester);
      Future<void> left() async {
        await open(tester, 'p2');
        await tapKey(tester, 'party-do:left');
        expect(t.hub.parties!.first['status'], 'left');
        await leave(tester);
        await tester.tap(find.widgetWithText(SnackBarAction, 'Put back'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await left();
      expect(t.hub.parties!.first['status'], 'waiting');
      expect(said(tester, 'party-is-back'), 'Chen is back on the list');

      await tester.tap(find.text('the floor map'));
      await tester.pumpAndSettle();
      await open(tester, 'p2');
      await tapKey(tester, 'party-do:left');
      await leave(tester);
      t.hub.waitDown = true;
      await tester.tap(find.widgetWithText(SnackBarAction, 'Put back'));
      await tester.pumpAndSettle();
      expect(said(tester, 'party-is-back'), 'The hub is not answering. Chen is still off the list.');
      expect(t.hub.parties!.first['status'], 'left');
      await stop(tester);
    });
  });

  group('the guest answers', () {
    testWidgets('their words stand beside the name with a count, and the button opens them', (tester) async {
      final t = await pumpWaiting(tester);
      await tapKey(tester, 'party-text:p2');
      t.hub
        ..textBecame(chen, 'delivered')
        ..guestWrites(chen, answer);
      await news(tester);
      expect(line(tester, 'p2'), 'Chen  “$answer”');
      expect(button(tester, 'p2'), (does: 'Read what Chen wrote', lit: true, count: '1'));
      t.hub.guestWrites(chen, 'Parking now');
      await news(tester);
      expect(line(tester, 'p2'), 'Chen  “Parking now”');
      expect(button(tester, 'p2').count, '2');

      await tapKey(tester, 'party-text:p2');
      expect(sent(t.hub), hasLength(1)); // nothing more went to them
      final page = tester.widget<TextsScreen>(find.byType(TextsScreen));
      expect((page.open, page.openName, page.staffId, page.device), ('781 555 0142', 'Chen', 's4', 'mac1'));
      expect(find.text('Parking now'), findsOneWidget);
      expect(find.textContaining('Holly: table ready'), findsOneWidget);
      // read: the count is gone as soon as the list is back, and the words stay until they are texted again
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(button(tester, 'p2'), wasTold);
      expect(line(tester, 'p2'), 'Chen  “Parking now”');
      await stop(tester);
    });

    testWidgets('a guest who wrote before they were told is read first, and told after that', (tester) async {
      final t = await pumpWaiting(
        tester,
        hub: (hub) => hub.conversation(
          chen,
          [Hub.aText('in', chen, 'We are at the bar', atMs: seven - minute)],
          name: 'Chen',
          unread: 1,
        ),
      );
      expect(line(tester, 'p2'), 'Chen  “We are at the bar”');
      expect(button(tester, 'p2'), (does: 'Read what Chen wrote', lit: true, count: '1'));
      await tapKey(tester, 'party-text:p2');
      expect(find.byType(TextsScreen), findsOneWidget);
      expect(sent(t.hub), isEmpty);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(button(tester, 'p2'), tells);
      await tester.pump(const Duration(milliseconds: 500));
      await tapKey(tester, 'party-text:p2');
      expect(sent(t.hub), hasLength(1));
      await stop(tester);
    });

    testWidgets('what they write after a text that did not go is news and no trouble', (tester) async {
      await pumpWaiting(
        tester,
        hub: (hub) => hub.conversation(
          chen,
          [
            told(chen, 'Chen', 2, 'failed', said: why),
            Hub.aText('in', chen, 'We are at the bar', atMs: seven - minute),
          ],
          name: 'Chen',
          unread: 1,
        ),
      );
      expect(line(tester, 'p2'), 'Chen  “We are at the bar”');
      final (blue, scheme) = colour(tester, 'p2');
      expect(blue, scheme.primary);
      await stop(tester);
    });

    testWidgets('a guest who answered STOP is told nothing: the button opens the conversation', (tester) async {
      final t = await pumpWaiting(tester, hub: evening);
      expect(line(tester, 'p6'), 'Rossi  answered STOP');
      expect(button(tester, 'p6'), (does: 'Texts with Rossi', lit: false, count: null));
      await open(tester, 'p6');
      expect(find.descendant(of: find.byType(TextStrip), matching: find.text('Rossi answered STOP')), findsOneWidget);
      expect(key('party-do:ready'), findsNothing);
      await tester.tap(find.byType(TextStrip));
      await tester.pumpAndSettle();
      expect(find.byType(TextsScreen), findsOneWidget);
      expect(sent(t.hub, 'p6'), isEmpty);
      await stop(tester);
    });
  });

  group('the opened party', () {
    testWidgets('has Table ready among its buttons, after all the others, and it does what the row does', (
      tester,
    ) async {
      final t = await pumpWaiting(tester);
      await open(tester, 'p2');
      expect(find.byType(TextStrip), findsOneWidget);
      expect(find.text('Text Chen'), findsOneWidget);
      final ready = tester.getRect(key('party-do:ready'));
      for (final other in ['seat', 'called', 'change', 'left', 'no_show', 'tags']) {
        final rect = tester.getRect(key('party-do:$other'));
        expect(rect.top < ready.top || rect.left < ready.left, isTrue, reason: other);
      }
      expect(find.descendant(of: key('party-do:ready'), matching: find.text('Table ready')), findsOneWidget);
      await tapKey(tester, 'party-do:ready');
      expect(sent(t.hub).single['again'], isFalse);
      expect(said(tester, 'party-texted'), startsWith('To Chen: Hi Chen'));
      await stop(tester);
    });

    testWidgets('says what became of the text, and Text again sends one more', (tester) async {
      final t = await pumpWaiting(tester, hub: evening);
      for (final (party, words) in [
        ('p1', 'Ready text delivered 6:57 PM'),
        ('p4', 'New text: $answer'),
        ('p5', 'Ready text failed 6:59 PM: $why'),
      ]) {
        await open(tester, party);
        expect(find.descendant(of: find.byType(TextStrip), matching: find.text(words)), findsOneWidget);
        await tester.tapAt(const Offset(10, 90));
        await tester.pumpAndSettle();
      }
      await open(tester, 'p5'); // it told nobody: this is the first
      expect(find.descendant(of: key('party-do:ready'), matching: find.text('Table ready')), findsOneWidget);
      await tester.tapAt(const Offset(10, 90));
      await tester.pumpAndSettle();

      await open(tester, 'p1');
      expect(find.descendant(of: key('party-do:ready'), matching: find.text('Text again')), findsOneWidget);
      await tapKey(tester, 'party-do:ready');
      expect(sent(t.hub, 'p1').single['again'], isTrue);
      expect(t.hub.textsOf[garcia], hasLength(2));
      expect(find.text('Undo'), findsOneWidget);
      expect(line(tester, 'p1'), 'Garcia  text going out');
      await stop(tester);
    });

    testWidgets('leads to the conversation from its line', (tester) async {
      await pumpWaiting(tester, hub: evening);
      await open(tester, 'p4');
      await tester.tap(find.byType(TextStrip));
      await tester.pumpAndSettle();
      expect(tester.widget<TextsScreen>(find.byType(TextsScreen)).open, '781 555 0143');
      await stop(tester);
    });

    testWidgets('on a small phone its line shows all of a long answer that fits three lines', (tester) async {
      await pumpWaiting(tester, hub: evening, size: const Size(390, 844));
      await open(tester, 'p5');
      final words = find.descendant(of: find.byType(TextStrip), matching: find.text('Ready text failed 6:59 PM: $why'));
      expect(tester.renderObject<RenderParagraph>(words).didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
      // over a check, where a text that comes may move nothing, it is one line as it was
      expect(TextStrip(name: 'Patel', thread: null, onTap: () {}).lines, 1);
      await stop(tester);
    });
  });

  testWidgets('on the smallest phone with large type, Text again is a scroll away', (tester) async {
    final t = await pumpWaiting(tester, hub: evening, size: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('party:p1'));
    await tester.pumpAndSettle();
    await open(tester, 'p1');
    await tester.ensureVisible(key('party-do:ready'));
    await tester.pumpAndSettle();
    expect(tester.getRect(key('party-do:ready')).bottom, lessThanOrEqualTo(568));
    await tapKey(tester, 'party-do:ready');
    expect(sent(t.hub, 'p1').single['again'], isTrue);
    expect(tester.takeException(), isNull);
    await stop(tester);
  });

  testWidgets('the words beside a name can be read in every look (4.5 to 1)', (tester) async {
    final poor = <String>[];
    var seen = 0;
    for (final MapEntry(key: look, value: theme) in looks().entries) {
      final t = await terminal(tester);
      t.hub.clockNow = seven;
      evening(t.hub);
      tester.platformDispatcher.textScaleFactorTestValue = 0.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(look),
          theme: theme,
          home: WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => seven),
        ),
      );
      await tester.pumpAndSettle();
      for (final party in ['p1', 'p4', 'p5', 'p6']) {
        final name = tester.widget<Text>(find.descendant(of: _in(party, PartyName), matching: find.byType(Text)));
        final beside = (name.textSpan! as TextSpan).children!.single as TextSpan;
        final cards = find.ancestor(of: _in(party, PartyName), matching: find.byType(Material));
        final ground = [for (final card in tester.widgetList<Material>(cards)) card.color].nonNulls.first;
        seen++;
        final clear = contrast(beside.style!.color!, ground);
        if (clear < 4.5) poor.add('$look, $party: ${clear.toStringAsFixed(2)}');
      }
      await stop(tester);
    }
    expect(seen, 80, reason: 'four of them in each of the twenty looks');
    expect(poor, isEmpty);
  });

  group('somebody who may not text with guests', () {
    testWidgets('sees what became of the text and nothing the guest wrote, and has no button', (tester) async {
      await pumpWaiting(
        tester,
        who: amy,
        hub: (hub) {
          evening(hub);
          hub.mayText = false;
        },
      );
      expect(line(tester, 'p1'), 'Garcia  text sent 3 min ago · delivered');
      expect(line(tester, 'p4'), 'Nguyen  text sent 2 min ago · read');
      expect(line(tester, 'p6'), 'Rossi');
      expect(find.textContaining(answer), findsNothing);
      for (final party in ['p1', 'p4', 'p2', 'p5', 'p6']) {
        expect(key('party-text:$party'), findsNothing, reason: party);
      }
      await open(tester, 'p4');
      final strip = tester.widget<TextStrip>(find.byType(TextStrip));
      expect((strip.thread, strip.ready!.words), (null, 'Ready text read, sent 6:58 PM'));
      expect(key('party-do:ready'), findsNothing);
      await tester.tap(find.byType(TextStrip));
      await tester.pumpAndSettle();
      expect(find.byType(TextsScreen), findsNothing);
      await tester.tapAt(const Offset(10, 90));
      await tester.pumpAndSettle();
      await open(tester, 'p2'); // nobody told Chen anything: there is nothing to say
      expect(find.byType(TextStrip), findsNothing);
      await stop(tester);
    });

    testWidgets('is shown no guest\'s words on a list kept from somebody who may, while no hub answers', (
      tester,
    ) async {
      final t = await pumpWaiting(tester, hub: evening);
      expect(line(tester, 'p4'), 'Nguyen  “$answer”');
      final kept = await t.api.waitlist(bonus: true);
      await stop(tester);
      t.hub.down = true;
      await openList(tester, t.api, who: amy, texts: false, list: kept);
      expect(key('waitlist-away'), findsOneWidget);
      expect(line(tester, 'p4'), 'Nguyen  text sent 2 min ago · read');
      expect(key('party-text:p4'), findsNothing);
      await open(tester, 'p4');
      expect(find.textContaining(answer), findsNothing);
      await stop(tester);
    });

    testWidgets('the floor map says to the list who may', (tester) async {
      for (final (roles, may) in [
        (['host'], true),
        (['server'], false),
      ]) {
        final t = await pumpFloorWith(
          tester,
          holly,
          parties: two,
          hub: (hub) => hub
            ..textThreads = []
            ..powers = {...hub.powers!, 'texts': roles},
        );
        await tapKey(tester, 'waitlist-open');
        expect(tester.widget<WaitlistScreen>(find.byType(WaitlistScreen)).texts, may, reason: '$roles');
        expect(t.hub.parties, hasLength(2));
        await stop(tester);
      }
    });
  });

  group('nothing moves by itself', () {
    for (final (name, size) in [('a phone', const Size(390, 844)), ('a wide screen', const Size(1100, 800))]) {
      testWidgets('on $name every row and button stays where it is, whatever becomes of a text', (tester) async {
        final t = await pumpWaiting(
          tester,
          size: size,
          hub: (hub) => hub.parties!.insert(
            0,
            Hub.waitParty('p1', 'Garcia', 2, atMs: seven - 31 * minute, quoted: 30, phone: '781 555 0102'),
          ),
        );
        Map<String, Rect> places() => {
          for (final what in [
            for (final party in ['p1', 'p2', 'p3']) ...['party:$party', 'party-seat:$party'],
            'party-text:p1',
            'party-text:p2',
            'party-wait:p2',
          ])
            what: tester.getRect(key(what)),
        };
        final before = places();
        expect(before['party-text:p1']!.size, before['party-text:p2']!.size);
        await tapKey(tester, 'party-text:p2');
        expect(line(tester, 'p2'), startsWith('Chen  text'));
        expect(places(), before, reason: 'going out');
        for (final state in ['sent', 'delivered', 'read', 'failed']) {
          t.hub.textBecame(chen, state, said: state == 'failed' ? why : '');
          await news(tester);
          expect(line(tester, 'p2'), isNot('Chen'), reason: state);
          expect(places(), before, reason: state);
        }
        for (var n = 1; n <= 12; n++) {
          t.hub.guestWrites(chen, 'Could we have ten more minutes? We are still parking the car. ($n)');
        }
        await news(tester);
        expect(button(tester, 'p2').count, '12');
        expect(places(), before, reason: 'the guest wrote');
        t.hub.conversation(
          chen,
          [...t.hub.textsOf[chen]!, Hub.aText('stop', chen, 'STOP', atMs: seven)],
          name: 'Chen',
          stoppedMs: seven,
        );
        await news(tester);
        expect(line(tester, 'p2'), contains('STOP'));
        expect(places(), before, reason: 'STOP');
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('the words beside the name are the longest that fit it, and never cut; beside a long name none', (
      tester,
    ) async {
      var width = 0.0;
      Future<({String line, bool cut, double high})> at(double wide, String name, PartyText? text) async {
        width = wide;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: PartyName(name: name, text: text, nowMs: seven),
              ),
            ),
          ),
        );
        final name_ = find.byType(PartyName);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: name_, matching: find.byType(RichText)),
        );
        return (line: lineOf(tester, name_), cut: paragraph.didExceedMaxLines, high: tester.getSize(name_).height);
      }

      final alone = await at(700, 'Chen', null);
      expect(alone.line, 'Chen');
      for (final (text, forms) in [
        (
          text(state: 'delivered'),
          [
            'Chen  text sent 3 min ago · delivered',
            'Chen  text sent 3 min ago',
            'Chen  text 3 min ago',
            'Chen  text 3 min',
            'Chen',
          ],
        ),
        (
          text(state: 'failed', said: why),
          ['Chen  text not sent: $why', 'Chen  text not sent', 'Chen  not sent', 'Chen'],
        ),
        (text(stopped: true), ['Chen  answered STOP', 'Chen  STOP', 'Chen']),
        (text(state: 'waiting'), ['Chen  text going out', 'Chen']),
      ]) {
        final shown = <String>[];
        for (var wide = 760.0; wide >= 68; wide -= 4) {
          final now = await at(wide, 'Chen', text);
          if (shown.lastOrNull != now.line) shown.add(now.line);
          expect(now.cut, isFalse, reason: '${now.line} at $wide');
          expect(now.high, alone.high, reason: '${now.line} at $wide');
        }
        expect(shown, forms);
      }

      // a guest's own words are cut where the row ends, as far as a few of them still show
      final wrote = text(state: 'read', wrote: answer, unread: 1);
      expect((await at(760, 'Chen', wrote)).cut, isFalse);
      final cut = await at(300, 'Chen', wrote);
      expect((cut.line, cut.cut, cut.high), ('Chen  “$answer”', true, alone.high));
      // (a test has letters of one height alone, so that higher ones do not stretch the line is read off it)
      final drawn = find.descendant(of: find.byType(PartyName), matching: find.byType(RichText));
      expect(tester.widget<RichText>(drawn).strutStyle?.forceStrutHeight, isTrue);
      expect((await at(120, 'Chen', wrote)).line, 'Chen');
      expect((await at(300, 'Bartholomew-Fitzgerald X', text(state: 'sent'))).line, 'Bartholomew-Fitzgerald X');
      await stop(tester);
    });
  });

  testWidgets('the list follows the texts by itself, and news of anything else reads nothing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 't1',
      endpoints: ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final hub = Hub()
      ..clockNow = seven
      ..textThreads = []
      ..parties = two();
    final live = LiveHub(hub);
    final api = PosApi(settings, client: live.client);
    tester.view
      ..physicalSize = const Size(1100, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api.live.start();
    await openList(tester, api);
    live.hello();
    live.beats();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    final asks = hub.waitAsks;
    // a tap and Undo are on the list with their own answers: nothing is read for them
    await tapKey(tester, 'party-text:p2');
    expect((hub.waitAsks, button(tester, 'p2')), (asks, wasTold));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((hub.waitAsks, button(tester, 'p2')), (asks, tells));

    hub.conversation(chen, [told(chen, 'Chen', 0, 'sent')], name: 'Chen'); // another host's tap
    live.changed(topics: ['texts']);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(hub.waitAsks, asks + 1);
    expect(line(tester, 'p2'), 'Chen  text sent just now');
    expect(button(tester, 'p2'), wasTold);
    live.changed(topics: ['notes']);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(hub.waitAsks, asks + 1);

    // whoever read what the guest wrote comes back to a list without the count, whether or not the hub tells
    hub.guestWrites(chen, 'Parking now');
    live.changed(topics: ['texts']);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect((hub.waitAsks, button(tester, 'p2').count), (asks + 2, '1'));
    await tapKey(tester, 'party-text:p2');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect((hub.waitAsks, button(tester, 'p2').count), (asks + 3, null));
    await stop(tester);
    live.close();
    api.dispose();
    await tester.pump();
  });
}
