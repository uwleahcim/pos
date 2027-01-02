import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/guests_report.dart';
import 'package:pos_app/screens/guests_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/under_a_box.dart';

import 'guest_tags_test.dart' show keeps, lindaTagged, problem, openBox, tapIn;
import 'guests_before_test.dart' show nora, pumpWithBefore, withBefore;
import 'guests_report_test.dart' show about, chip, linda, listed, ms, priya, row, tapKey;
import 'guests_tagged_test.dart' show novak, pumpWithTagged, shown, withTagged;
import 'hub.dart';
import 'points_test.dart' show yearOfPoints;
import 'powers_test.dart' show pumpMenu, typePin;

/// A guest's name, e-mail and address, typed by a manager in the guest list (docs/guest-list.md, "A guest's
/// name, e-mail and address"), a guest typed in by hand, the list by name, and the way to the list from the
/// home screen. The hub keeps what is typed and says what stands; these tests are about the screen saying
/// what the hub said, the box sending what was changed and nothing else, and the list having at once what
/// the hub kept. Every guest here is made up.

const ana = '7815550160';

/// The year of `guests_tagged_test.dart` on a hub that keeps what is typed about a guest.
Map<String, dynamic> typedYear() => Hub.typing(withTagged());

/// Linda read closely on that hub: her e-mail address is her latest order's, and her address is one Mike
/// typed on the 12th.
Map<String, dynamic> lindaReached() => {
  ...lindaTagged(),
  'email': 'linda@example.com',
  'address': '12 Elm St, Winchester, MA 01890',
  'typed': {
    'address': {'said': '12 Elm St, Winchester, MA 01890', 'by': 'Mike', 'at_ms': ms(2026, 11, 12)},
  },
};

Future<Terminal> pumpTyping(
  WidgetTester tester, {
  Size size = const Size(1100, 3600),
  ThemeData? theme,
  double scale = 1,
  void Function(Hub hub)? before,
}) async {
  final t = await terminal(tester);
  final answer = typedYear();
  t.hub.guests = answer;
  t.hub.guestDetails = {
    linda: lindaReached(),
    for (final row in (answer['tagged'] as List).cast<Map<String, dynamic>>())
      row['phone'] as String: {
        ...about(),
        'guest': {...row},
        'note_by': '',
        'note_ms': null,
        'tags_by': 'Mike',
        'tags_ms': ms(2026, 11, 14),
        'latest': <Map<String, dynamic>>[],
      },
  };
  t.hub.guestTyped[linda] = {
    'address': {'said': '12 Elm St, Winchester, MA 01890', 'by': 'Mike', 'at_ms': ms(2026, 11, 12)},
  };
  before?.call(t.hub);
  tester.view.physicalSize = size;
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: GuestsScreen(api: t.api, token: 'tok-admin'),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

String said(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

bool there(String key) => find.byKey(ValueKey(key)).evaluate().isNotEmpty;

String box(WidgetTester tester, String key) => tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

Future<void> type(WidgetTester tester, String key, String words) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.enterText(find.byKey(ValueKey(key)), words);
  await tester.pumpAndSettle();
}

bool canSave(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const ValueKey('guest-edit-save'))).onPressed != null;

