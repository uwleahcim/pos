import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/guests_report.dart';
import 'package:pos_app/points.dart';
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/points_by_hand_dialog.dart';

import 'guests_report_test.dart' show about, linda, omar, priya, row, sam, year;
import 'guests_report_test.dart' as guests show tapKey;
import 'hub.dart';
import 'points_test.dart' show key, lindaWithPoints, rules, said, yearOfPoints;

/// Points given or taken by hand (docs/points.md, "By hand"; the owner's pick of 2026-11-29 from the Toast
/// comparison): a manager gives a guest points, or takes some away, with a reason and their PIN, and every
/// change is kept in a list. The hub weighs the PIN, does the sum and keeps the change; these tests are
/// about the box under an open guest of the guest list, the PIN it asks for, what it says of a refusal, and
/// the two places the changes are read: under the guest, and all of them together.

const novak = '7815550199';

/// The rules as a hub that takes changes by hand says them with the guest list.
Map<String, dynamic> handRules({bool on = true}) => {...rules(on: on), 'by_hand': Hub.byHand};

int at(int day, [int hour = 16, int minute = 2]) => DateTime(2026, 11, day, hour, minute).millisecondsSinceEpoch;

/// The guest list of `points_test.dart` on a hub that takes changes by hand, with Linda read closely.
Future<Terminal> pumpHand(
  WidgetTester tester, {
  Map<String, dynamic>? guests,
  Size size = const Size(1100, 3600),
  double type = 1,
  bool dark = false,
  void Function(Hub hub)? before,
}) async {
  final t = await terminal(tester);
  t.hub.guests = guests ?? yearOfPoints(by: handRules());
  t.hub.guestDetails = {linda: lindaWithPoints()};
  t.hub.handChanges = [];
  before?.call(t.hub);
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = type;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(const SizedBox()); // a screen from earlier in the test is gone before this one opens
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ThemeData.dark() : null,
      home: GuestsScreen(api: t.api, token: 'tok-admin', device: 't1'),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

/// The box that gives or takes, opened under [phone].
Future<void> openBox(WidgetTester tester, String phone) async {
  if (key('guest-by-hand:$phone').evaluate().isEmpty) await guests.tapKey(tester, 'guest-row:$phone');
  await guests.tapKey(tester, 'guest-by-hand:$phone');
}

Future<void> type(WidgetTester tester, String name, String text) async {
  await tester.enterText(key(name), text);
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String name) async {
  await tester.ensureVisible(key(name));
  await tester.pumpAndSettle();
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// The PIN typed into the box that asks for it: its fourth digit sends it, and no button is pressed.
Future<void> pin(WidgetTester tester, String digits) => type(tester, 'hand-pin', digits);

bool ready(WidgetTester tester) => tester.widget<FilledButton>(key('hand-go')).onPressed != null;

InputDecoration box(WidgetTester tester, String name) => tester.widget<TextField>(key(name)).decoration!;

/// What the PIN's box says under it.
String? pinSays(WidgetTester tester) => box(tester, 'hand-pin').errorText;

void main() {
  group('what the screens read', () {
    test('what one change is held to comes with the rules, and a hub from before it says none', () {
      final held = PointsRules.fromJson({...Hub.pointsOn, 'by_hand': Hub.byHand}).byHand!;
      expect((held.most, held.reasonMax), (10000, 120));
      expect(PointsRules.fromJson(Hub.pointsOn).byHand, isNull);
      expect(PointsRules.fromJson(Hub.pointsSpent).byHand, isNull);
      final other = HandRules.of({'most': 500, 'reason_max': 60})!;
      expect((other.most, other.reasonMax), (500, 60));
      final bare = HandRules.of(<String, dynamic>{})!;
      expect((bare.most, bare.reasonMax), (10000, 120));
      expect(HandRules.of('junk'), isNull);
    });

    test('a change says how many with its sign, and in words', () {
      expect(signedPoints(50), '+50');
      expect(signedPoints(-20), '−20'); // a true minus, as wide as the plus
      expect(signedPoints(-2500), '−2,500');
      final gave = HandChange.fromJson({
        ...Hub.handChange('hand-00000001', linda, 50, 'Sorry for a problem', atMs: at(16)),
        'until': '2027-11-15',
        'gone': false,
      });
      expect(
        (gave.id, gave.phone, gave.points, gave.reason, gave.by),
        ('hand-00000001', linda, 50, 'Sorry for a problem', 'Mike'),
      );
      expect(
        (gave.given, gave.words, gave.until, gave.gone, gave.atMs),
        (true, 'Gave 50 points', DateTime(2027, 11, 15), false, at(16)),
      );
      final took = HandChange.fromJson(Hub.handChange('hand-00000002', linda, -1, 'Given by mistake', atMs: at(16)));
      expect((took.given, took.words, took.until, took.gone), (false, 'Took 1 point', null, false));
      final bare = HandChange.fromJson(const {});
      expect((bare.id, bare.points, bare.reason, bare.by), ('', 0, '', ''));
    });

    test('what the year saw by hand, in one line that says only what there was', () {
      expect(HandTotals.of({'changes': 3, 'given': 60, 'taken': 20})!.words, '3 changes · 60 given · 20 taken');
      expect(HandTotals.of({'changes': 1, 'given': 1500, 'taken': 0})!.words, '1 change · 1,500 given');
      expect(HandTotals.of({'changes': 2, 'given': 0, 'taken': 15})!.words, '2 changes · 15 taken');
      expect(HandTotals.of(null), isNull);
    });

    test('the list of every change is read as the hub sent it, and what is no change is passed over', () {
      final read = HandChanges.fromJson({
        'changes': [
          Hub.handChange('hand-00000002', sam, -5, 'Rung on the wrong number', atMs: at(16)),
          'junk',
          Hub.handChange('hand-00000001', linda, 50, 'Sorry for a problem', by: 'Olive', atMs: at(15)),
        ],
        'given': 50,
        'taken': 5,
        'more': true,
      });
      expect(
        [for (final change in read.changes) (change.phone, change.points, change.by)],
        [(sam, -5, 'Mike'), (linda, 50, 'Olive')],
      );
      expect((read.given, read.taken, read.more), (50, 5, true));
      final none = HandChanges.fromJson(const {'changes': <dynamic>[]});
      expect((none.changes.length, none.given, none.taken, none.more), (0, 0, 0, false));
    });

    test('the guest list offers a change only where there are points and the hub takes one', () {
      final takes = GuestsReport.fromJson({
        ...yearOfPoints(by: handRules()),
        'points_by_hand': {'changes': 2, 'given': 50, 'taken': 5},
      });
      expect(
        (takes.handRules?.most, takes.byHand?.changes, takes.byHand?.given, takes.byHand?.taken),
        (10000, 2, 50, 5),
      );
      // turned off after it was on: what was earned is still theirs, and still a manager's to put right
      expect(GuestsReport.fromJson(yearOfPoints(by: handRules(on: false))).handRules, isNotNull);
      // a hub from before changes by hand, and one where nobody ever set a rate
      final older = GuestsReport.fromJson(yearOfPoints());
      expect((older.handRules, older.byHand), (null, null));
      expect(GuestsReport.fromJson(yearOfPoints(by: {...handRules(), 'ever': false})).handRules, isNull);
      expect(GuestsReport.fromJson(year()).handRules, isNull);
    });

    test('a guest read closely says what was given and taken, the newest first', () {
      final closely = GuestDetail.fromJson({
        ...lindaWithPoints(),
        'points_changes': [
          {...Hub.handChange('hand-00000002', linda, -5, 'Given by mistake', atMs: at(16))},
          {
            ...Hub.handChange('hand-00000001', linda, 50, 'Thank you', atMs: at(12)),
            'until': '2027-11-11',
            'gone': false,
          },
          'junk',
        ],
      });
      expect([for (final change in closely.pointsChanges) change.words], ['Took 5 points', 'Gave 50 points']);
      expect(closely.pointsChanges.last.until, DateTime(2027, 11, 11));
      expect(GuestDetail.fromJson(lindaWithPoints()).pointsChanges, isEmpty);
      // what the restaurant keeps about them is written over the reading, and the changes stay
      final kept = closely.withKept(const GuestKept(phone: linda, note: 'window', tags: ['VIP']));
      expect(kept.pointsChanges, hasLength(2));
    });
  });

  group('the calls', () {
    testWidgets('a change carries the PIN typed for it, the terminal and its own name, and no token', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..guests = yearOfPoints(by: handRules())
        ..guestDetails = {linda: lindaWithPoints()}
        ..handChanges = [];
      final now = await tester.runAsync(
        () => t.api.changePoints(
          '(781) 555-0101',
          points: 50,
          reason: 'Thank you',
          pin: '9999',
          device: 't1',
          id: 'hand-abcdefgh',
        ),
      );
      final (phone, sent) = t.hub.handPosts.single;
      expect(phone, linda); // the digits of the number, however it was written
      expect(sent, {'points': 50, 'reason': 'Thank you', 'pin': '9999', 'device': 't1', 'id': 'hand-abcdefgh'});
      expect(t.hub.guestsAuth, isNull);
      expect(
        (now!.guest.points, now.pointsChanges.single.words, now.pointsChanges.single.by),
        (149, 'Gave 50 points', 'Mike'),
      );
    });

    testWidgets('the list of every change is read with the token of whoever reads the guest list', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..guests = yearOfPoints(by: handRules())
        ..handChanges = [
          Hub.handChange('hand-00000001', linda, 50, 'Sorry for a problem', atMs: at(12)),
          Hub.handChange('hand-00000002', sam, -5, 'Rung on the wrong number', by: 'Olive', atMs: at(16)),
        ];
      final read = await tester.runAsync(() => t.api.pointsByHand('tok-admin'));
      expect((t.hub.handListAsks, t.hub.handListAuth), (1, 'Bearer tok-admin'));
      expect([for (final change in read!.changes) (change.phone, change.points)], [(sam, -5), (linda, 50)]);
      expect((read.given, read.taken, read.more), (50, 5, false));
      // a hub from before it takes "points" for a guest's number and has no such guest: no list, not an error
      t.hub.handChanges = null;
      expect(await tester.runAsync(() => t.api.pointsByHand('tok-admin')), isNull);
    });
  });

  group('under an open guest', () {
    testWidgets('where the hub takes a change, a button stands under the guest\'s points', (tester) async {
      await pumpHand(tester);
      expect(key('guest-by-hand:$linda'), findsNothing); // nothing of it until a guest is open
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(
        find.descendant(of: key('guest-by-hand:$linda'), matching: find.text('Give or take points')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(key('guest-by-hand:$linda')).dy,
        greaterThan(tester.getTopLeft(key('guest-points:$linda')).dy),
      );
      expect(key('guests-by-hand'), findsNothing); // nobody changed anything yet: no word of it at the head
      await stop(tester);
    });

    testWidgets('a hub from before it, or no rate ever set: no button, and the list is the list it was', (
      tester,
    ) async {
      for (final guestsOf in [
        yearOfPoints(),
        yearOfPoints(by: {...handRules(), 'ever': false}),
        year(),
      ]) {
        await pumpHand(tester, guests: guestsOf, before: (hub) => hub.handChanges = null);
        await guests.tapKey(tester, 'guest-row:$linda');
        expect(key('guest-by-hand:$linda'), findsNothing);
        expect(key('guests-by-hand'), findsNothing);
        expect(find.textContaining('by hand', findRichText: true), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('giving: how many and why, then a manager\'s PIN, and the guest has them', (tester) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      expect(find.text('Give or take points'), findsWidgets);
      expect(said(tester, 'hand-has'), 'Linda Chen has 99 points.');
      expect(box(tester, 'hand-points').labelText, 'Points to give');
      expect(said(tester, 'hand-says'), contains('It is kept for good, with the reason and the name of the manager'));
      expect(said(tester, 'hand-says'), contains("Points given count like a check's of today"));
      expect(ready(tester), isFalse);
      await type(tester, 'hand-points', '50');
      expect(box(tester, 'hand-points').helperText, 'They will have 149 points');
      expect(ready(tester), isFalse); // no reason yet: every change is kept with one
      for (final words in PointsByHandDialog.giving) {
        expect(key('hand-why:$words'), findsOneWidget);
      }
      await tap(tester, 'hand-why:Sorry for a problem');
      expect(tester.widget<TextField>(key('hand-reason')).controller!.text, 'Sorry for a problem');
      expect(ready(tester), isTrue);
      expect(t.hub.handPosts, isEmpty);

      await tap(tester, 'hand-go');
      expect(find.byType(PinPrompt), findsOneWidget);
      expect(find.text('Giving 50 points needs a manager. It is kept under their name.'), findsOneWidget);
      expect(t.hub.handPosts, isEmpty); // nothing goes to the hub before a PIN is typed
      await pin(tester, '9999');

      final (phone, sent) = t.hub.handPosts.single;
      expect(phone, linda);
      expect((sent['points'], sent['reason'], sent['pin'], sent['device']), (50, 'Sorry for a problem', '9999', 't1'));
      expect(sent['id'], matches(RegExp(r'^[A-Za-z0-9_-]{8,80}$')));
      expect(find.byType(PinPrompt), findsNothing);
      expect(find.byType(PointsByHandDialog), findsNothing);
      expect(find.text('Linda Chen has 149 points now.'), findsOneWidget);
      // the list was read again, and she with it: the hub's count stands everywhere
      expect(t.hub.guestsAsks, 2);
      expect(t.hub.guestAsks, [linda, linda]);
      expect(row(tester, 'guest-row:$linda').join(' | '), contains('149 points'));
      expect(row(tester, 'guests-points')[1], '212');
      expect(said(tester, 'guest-points:$linda'), startsWith('149 points'));
      expect(row(tester, 'guest-hand:$linda:${sent['id']}'), [
        'Sorry for a problem',
        '+50',
        'Given by Mike · Nov 16 · they count until Nov 15, 2027',
      ]);
      expect(
        find.descendant(of: key('guests-by-hand'), matching: find.text('By hand: 1 change · 50 given')),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('taking away: no more than they have, the oldest first, and the same PIN', (tester) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      await tap(tester, 'hand-take');
      expect(box(tester, 'hand-points').labelText, 'Points to take away');
      expect(said(tester, 'hand-says'), contains('The oldest points go first.'));
      expect(said(tester, 'hand-says'), isNot(contains('Points given count')));
      for (final words in PointsByHandDialog.taking) {
        expect(key('hand-why:$words'), findsOneWidget);
      }
      expect(key('hand-why:Thank you'), findsNothing);
      await type(tester, 'hand-points', '100');
      await tap(tester, 'hand-why:Rung on the wrong number');
      expect(box(tester, 'hand-points').errorText, 'They have 99 points: no more can be taken');
      expect(ready(tester), isFalse);
      await type(tester, 'hand-points', '99');
      expect(box(tester, 'hand-points').helperText, 'They will have no points');
      expect(ready(tester), isTrue);
      await type(tester, 'hand-points', '20');
      expect(box(tester, 'hand-points').helperText, 'They will have 79 points');
      await tap(tester, 'hand-go');
      expect(find.text('Taking 20 points needs a manager. It is kept under their name.'), findsOneWidget);
      await pin(tester, '9999');

      final sent = t.hub.handPosts.single.$2;
      expect((sent['points'], sent['reason']), (-20, 'Rung on the wrong number'));
      expect(find.text('Linda Chen has 79 points now.'), findsOneWidget);
      expect(row(tester, 'guest-hand:$linda:${sent['id']}'), [
        'Rung on the wrong number',
        '−20',
        'Taken by Mike · Nov 16',
      ]);
      expect(
        find.descendant(of: key('guests-by-hand'), matching: find.text('By hand: 1 change · 20 taken')),
        findsOneWidget,
      );
      await stop(tester);
    });

    testWidgets('what is no count and no reason cannot be sent, and the box says why', (tester) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      await type(tester, 'hand-reason', 'Thank you');
      expect(ready(tester), isFalse);
      expect(box(tester, 'hand-points').errorText, isNull); // nothing typed yet is no mistake
      // the line under the box is there before a digit is typed: what it comes to say moves neither the
      // box for the reason nor the buttons (docs/nothing-shifts.md, "Under a box")
      List<Rect> places() => [
        for (final name in ['hand-points', 'hand-reason', 'hand-go']) tester.getRect(key(name)),
      ];
      final before = places();
      await type(tester, 'hand-points', '0');
      expect((box(tester, 'hand-points').errorText, ready(tester)), ('Say how many points', false));
      expect(places(), before);
      await type(tester, 'hand-points', '10001');
      expect((box(tester, 'hand-points').errorText, ready(tester)), ('10,000 at most in one change', false));
      expect(places(), before);
      await type(tester, 'hand-points', '10000');
      expect((box(tester, 'hand-points').errorText, ready(tester)), (null, true));
      expect(places(), before);
      // the box takes digits only: a sign or a fraction never reaches the hub
      await type(tester, 'hand-points', '-1.5');
      expect(tester.widget<TextField>(key('hand-points')).controller!.text, '15');
      // a reason of blanks is none, and one is held to what the hub keeps
      await type(tester, 'hand-reason', '   ');
      expect(ready(tester), isFalse);
      expect(tester.widget<TextField>(key('hand-reason')).maxLength, 120);
      await type(tester, 'hand-reason', '  her   soup was\tcold ');
      expect(ready(tester), isTrue);
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect(t.hub.handPosts.single.$2['reason'], 'her soup was cold'); // on one line, as it is kept
      await stop(tester);
    });

    testWidgets('a PIN the hub does not take is typed again in its own box, and the change is made once', (
      tester,
    ) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      await type(tester, 'hand-points', '50');
      await tap(tester, 'hand-why:Thank you');
      await tap(tester, 'hand-go');

      await pin(tester, '4321'); // nobody's
      expect(pinSays(tester), 'Wrong PIN');
      expect(find.byType(PinPrompt), findsOneWidget);
      await pin(tester, '1111'); // Amy, a server
      expect(pinSays(tester), 'Only a manager can give or take points');
      await pin(tester, '3333'); // Holly, a host
      expect(pinSays(tester), 'Only a manager can give or take points');
      t.hub.handLocked = true;
      await pin(tester, '9999');
      expect(pinSays(tester), 'Too many tries. Wait a minute.');
      expect(t.hub.handChanges, isEmpty);
      expect(t.hub.guestsAsks, 1);
      expect(find.byType(PointsByHandDialog), findsOneWidget);

      t.hub.handLocked = false;
      await pin(tester, '9999');
      expect(find.byType(PinPrompt), findsNothing);
      expect(find.byType(PointsByHandDialog), findsNothing);
      expect(t.hub.pins, ['4321', '1111', '3333', '9999', '9999']);
      // every try named the one change: whichever of them the hub took, it is made once
      expect({for (final (_, sent) in t.hub.handPosts) sent['id']}, hasLength(1));
      expect(t.hub.handChanges!.single['by'], 'Mike');
      expect(find.text('Linda Chen has 149 points now.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what the hub refuses is said in its words, with what was typed still there', (tester) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      await tap(tester, 'hand-take');
      await type(tester, 'hand-points', '60');
      await type(tester, 'hand-reason', 'Given by mistake');
      // she spent some at a table since this screen read her: the hub counts 40 now
      (t.hub.guestDetails[linda]!['guest'] as Map)['points'] = 40;
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect(find.byType(PinPrompt), findsNothing); // not about the PIN: it is put right in the box behind
      expect(said(tester, 'hand-problem'), 'Linda Chen has 40 points: no more than that can be taken.');
      expect(tester.widget<TextField>(key('hand-points')).controller!.text, '60');
      expect(tester.widget<TextField>(key('hand-reason')).controller!.text, 'Given by mistake');
      expect((t.hub.handChanges!.length, t.hub.guestsAsks), (0, 1));
      // typed again, the refusal is gone, and it is another change that goes to the hub
      await type(tester, 'hand-points', '40');
      expect(key('hand-problem'), findsNothing);
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect(find.byType(PointsByHandDialog), findsNothing);
      expect([for (final (_, sent) in t.hub.handPosts) sent['points']], [-60, -40]);
      expect(t.hub.handPosts.first.$2['id'], isNot(t.hub.handPosts.last.$2['id']));
      expect(find.text('Linda Chen has no points now.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('the hub refuses for a reason of its own, or does not answer: nothing is changed here', (tester) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      await type(tester, 'hand-points', '50');
      await tap(tester, 'hand-why:Thank you');
      t.hub.refuseHand = (
        409,
        'points_off',
        'Nobody earns points here yet: set how many a dollar earns under Location, Points, first.',
      );
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect(said(tester, 'hand-problem'), startsWith('Nobody earns points here yet'));
      expect(t.hub.pins, isEmpty); // the hub said so before it weighed any PIN

      t.hub
        ..refuseHand = null
        ..handDown = true;
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect(
        said(tester, 'hand-problem'),
        'The hub is not answering. Try again: sent again as it stands, the change is made once.',
      );
      expect((t.hub.handChanges!.length, t.hub.guestsAsks), (0, 1));

      // sent again as it stands, under the name it had: a hub that kept it the first time makes it once
      t.hub.handDown = false;
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      final ids = [for (final (_, sent) in t.hub.handPosts) sent['id']];
      expect(ids, hasLength(3));
      expect(ids.toSet(), hasLength(1));
      expect(t.hub.handChanges, hasLength(1));
      expect(find.text('Linda Chen has 149 points now.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Cancel, in either box, changes nothing and asks the hub nothing', (tester) async {
      final t = await pumpHand(tester);
      await openBox(tester, linda);
      await type(tester, 'hand-points', '50');
      await tap(tester, 'hand-why:Thank you');
      await tap(tester, 'hand-go');
      await tester.tap(find.descendant(of: find.byType(PinPrompt), matching: find.text('Cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(PinPrompt), findsNothing);
      expect(find.byType(PointsByHandDialog), findsOneWidget); // back in the box, with what was typed
      expect(tester.widget<TextField>(key('hand-points')).controller!.text, '50');
      await tap(tester, 'hand-cancel');
      expect(find.byType(PointsByHandDialog), findsNothing);
      expect((t.hub.handPosts.length, t.hub.pins.length, t.hub.guestsAsks), (0, 0, 1));
      expect(key('guest-points-changed'), findsNothing);
      expect(said(tester, 'guest-points:$linda'), startsWith('99 points'));
      await stop(tester);
    });

    testWidgets('a guest with no points can be given some, and has none to take', (tester) async {
      final t = await pumpHand(
        tester,
        before: (hub) => hub.guestDetails[omar] = {
          ...lindaWithPoints(),
          'guest': {...(yearOfPoints()['guests'] as List).first as Map},
          'latest': <Map<String, dynamic>>[],
          'points_next': null,
        },
      );
      await openBox(tester, omar);
      expect(said(tester, 'hand-has'), 'Omar Haddad has no points now.');
      await tap(tester, 'hand-take');
      await type(tester, 'hand-points', '5');
      await tap(tester, 'hand-why:Given by mistake');
      expect((box(tester, 'hand-points').errorText, ready(tester)), ('They have no points to take', false));
      await tap(tester, 'hand-give');
      expect(box(tester, 'hand-points').helperText, 'They will have 5 points');
      // the reason typed for taking is not the reason for giving: it is typed over
      await tap(tester, 'hand-why:A visit that was not counted');
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect((t.hub.handPosts.single.$1, t.hub.handPosts.single.$2['points']), (omar, 5));
      expect(find.text('Omar Haddad has 5 points now.'), findsOneWidget);
      expect(said(tester, 'guest-points:$omar'), startsWith('5 points'));
      await stop(tester);
    });

    testWidgets('what was given and taken before stands under the guest, the newest first', (tester) async {
      await pumpHand(
        tester,
        before: (hub) => hub.guestDetails[linda] = {
          ...lindaWithPoints(),
          'points_changes': [
            {...Hub.handChange('hand-00000003', linda, -10, 'Given by mistake', by: 'Olive', atMs: at(15))},
            {
              ...Hub.handChange('hand-00000002', linda, 10, 'Thank you', by: 'Olive', atMs: at(15)),
              'until': '2027-11-14',
              'gone': false,
            },
            {
              ...Hub.handChange(
                'hand-00000001',
                linda,
                25,
                'Sorry for a problem',
                by: '',
                atMs: DateTime(2025, 11, 20, 19).millisecondsSinceEpoch,
              ),
              'until': '2025-12-19',
              'gone': true,
            },
          ],
        },
      );
      await guests.tapKey(tester, 'guest-row:$linda');
      expect(row(tester, 'guest-hand:$linda:hand-00000003'), ['Given by mistake', '−10', 'Taken by Olive · Nov 15']);
      expect(row(tester, 'guest-hand:$linda:hand-00000002'), [
        'Thank you',
        '+10',
        'Given by Olive · Nov 15 · they count until Nov 14, 2027',
      ]);
      // one from last year, by nobody the hub names now, whose points count no more: it is still said
      expect(row(tester, 'guest-hand:$linda:hand-00000001'), [
        'Sorry for a problem',
        '+25',
        'Given by a manager · Nov 20, 2025 · they count no more',
      ]);
      final tops = [
        for (final id in ['hand-00000003', 'hand-00000002', 'hand-00000001'])
          tester.getTopLeft(key('guest-hand:$linda:$id')).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      await stop(tester);
    });

    testWidgets('a tagged guest who has not ordered yet can be given points too', (tester) async {
      final novakRow = Hub.taggedRow(novak, 'Novak', ['VIP']);
      final t = await pumpHand(
        tester,
        guests: {
          ...yearOfPoints(by: handRules()),
          'tags': [
            {'tag': 'VIP', 'guests': 0},
          ],
          'tagged': [novakRow],
        },
        before: (hub) => hub.guestDetails[novak] = {
          ...about(),
          'guest': {...novakRow},
          'tags_by': 'Mike',
          'tags_ms': at(14),
          'latest': <Map<String, dynamic>>[],
        },
      );
      await guests.tapKey(tester, 'guest-row:$novak');
      expect(key('guest-points:$novak'), findsNothing); // no points and no visit: nothing to say of them yet
      await openBox(tester, novak);
      expect(said(tester, 'hand-has'), 'Novak has no points now.');
      await type(tester, 'hand-points', '100');
      await type(tester, 'hand-reason', 'A welcome from the owner');
      await tap(tester, 'hand-go');
      await pin(tester, '9999');
      expect((t.hub.handPosts.single.$1, t.hub.handPosts.single.$2['points']), (novak, 100));
      expect(find.text('Novak has 100 points now.'), findsOneWidget);
      expect(said(tester, 'guest-points:$novak'), startsWith('100 points'));
      expect(row(tester, 'guest-hand:$novak:${t.hub.handPosts.single.$2['id']}').take(2), [
        'A welcome from the owner',
        '+100',
      ]);
      await stop(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('on a small phone with large type the box is whole (${dark ? 'dark' : 'light'})', (tester) async {
        final t = await pumpHand(tester, size: const Size(320, 640), type: 1.3, dark: dark);
        await guests.tapKey(tester, 'guest-row:$linda');
        expect(tester.takeException(), isNull);
        await guests.tapKey(tester, 'guest-by-hand:$linda');
        expect(tester.takeException(), isNull);
        await tap(tester, 'hand-take');
        await type(tester, 'hand-points', '120');
        expect(box(tester, 'hand-points').errorText, 'They have 99 points: no more can be taken');
        expect(tester.takeException(), isNull);
        await type(tester, 'hand-points', '20');
        await tap(tester, 'hand-why:Rung on the wrong number');
        for (final name in ['hand-cancel', 'hand-go']) {
          final button = tester.getRect(key(name));
          expect(button.left >= 0 && button.right <= 320, isTrue, reason: name);
        }
        await tap(tester, 'hand-go');
        expect(tester.takeException(), isNull);
        await pin(tester, '9999');
        expect(t.hub.handPosts.single.$2['points'], -20);
        expect(find.byType(PointsByHandDialog), findsNothing);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }
  });

  group('every change, read together', () {
    List<Map<String, dynamic>> three() => [
      Hub.handChange('hand-00000001', linda, 50, 'Sorry for a problem', atMs: at(12, 19, 40)),
      Hub.handChange('hand-00000002', sam, 30, 'A visit that was not counted', by: 'Olive', atMs: at(14, 12, 5)),
      Hub.handChange('hand-00000003', '7815550177', -20, 'Rung on the wrong number', atMs: at(16, 15, 30)),
    ];

    Future<Terminal> pumpThree(
      WidgetTester tester, {
      Size size = const Size(1100, 3600),
      double type = 1,
      bool dark = false,
    }) => pumpHand(
      tester,
      size: size,
      type: type,
      dark: dark,
      guests: {
        ...yearOfPoints(by: handRules()),
        'points_by_hand': {'changes': 3, 'given': 80, 'taken': 20},
      },
      before: (hub) => hub.handChanges = three(),
    );

    testWidgets('the head of the guest list says what the year saw, and a tap reads every change', (tester) async {
      final t = await pumpThree(tester);
      expect(
        find.descendant(of: key('guests-by-hand'), matching: find.text('By hand: 3 changes · 80 given · 20 taken')),
        findsOneWidget,
      );
      expect(t.hub.handListAsks, 0); // not read until somebody asks
      await guests.tapKey(tester, 'guests-by-hand');
      expect(find.byType(PointsByHandScreen), findsOneWidget);
      expect(find.text('Points by hand'), findsOneWidget);
      expect((t.hub.handListAsks, t.hub.handListAuth), (1, 'Bearer tok-admin'));
      expect(said(tester, 'hand-list-total'), '3 changes · 80 given · 20 taken');
      // the newest first; a guest by the name the list has, with the number under it
      expect(row(tester, 'hand-change:hand-00000003'), [
        '781 555 0177',
        'Rung on the wrong number',
        'Mike · Nov 16, 3:30 PM',
        '−20',
      ]);
      expect(row(tester, 'hand-change:hand-00000002'), [
        '781 555 0104',
        'A visit that was not counted',
        'Olive · Nov 14, 12:05 PM',
        '+30',
      ]);
      expect(row(tester, 'hand-change:hand-00000001'), [
        'Linda Chen',
        'Sorry for a problem',
        '781 555 0101 · Mike · Nov 12, 7:40 PM',
        '+50',
      ]);
      final tops = [
        for (final id in ['hand-00000003', 'hand-00000002', 'hand-00000001'])
          tester.getTopLeft(key('hand-change:$id')).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(said(tester, 'hand-list-note'), contains('A change is never altered or taken out'));
      expect(said(tester, 'hand-list-note'), isNot(contains('Only the newest')));
      // read only: nothing on it gives, takes or takes out
      expect(find.byType(TextField), findsNothing);
      expect(key('hand-go'), findsNothing);
      expect(t.hub.handPosts, isEmpty);
      await stop(tester);
    });

    testWidgets('a change of the year before says its year, by the last day the guest list reads', (tester) async {
      // the hub's day, not the day of the device or of whoever runs this test
      await pumpHand(
        tester,
        guests: {
          ...yearOfPoints(by: handRules()),
          'first': '2026-01-06',
          'last': '2027-01-05',
          'points_by_hand': {'changes': 3, 'given': 80, 'taken': 20},
        },
        before: (hub) => hub.handChanges = three(),
      );
      await guests.tapKey(tester, 'guests-by-hand');
      expect(row(tester, 'hand-change:hand-00000003')[2], 'Mike · Nov 16, 2026, 3:30 PM');
      await stop(tester);
    });

    testWidgets('read again, it says what was changed since; a list the hub cut says so', (tester) async {
      final t = await pumpThree(tester);
      await guests.tapKey(tester, 'guests-by-hand');
      t.hub
        ..handChanges!.add(Hub.handChange('hand-00000004', priya, 5, 'Thank you', atMs: at(16, 15, 45)))
        ..handMore = true;
      await tap(tester, 'hand-list-refresh');
      expect(t.hub.handListAsks, 2);
      expect(said(tester, 'hand-list-total'), '4 changes · 85 given · 20 taken');
      expect(row(tester, 'hand-change:hand-00000004').first, 'Priya Patel');
      expect(said(tester, 'hand-list-note'), endsWith('Only the newest are shown.'));
      await stop(tester);
    });

    testWidgets('nobody changed anything, the hub refuses, or it is a hub from before: each says so', (tester) async {
      final t = await terminal(tester);
      t.hub
        ..guests = yearOfPoints(by: handRules())
        ..handChanges = [];
      Future<void> open() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            home: PointsByHandScreen(api: t.api, token: 'tok-admin'),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      expect(said(tester, 'hand-list-total'), 'Nobody gave or took points by hand in the last 12 months.');
      expect(key('hand-list-error'), findsNothing);

      t.hub.refuseHandList = 401;
      await open();
      expect(said(tester, 'hand-list-error'), "The manager's hour here is over: go back and open Location again.");
      expect(key('hand-list'), findsNothing);
      // and it is asked again when somebody says so
      t.hub
        ..refuseHandList = null
        ..handChanges = three();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(said(tester, 'hand-list-total'), '3 changes · 80 given · 20 taken');
      expect(row(tester, 'hand-change:hand-00000001').first, '781 555 0101'); // no list to name her by here

      t.hub.handChanges = null;
      await open();
      expect(
        said(tester, 'hand-list-error'),
        'This hub is older than points by hand. Update the hub to see them here.',
      );
      await stop(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('on a small phone with large type every change is whole (${dark ? 'dark' : 'light'})', (
        tester,
      ) async {
        await pumpThree(tester, size: const Size(320, 640), type: 1.3, dark: dark);
        expect(tester.takeException(), isNull);
        final head = tester.getRect(key('guests-by-hand'));
        expect(head.left >= 0 && head.right <= 320, isTrue);
        await guests.tapKey(tester, 'guests-by-hand');
        expect(tester.takeException(), isNull);
        for (final id in ['hand-00000003', 'hand-00000002', 'hand-00000001']) {
          final line = tester.getRect(key('hand-change:$id'));
          expect(line.left >= 0 && line.right <= 320, isTrue, reason: id);
        }
        expect(row(tester, 'hand-change:hand-00000001').last, '+50');
        await stop(tester);
      });
    }
  });
}