void main() {
  setUp(KeptRoom.forget);

  group('what the list reads', () {
    test('a hub that keeps what is typed says how long each thing may be; an older one says none', () {
      final report = GuestsReport.fromJson(typedYear());
      expect((report.types, report.nameMax, report.emailMax, report.addressMax), (true, 60, 254, 200));
      final older = GuestsReport.fromJson(withTagged());
      expect((older.types, older.nameMax, older.emailMax, older.addressMax), (false, 60, 254, 200));
      expect(report.at(linda)?.name, 'Linda Chen');
      expect(report.at(novak)?.name, 'Novak');
      expect(report.at(ana), isNull);
    });

    test('a number typed in by hand is listed with the tagged, though it carries no tag', () {
      final answer = typedYear();
      (answer['tagged'] as List).add({...Hub.taggedRow(ana, 'Ana Novak', []), 'typed': true});
      (answer['tagged'] as List).add(Hub.taggedRow('7815550161', 'Nobody', [])); // neither tagged nor typed
      final report = GuestsReport.fromJson(answer);
      expect([for (final guest in report.tagged) guest.called], ['Novak', 'Zed', '781 555 0197', 'Ana Novak']);
      final typed = report.at(ana)!;
      expect((typed.typed, typed.ordered, typed.before), (true, false, false));
      expect(typed.tags, isEmpty);
      expect(report.at(novak)!.typed, isFalse);
      expect(report.shown, 9);
    });

    test('a guest read closely says how they are reached, and which of it a manager typed', () {
      final detail = GuestDetail.fromJson(lindaReached());
      final reached = detail.reached!;
      expect((reached.email, reached.address), ('linda@example.com', '12 Elm St, Winchester, MA 01890'));
      expect(reached.by('email'), isNull); // her order's
      expect((reached.by('address')!.by, reached.by('address')!.atMs), ('Mike', ms(2026, 11, 12)));
      expect(reached.by('name'), isNull);
      // a box that was emptied is kept as nothing, and is nobody's word for anything
      final emptied = GuestReached.of({
        'email': '',
        'address': '',
        'typed': {
          'email': {'said': '', 'by': 'Mike', 'at_ms': 5},
          'what': 'words',
        },
      })!;
      expect((emptied.by('email'), emptied.typed['email']!.by, emptied.typed.length), (null, 'Mike', 1));
      // a hub older than this says none of it
      expect(GuestDetail.fromJson(lindaTagged()).reached, isNull);
    });

    test('what the hub kept says the guest as the list has them now, where it says', () {
      final kept = GuestKept.fromJson({
        'phone': ana,
        'note': '',
        'tags': <String>[],
        'guest': {...Hub.taggedRow(ana, 'Ana Novak', []), 'typed': true},
        'email': 'ana@example.com',
        'address': '',
        'typed': {
          'name': {'said': 'Ana Novak', 'by': 'Mike', 'at_ms': 7},
        },
      });
      expect((kept.saysGuest, kept.guest!.name, kept.guest!.typed), (true, 'Ana Novak', true));
      expect((kept.reached!.email, kept.reached!.by('name')!.by), ('ana@example.com', 'Mike'));
      // nobody at this number any more: said, and not the same as not saying
      final gone = GuestKept.fromJson({'phone': ana, 'guest': null, 'typed': <String, dynamic>{}});
      expect((gone.saysGuest, gone.guest), (true, null));
      final older = GuestKept.fromJson({'phone': ana, 'note': 'x', 'tags': <String>[]});
      expect((older.saysGuest, older.guest, older.reached), (false, null, null));
    });

    test('the list after the hub kept a name: the guest is called it at once, wherever they stand', () {
      final report = GuestsReport.fromJson(Hub.typing(withBefore()));
      Guest whole(Guest was, String name) => Guest.fromJson({
        'phone': was.phone,
        'name': name,
        'tags': was.tags,
        'visits': was.visits,
        'spent': was.spent,
        'last': '2026-11-14',
        'first': '2026-03-02',
        if (was.before) 'orders_before': was.ordersBefore,
        'typed': true,
      });
      GuestKept naming(String phone, String name) {
        final was = report.at(phone)!;
        return GuestKept(phone: phone, note: was.note, tags: was.tags, guest: whole(was, name), saysGuest: true);
      }

      // one who ordered
      var after = report.withKept(naming(linda, 'Linda Park'));
      expect((after.at(linda)!.name, after.at(linda)!.visits, after.guests.length), ('Linda Park', 5, 5));
      expect((after.tagged.length, after.before.length), (report.tagged.length, report.before.length));
      expect(identical(after.before, report.before), isTrue); // the thousands are not gone through
      // one tagged with no order
      after = report.withKept(naming(novak, 'Ana Novak'));
      expect([for (final guest in after.tagged) guest.called], ['Ana Novak', 'Zed', '781 555 0197']);
      // a customer from before with no tag stays among them, where they stood
      after = report.withKept(naming(nora, 'Nora Quist-Hale'));
      expect(after.before[1].name, 'Nora Quist-Hale');
      expect((after.before.length, after.tagged.length), (report.before.length, report.tagged.length));
      expect(after.before[1].typed, isTrue);
    });

    test('a guest typed in is put in the list, and one nothing stands about any more is out of it', () {
      final report = GuestsReport.fromJson(typedYear());
      final typedIn = GuestKept(
        phone: ana,
        guest: Guest.fromJson({...Hub.taggedRow(ana, 'Ana Novak', []), 'typed': true}),
        saysGuest: true,
      );
      final after = report.withKept(typedIn);
      expect([for (final guest in after.tagged) guest.called], ['Novak', 'Zed', '781 555 0197', 'Ana Novak']);
      expect((after.shown, after.at(ana)!.typed), (report.shown + 1, true));
      expect(after.tags.map((tag) => '${tag.tag} ${tag.guests}'), report.tags.map((tag) => '${tag.tag} ${tag.guests}'));
      // their name emptied, and they carry no tag: the hub says the list has nobody there
      final gone = after.withKept(const GuestKept(phone: ana, saysGuest: true));
      expect((gone.at(ana), gone.shown), (null, report.shown));
      // but a tag keeps them, typed or not
      final tagged = after.withKept(
        GuestKept(
          phone: ana,
          tags: const ['VIP'],
          guest: Guest.fromJson(Hub.taggedRow(ana, '', ['VIP'])),
          saysGuest: true,
        ),
      );
      expect(tagged.at(ana)!.tags, ['VIP']);
      expect(tagged.at(ana)!.typed, isFalse);
      // a hub that does not say the guest (the note and the tags alone were written): as it always was
      final plain = report.withKept(const GuestKept(phone: novak, tags: []));
      expect(plain.at(novak), isNull);
      expect(report.withKept(const GuestKept(phone: novak, tags: ['VIP'])).at(novak)!.name, 'Novak');
    });

    test('by name the list is the alphabet, whoever ordered, and the numbers nobody named come last', () {
      final report = GuestsReport.fromJson(typedYear());
      expect(
        [for (final guest in sortedGuests(report.everyone, GuestSort.name)) guest.called],
        ['Linda Chen', 'Novak', 'Omar Haddad', 'Priya Patel', 'Tess Moreau', 'Zed', '781 555 0104', '781 555 0197'],
      );
      Guest one(String phone, String name) =>
          Guest(phone: phone, name: name, last: DateTime(2026), first: DateTime(2026));
      final same = [one('3', 'beth'), one('2', 'Adam'), one('1', 'adam'), one('4', '')];
      expect([for (final guest in sortedGuests(same, GuestSort.name)) guest.phone], ['1', '2', '3', '4']);
    });
  });

  group('an open guest', () {
    testWidgets('says their e-mail address and their address, and who typed what was typed', (tester) async {
      final t = await pumpTyping(tester);
      await tapKey(tester, 'guest-row:$linda');
      expect(find.text('Name, e-mail and address'), findsOneWidget);
      expect(said(tester, 'guest-email:$linda'), 'E-mail: linda@example.com');
      expect(said(tester, 'guest-address:$linda'), 'Address: 12 Elm St, Winchester, MA 01890 (typed by Mike, Nov 12)');
      expect(there('guest-name:$linda'), isFalse); // her name is her order's
      expect(said(tester, 'guest-since:$linda'), contains('12 orders in all'));
      expect(
        find.descendant(of: find.byKey(ValueKey('guest-edit:$linda')), matching: find.text('Edit guest')),
        findsOne,
      );
      // a guest the hub says nothing of: no line about it
      await tapKey(tester, 'guest-row:$novak');
      expect((there('guest-email:$novak'), there('guest-address:$novak')), (false, false));
      expect(find.text('Name, e-mail and address'), findsOneWidget); // (Linda's)
      expect(t.hub.guestAsks, [linda, novak]);
    });

    testWidgets('how they are reached comes under every button of theirs, and moves none', (tester) async {
      final held = Completer<void>();
      await pumpTyping(
        tester,
        before: (hub) => hub
          ..guestHeld = held
          ..guestDetails[priya] = {
            ...about(),
            'guest': (hub.guests!['guests'] as List).cast<Map<String, dynamic>>().firstWhere(
              (row) => row['phone'] == priya,
            ),
            'latest': <Map<String, dynamic>>[],
            'email': 'priya@example.com',
            'address': '9 Main St, Winchester, MA 01890',
          },
      );
      // a hub that takes its time: the guest opens with what the list knows of them
      await tester.tap(find.byKey(ValueKey('guest-row:$priya')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final edit = find.byKey(ValueKey('guest-edit:$priya'));
      final before = tester.getRect(edit);
      // the boxes start with what the hub has of the guest: the button waits for it, and says the same
      expect(tester.widget<TextButton>(edit).onPressed, isNull);
      held.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(edit).onPressed, isNotNull);
      expect(tester.getRect(edit), before);
      expect(tester.getRect(find.byKey(ValueKey('guest-email:$priya'))).top, greaterThan(before.bottom));
      expect(tester.getRect(find.byKey(ValueKey('guest-address:$priya'))).top, greaterThan(before.bottom));
    });

    testWidgets('a guest the hub could not read closely is still tagged and noted, as before', (tester) async {
      final t = await pumpTyping(tester, before: (hub) => hub.refuseGuest = 500);
      await tapKey(tester, 'guest-row:$linda');
      expect(there('guest-error:$linda'), isTrue);
      await openBox(tester, linda);
      expect((there('guest-name-words'), there('guest-note-words')), (false, true));
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub), [
        [
          linda,
          {
            'note': 'Allergic to peanuts',
            'tags': ['VIP', 'Catering client'],
          },
        ],
      ]);
    });
  });

  group('the box', () {
    testWidgets('starts with what the hub has, and sends only the box that was changed', (tester) async {
      final t = await pumpTyping(tester);
      await openBox(tester, linda);
      expect(box(tester, 'guest-name-words'), 'Linda Chen');
      expect(box(tester, 'guest-email-words'), 'linda@example.com');
      expect(box(tester, 'event-address'), '12 Elm St');
      expect((box(tester, 'event-address:city'), box(tester, 'event-address:zip')), ('Winchester', '01890'));
      await type(tester, 'guest-email-words', ' linda.park@example.com ');
      await tapIn(tester, 'guest-edit-save');
      expect(find.byType(AlertDialog), findsNothing);
      expect(keeps(t.hub), [
        [
          linda,
          {
            'note': 'Allergic to peanuts',
            'tags': ['VIP', 'Catering client'],
            'details': {'email': 'linda.park@example.com'},
          },
        ],
      ]);
      // what the hub kept stands at once, with who typed it; the list was not read again
      expect(said(tester, 'guest-email:$linda'), 'E-mail: linda.park@example.com (typed by Mike, Nov 16)');
      expect(said(tester, 'guest-address:$linda'), contains('12 Elm St'));
      expect(t.hub.guestsAsks, 1);
      expect(t.hub.guestAsks, [linda]);
      expect(listed(tester).first, 'Omar Haddad');
    });

    testWidgets('nothing changed in the boxes: the note and the tags alone are written, as ever', (tester) async {
      final t = await pumpTyping(tester);
      await openBox(tester, linda);
      await type(tester, 'guest-note-words', 'No peanuts');
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub), [
        [
          linda,
          {
            'note': 'No peanuts',
            'tags': ['VIP', 'Catering client'],
          },
        ],
      ]);
      // and what the hub said of how she is reached is still said
      expect(said(tester, 'guest-email:$linda'), 'E-mail: linda@example.com');
    });

    testWidgets('a name typed is what the list calls them at once, and it says who typed it', (tester) async {
      final t = await pumpTyping(tester);
      await openBox(tester, linda);
      await type(tester, 'guest-name-words', 'Linda  Park');
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub).single[1], containsPair('details', {'name': 'Linda Park'}));
      expect(listed(tester), contains('Linda Park'));
      expect(listed(tester), isNot(contains('Linda Chen')));
      expect(said(tester, 'guest-name:$linda'), 'Name: Linda Park (typed by Mike, Nov 16)');
      expect(row(tester, 'guest-row:$linda'), containsAll(['Linda Park', r'$109.65']));
      // found by it, and the next box starts with it
      await type(tester, 'guests-find', 'park');
      expect(listed(tester), ['Linda Park']);
      await openBox(tester, linda);
      expect(box(tester, 'guest-name-words'), 'Linda Park');
    });

    testWidgets('an emptied box is sent as nothing, and the line about it goes', (tester) async {
      final t = await pumpTyping(tester);
      await openBox(tester, linda);
      for (final part in ['event-address', 'event-address:city', 'event-address:zip']) {
        await type(tester, part, '');
      }
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub).single[1], containsPair('details', {'address': ''}));
      expect(there('guest-address:$linda'), isFalse);
      expect(said(tester, 'guest-email:$linda'), 'E-mail: linda@example.com');
      expect(t.hub.guestTyped[linda]!['address'], containsPair('said', ''));
    });

    testWidgets('what the hub will not keep is said in the box, which stays with what was typed', (tester) async {
      final t = await pumpTyping(tester);
      await openBox(tester, linda);
      await type(tester, 'guest-email-words', 'linda at example');
      await tapIn(tester, 'guest-edit-save');
      expect(problem(tester), 'That is not an e-mail address.');
      expect(box(tester, 'guest-email-words'), 'linda at example');
      await type(tester, 'guest-email-words', 'linda@example.com');
      await type(tester, 'guest-name-words', '4111 1111 1111 1111');
      await tapIn(tester, 'guest-edit-save');
      expect(problem(tester), 'That looks like a payment card number. The POS keeps none: take it out.');
      expect(t.hub.guestTyped[linda]!.keys, ['address']); // nothing of either try was kept
      expect(listed(tester), contains('Linda Chen'));
    });

    testWidgets('a hub older than this has the tags and the note in it, and nothing else', (tester) async {
      await pumpWithTagged(tester);
      expect(there('guests-add'), isFalse);
      await tapKey(tester, 'guest-row:$novak');
      expect(find.text('Change tags and note'), findsOneWidget);
      await openBox(tester, novak);
      expect((there('guest-name-words'), there('guest-email-words'), there('event-address')), (false, false, false));
      expect(there('guest-note-words'), isTrue);
    });

    testWidgets('a customer from before this POS is named and reached like anybody', (tester) async {
      final t = await pumpWithBefore(tester, guests: Hub.typing(withBefore()));
      await openBox(tester, nora);
      expect(box(tester, 'guest-name-words'), 'Nora Quist');
      await type(tester, 'guest-name-words', 'Nora Quist-Hale');
      await type(tester, 'guest-email-words', 'nora@example.com');
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub).single[1], containsPair('details', {'name': 'Nora Quist-Hale', 'email': 'nora@example.com'}));
      expect(listed(tester), contains('Nora Quist-Hale'));
      expect(said(tester, 'guest-email:$nora'), 'E-mail: nora@example.com (typed by Mike, Nov 16)');
      // still a customer from before, in the same place of the same list
      expect(row(tester, 'guest-row:$nora').join(' '), contains('before this POS'));
      expect(chip(tester, 'all'), 'All 13');
    });
  });

  group('a guest typed in', () {
    testWidgets('a number and a name make a guest: the list finds them, open, and says why they are in it', (
      tester,
    ) async {
      final t = await pumpTyping(tester);
      expect(chip(tester, 'all'), 'All 8');
      await tapKey(tester, 'guests-add');
      expect(find.text('Add a guest'), findsOneWidget);
      expect(canSave(tester), isFalse);
      await type(tester, 'guest-add-number', '(781) 555-0160');
      expect(canSave(tester), isFalse); // no name yet
      await type(tester, 'guest-name-words', 'Ana Novak');
      expect(canSave(tester), isTrue);
      await tapIn(tester, 'guest-edit-save');
      expect(find.byType(AlertDialog), findsNothing);
      // only what was typed is sent: no note and no tags of a number the list did not have
      expect(keeps(t.hub), [
        [
          ana,
          {
            'details': {'name': 'Ana Novak'},
          },
        ],
      ]);
      expect(chip(tester, 'all'), 'All 9');
      expect(box(tester, 'guests-find'), '781 555 0160');
      expect(listed(tester), ['Ana Novak']);
      expect(shown(tester), '1 guest');
      expect(said(tester, 'guest-since:$ana'), 'No order from this number yet. They were added to the list by hand.');
      expect(said(tester, 'guest-name:$ana'), 'Name: Ana Novak (typed by Mike, Nov 16)');
      expect(t.hub.guestsAsks, 1); // the list was not read again
      // and with every guest again they are among them, said at the top and at the foot
      await tapKey(tester, 'guests-find-clear');
      expect(listed(tester), contains('Ana Novak'));
      expect(said(tester, 'guests-span'), contains('the tagged guests who did not, and the guests added by hand.'));
      expect(said(tester, 'guests-note'), contains('carries a tag or was added by hand'));
    });

    testWidgets('with everything the box has: e-mail, address, a tag and the note', (tester) async {
      final t = await pumpTyping(tester);
      await tapKey(tester, 'guests-add');
      await type(tester, 'guest-add-number', '7815550160');
      await type(tester, 'guest-name-words', 'Ana Novak');
      await type(tester, 'guest-email-words', 'ana@example.com');
      await type(tester, 'event-address', '4 Oak Rd');
      await type(tester, 'event-address:city', 'Winchester');
      await tapIn(tester, 'guest-tag:VIP');
      await type(tester, 'guest-note-words', 'Side door');
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub), [
        [
          ana,
          {
            'note': 'Side door',
            'tags': ['VIP'],
            'details': {'name': 'Ana Novak', 'email': 'ana@example.com', 'address': '4 Oak Rd, Winchester'},
          },
        ],
      ]);
      expect(listed(tester), ['Ana Novak']);
      expect(said(tester, 'guest-email:$ana'), 'E-mail: ana@example.com (typed by Mike, Nov 16)');
      expect(said(tester, 'guest-address:$ana'), 'Address: 4 Oak Rd, Winchester (typed by Mike, Nov 16)');
      expect(said(tester, 'guest-note:$ana'), startsWith('Note: Side door'));
    });

    testWidgets('a number the list has already is said under its box, and is not written over', (tester) async {
      final t = await pumpTyping(tester);
      await tapKey(tester, 'guests-add');
      await type(tester, 'guest-name-words', 'Somebody');
      await type(tester, 'guest-add-number', '781555');
      expect(said(tester, 'guest-add-says'), 'At least 7 digits');
      expect(canSave(tester), isFalse);
      await type(tester, 'guest-add-number', '781 555 0101');
      expect(said(tester, 'guest-add-says'), 'In the list already: Linda Chen');
      expect(canSave(tester), isFalse);
      await type(tester, 'guest-add-number', '781 555 0197');
      expect(said(tester, 'guest-add-says'), 'In the list already');
      await type(tester, 'guest-add-number', '781 555 0160');
      expect(said(tester, 'guest-add-says'), ' ');
      expect(canSave(tester), isTrue);
      expect(t.hub.guestKeeps, isEmpty);
    });

    testWidgets('what the box says under the number moves nothing under it', (tester) async {
      await pumpTyping(tester, size: const Size(360, 760));
      await tapKey(tester, 'guests-add');
      Rect at(String key) => tester.getRect(find.byKey(ValueKey(key)));
      await type(tester, 'guest-add-number', ''); // (the box is scrolled to where a test types in it)
      expect(said(tester, 'guest-add-says'), ' ');
      final name = at('guest-name-words'), save = at('guest-edit-save');
      for (final typed in ['7', '781555', '7815550101', '7815550160', '']) {
        await type(tester, 'guest-add-number', typed);
        expect((at('guest-name-words'), at('guest-edit-save')), (name, save), reason: typed);
      }
    });

    testWidgets('a guest typed in whose name is emptied is in the list for nothing, and leaves it', (tester) async {
      final t = await pumpTyping(tester);
      await tapKey(tester, 'guests-add');
      await type(tester, 'guest-add-number', '7815550160');
      await type(tester, 'guest-name-words', 'Ana Novak');
      await tapIn(tester, 'guest-edit-save');
      await openBox(tester, ana);
      expect(box(tester, 'guest-name-words'), 'Ana Novak');
      await type(tester, 'guest-name-words', '');
      await tapIn(tester, 'guest-edit-save');
      expect(keeps(t.hub).last[1], containsPair('details', {'name': ''}));
      expect(
        find.text(
          'Nothing typed about Ana Novak stands now, they carry no tag and have no order yet, so the list no '
          'longer shows them.',
        ),
        findsOneWidget,
      );
      expect(chip(tester, 'all'), 'All 8');
      await tapKey(tester, 'guests-find-clear');
      expect(listed(tester), isNot(contains('Ana Novak')));
    });
  });

  group('by name', () {
    testWidgets('the list stands A to Z, and is found in as ever', (tester) async {
      await pumpTyping(tester);
      await tapKey(tester, 'guests-by:name');
      expect(listed(tester), [
        'Linda Chen',
        'Novak',
        'Omar Haddad',
        'Priya Patel',
        'Tess Moreau',
        'Zed',
        '781 555 0104',
        '781 555 0197',
      ]);
      await type(tester, 'guests-find', 'o');
      expect(listed(tester), ['Novak', 'Omar Haddad', 'Tess Moreau']);
      await tapKey(tester, 'guests-by:spent');
      expect(listed(tester).first, 'Omar Haddad');
    });

    testWidgets('five orders are wider than a small phone at large type: the line runs on sideways, whole', (
      tester,
    ) async {
      await pumpTyping(
        tester,
        size: const Size(320, 640),
        theme: PosTheme.light(),
        scale: 1.3,
        before: (hub) => hub.guests = Hub.typing(yearOfPoints()),
      );
      expect(tester.takeException(), isNull);
      final line = find.byKey(const PageStorageKey<String>('guests-orders'));
      expect(tester.getRect(line).right, lessThanOrEqualTo(320 - 16));
      for (final sort in GuestSort.values) {
        final word = find.byKey(ValueKey('guests-by:${sort.name}'));
        expect(tester.getSize(word).height, lessThan(30), reason: '${sort.name} on one line');
      }
      // the last of them is past the edge until the line is moved, and is tapped like the others
      Rect name() => tester.getRect(find.byKey(const ValueKey('guests-by:name')));
      expect(name().left, greaterThan(320));
      await tapKey(tester, 'guests-by:name');
      final orders = find.byType(SegmentedButton<GuestSort>);
      expect(tester.widget<SegmentedButton<GuestSort>>(orders).selected, {GuestSort.name});
      // and the line stays where it was moved to: the order just picked is in sight
      expect(name().right, lessThanOrEqualTo(320 - 16));
    });

    for (final (name, theme) in [('light', PosTheme.light()), ('dark', PosTheme.dark())]) {
      testWidgets('a small phone at large type has room for every order, the box and a new guest ($name)', (
        tester,
      ) async {
        await pumpTyping(tester, size: const Size(320, 640), theme: theme, scale: 1.3);
        expect(tester.takeException(), isNull);
        for (final sort in GuestSort.values.where((sort) => sort != GuestSort.points)) {
          expect(there('guests-by:${sort.name}'), isTrue, reason: sort.name);
        }
        await tapKey(tester, 'guest-row:$linda');
        expect(tester.takeException(), isNull);
        await openBox(tester, linda);
        expect(tester.takeException(), isNull);
        await tapIn(tester, 'guest-edit-save');
        await tapKey(tester, 'guests-add');
        await type(tester, 'guest-add-number', '7815550101');
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the way in from the home screen', () {
    testWidgets('Guests is in the menu of whoever may read the list, behind their PIN', (tester) async {
      final t = await pumpMenu(tester, 'manager', hub: (hub) => hub.guests = typedYear());
      expect(homeIds(tester), contains('guests'));
      await openHome(tester, 'guests');
      await tester.pumpAndSettle();
      await typePin(tester, '9999');
      expect(t.hub.sessionsFor, ['guests']);
      final screen = tester.widget<GuestsScreen>(find.byType(GuestsScreen));
      expect((screen.token, screen.device), ('tok-admin', 't1'));
      expect(t.hub.guestsAuth, 'Bearer tok-admin');
      expect(listed(tester).first, 'Omar Haddad');
      expect(there('guests-add'), isTrue);
      await stop(tester);
    });

    testWidgets('it is not there for a role without the list, and is for one handed it', (tester) async {
      await pumpMenu(tester, 'server');
      expect(homeIds(tester), isNot(contains('guests')));
      await stop(tester);
      await pumpMenu(tester, 'host', hub: (hub) => hub.powers = null); // a hub from before the table
      expect(homeIds(tester), isNot(contains('guests')));
      await stop(tester);

      final t = await pumpMenu(
        tester,
        'host',
        hub: (hub) => hub
          ..powers!['guests'] = ['host']
          ..guests = typedYear(),
      );
      await openHome(tester, 'guests');
      await tester.pumpAndSettle();
      // a server's PIN opens nothing; the host's own does
      await typePin(tester, '1111');
      expect(find.byType(GuestsScreen), findsNothing);
      await typePin(tester, '3333');
      expect(t.hub.sessionsFor, ['guests', 'guests']);
      expect(tester.widget<GuestsScreen>(find.byType(GuestsScreen)).token, 'tok-s4');
      await stop(tester);
    });
  });
}
