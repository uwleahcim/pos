import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/eighty_six_board.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/reservations_screen.dart';
import 'package:pos_app/screens/waitlist_screen.dart';

import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, middleOf, slowTerminal;
import 'reservations_test.dart' as booked show five, mon, sat, tue, week;
import 'waitlist_test.dart' as waits show seven, three;

/// The waitlist, the reservation book and the board of what is sold out while they read, with nothing in
/// them, and when no hub gave them or one would not (docs/one-look.md, "A place the hub could not fill"):
/// the reading mark, the words in the middle with Try again, and never a guess. The waitlist said "Reading
/// the list…" for as long as an outage lasted, the book said "No tables are booked for tomorrow" of a day it
/// had not read, and the board showed the program's own words with no way on but Done.

Finder key(String name) => find.byKey(ValueKey(name));

final reading = find.byType(ExpressiveLoadingIndicator);

/// The words in the middle keyed [name], and their Try again.
String? middle(WidgetTester tester, String name) =>
    key(name).evaluate().isEmpty ? null : tester.widget<MiddleWords>(middleOf(key(name))).words;

Finder again(String name) => find.descendant(of: key(name), matching: find.widgetWithText(OutlinedButton, 'Try again'));

/// A few frames: a call goes out and comes back, and one look fades into the other.
Future<void> aMoment(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

http.Response notEnrolled() => http.Response(jsonEncode({'detail': 'This screen is not enrolled.'}), 403);

/// A terminal whose hub keeps three parties waiting, and can be slow, away or unwilling about the list.
Future<(Terminal, Slow)> listTerminal(WidgetTester tester, {List<Map<String, dynamic>>? parties}) async {
  final (t, slow) = await slowTerminal(tester, (url) => url.path == '/waitlist');
  t.hub
    ..clockNow = waits.seven
    ..parties = parties ?? waits.three(waits.seven);
  return (t, slow);
}

Widget listScreen(Terminal t) => MaterialApp(
  home: WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => waits.seven),
);

/// A terminal whose hub keeps the week's book, and can be slow, away or unwilling about it.
Future<(Terminal, Slow)> bookTerminal(WidgetTester tester, {List<Map<String, dynamic>>? bookings}) async {
  final (t, slow) = await slowTerminal(tester, (url) => url.path == '/reservations');
  t.hub
    ..clockNow = booked.five
    ..bookings = bookings ?? booked.week();
  return (t, slow);
}

Widget bookScreen(Terminal t) => MaterialApp(
  home: ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => booked.five),
);

bool tuesday(Uri url) => url.path == '/reservations' && url.queryParameters['day'] == booked.tue;

/// A terminal whose hub has two dishes on the board: one sold out, one with three left.
Future<(Terminal, Slow)> boardTerminal(WidgetTester tester, {bool empty = false}) async {
  final (t, slow) = await slowTerminal(tester, (url) => url.path == '/menu/86');
  if (!empty) {
    t.hub.board = [
      {'target_id': 'D:1', 'name': 'Peking duck', 'status': 'sold_out', 'by': 'Mike'},
      {'target_id': 'D:2', 'name': 'Lobster', 'status': 'available', 'left': 3, 'total': 8},
    ];
  }
  return (t, slow);
}

Widget boardScreen(Terminal t) => MaterialApp(
  home: Scaffold(
    body: EightySixBoard(api: t.api, by: 'Mike'),
  ),
);

void main() {
  group('The waitlist', () {
    testWidgets('while the hub is first asked it shows the reading mark, and says nothing it does not know', (
      tester,
    ) async {
      final (t, slow) = await listTerminal(tester);
      slow.hold();
      await tester.pumpWidget(listScreen(t));
      await tester.pump();
      expect(reading, findsOneWidget);
      expect(find.textContaining('Reading the list'), findsNothing, reason: 'the mark says it, as on every screen');
      expect(find.text('Nobody is waiting.'), findsNothing, reason: 'nobody knows that yet');
      slow.answer();
      await tester.pumpAndSettle();
      expect(reading, findsNothing);
      expect(key('party:p1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a list no hub could fill says so in its middle, and Try again asks', (tester) async {
      final (t, slow) = await listTerminal(tester);
      slow.away = (url) => url.path == '/waitlist';
      await tester.pumpWidget(listScreen(t));
      await aMoment(tester);
      expect(middle(tester, 'waitlist-not-read'), 'The waitlist could not be read.');
      expect(reading, findsNothing, reason: 'the read has failed: nothing is on its way');
      expect(
        find.textContaining('Reading the list'),
        findsNothing,
        reason: 'it said so for as long as an outage lasted',
      );
      expect(find.text('Nobody is waiting.'), findsNothing);

      slow.away = (_) => false;
      await tester.tap(again('waitlist-not-read'));
      await aMoment(tester);
      expect(key('waitlist-not-read'), findsNothing);
      expect(key('party:p1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Try again shows that it is reading while the hub is asked, and says so again if none answers', (
      tester,
    ) async {
      final (t, slow) = await listTerminal(tester);
      slow.away = (url) => url.path == '/waitlist';
      await tester.pumpWidget(listScreen(t));
      await aMoment(tester);
      expect(key('waitlist-not-read'), findsOneWidget);
      slow.hold();
      await tester.tap(again('waitlist-not-read'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((key('waitlist-not-read').evaluate().length, reading.evaluate().length), (0, 1));
      slow.answer();
      await aMoment(tester);
      expect((key('waitlist-not-read').evaluate().length, reading.evaluate().length), (1, 0));
      await stop(tester);
    });

    testWidgets('the list fills by itself when the hub is back', (tester) async {
      final (t, slow) = await listTerminal(tester);
      slow.away = (url) => url.path == '/waitlist';
      await tester.pumpWidget(listScreen(t));
      await aMoment(tester);
      expect(key('waitlist-not-read'), findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 12));
      await aMoment(tester);
      expect(key('waitlist-not-read'), findsNothing);
      expect(key('party:p1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub that will not give the list is heard in its own words', (tester) async {
      final (t, slow) = await listTerminal(tester);
      slow.refuse = (url) => url.path == '/waitlist' ? notEnrolled() : null;
      await tester.pumpWidget(listScreen(t));
      await aMoment(tester);
      expect(
        middle(tester, 'waitlist-not-read'),
        'The waitlist could not be read. The hub said: This screen is not enrolled.',
      );
      expect(key('waitlist-away'), findsNothing, reason: 'the middle has the words: the bar does not say them twice');
      await stop(tester);
    });

    testWidgets('a hub that turns the screen away with the list up is not said to be away: the bar has its words', (
      tester,
    ) async {
      final (t, slow) = await listTerminal(tester);
      await tester.pumpWidget(listScreen(t));
      await tester.pumpAndSettle();
      final first = tester.getRect(key('party:p1'));
      slow.refuse = (url) => url.path == '/waitlist' ? notEnrolled() : null;
      await tester.pump(const Duration(seconds: 3)); // the screen asks again by itself
      await aMoment(tester);
      expect(tester.widget<Text>(key('waitlist-away')).data, 'This screen is not enrolled.');
      expect(find.textContaining('not answering'), findsNothing, reason: 'a hub answered');
      // where the bar has no room for all of it (a phone), it says the first of it: never that the hub is away
      final briefer = tester.widget<BarTitle>(find.byType(BarTitle)).briefer;
      expect(briefer.first, 'This screen is not enrolled');
      expect(briefer.where((words) => words.toLowerCase().contains('hub')), isEmpty);
      expect(tester.getRect(key('party:p1')), first);
      expect(key('waitlist-not-read'), findsNothing, reason: 'the list is still up');
      // and it stops saying so when the hub gives the list again
      slow.refuse = (_) => null;
      await tester.pump(const Duration(seconds: 3));
      await aMoment(tester);
      expect(key('waitlist-away'), findsNothing);
      expect(tester.getRect(key('party:p1')), first);
      await stop(tester);
    });

    testWidgets('with no hub and no list to show the bar does not say that the list may be behind', (tester) async {
      final (t, slow) = await listTerminal(tester);
      slow.away = (url) => url.path == '/waitlist';
      await tester.pumpWidget(listScreen(t));
      await aMoment(tester);
      expect(tester.widget<Text>(key('waitlist-away')).data, 'The hub is not answering: the list is kept there');
      // with the list up, the bar says what it always said of a list that may have changed meanwhile
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3));
      await aMoment(tester);
      expect(key('waitlist-away'), findsNothing);
      slow.away = (url) => url.path == '/waitlist';
      await tester.pump(const Duration(seconds: 3));
      await aMoment(tester);
      expect(key('party:p1'), findsOneWidget);
      expect(tester.widget<Text>(key('waitlist-away')).data, 'The hub is not answering: this may be behind');
      await stop(tester);
    });

    testWidgets('a hub older than the waitlist is said as every such place says it', (tester) async {
      final (t, _) = await slowTerminal(tester, (_) => false); // a hub with no waitlist: it answers 404
      await tester.pumpWidget(listScreen(t));
      await tester.pumpAndSettle();
      expect(middle(tester, 'waitlist-older'), 'This hub is older than the waitlist. Update the hub for it.');
      expect(tester.widget<MiddleWords>(middleOf(key('waitlist-older'))).icon, Icons.system_update_alt);
      await stop(tester);
    });

    testWidgets('nobody waiting is said in the middle of the screen, as every empty place says it', (tester) async {
      final (t, _) = await listTerminal(tester, parties: []);
      await tester.pumpWidget(listScreen(t));
      await tester.pumpAndSettle();
      expect(middle(tester, 'waitlist-empty'), 'Nobody is waiting.');
      expect(tester.widget<MiddleWords>(key('waitlist-empty')).icon, Icons.groups_2_outlined);
      // in the middle of the room under the bar, not at its top
      final words = tester.getCenter(find.text('Nobody is waiting.'));
      final body = tester.getRect(find.byType(Scaffold));
      expect(words.dy, greaterThan(body.height * 0.4));
      expect(words.dy, lessThan(body.height * 0.7));
      expect(key('waitlist-not-read'), findsNothing);
      await stop(tester);
    });

    testWidgets('with tables booked for today, nobody waiting is said under them as a part of the list', (
      tester,
    ) async {
      final (t, _) = await listTerminal(tester, parties: []);
      t.hub.bookings = [Hub.booking('b1', 'Chen', 4, time: '19:30')];
      await tester.pumpWidget(listScreen(t));
      await tester.pumpAndSettle();
      expect(key('waitlist-booked'), findsOneWidget);
      expect(middle(tester, 'waitlist-empty'), 'Nobody is waiting.');
      expect(tester.widget<MiddleWords>(key('waitlist-empty')).snug, isTrue, reason: 'it heads a part of the list');
      expect(tester.getTopLeft(key('waitlist-booked')).dy, lessThan(tester.getTopLeft(key('waitlist-empty')).dy));
      await stop(tester);
    });

    testWidgets('a list the screen under it hands over is there from the first frame, with no mark', (tester) async {
      final (t, slow) = await listTerminal(tester);
      final had = await t.api.waitlist();
      slow.hold();
      await tester.pumpWidget(
        MaterialApp(
          home: WaitlistScreen(api: t.api, staffId: 's4', nowMs: () => waits.seven, list: had),
        ),
      );
      expect(key('party:p1'), findsOneWidget);
      expect(reading, findsNothing);
      slow.answer();
      await tester.pumpAndSettle();
      await stop(tester);
    });
  });

  group('The reservation book', () {
    testWidgets('a book nobody read yet shows the reading mark, and says nothing it does not know', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      slow.hold();
      await tester.pumpWidget(bookScreen(t));
      await tester.pump();
      expect(reading, findsOneWidget);
      expect(find.textContaining('Reading the book'), findsNothing);
      expect(find.textContaining('No tables'), findsNothing);
      slow.answer();
      await tester.pumpAndSettle();
      expect(reading, findsNothing);
      expect(key('booking:b1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('it opens with today as the app last read it: no mark turns at every opening', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      await t.api.reservations(); // the home screen under it reads today's book for its button
      slow.hold();
      await tester.pumpWidget(bookScreen(t));
      expect(key('booking:b1'), findsOneWidget, reason: 'the app had today\'s book a moment ago');
      expect(reading, findsNothing);
      expect(key('book-days'), findsOneWidget);
      // and the hub is asked all the same: a table called off meanwhile leaves the book when it answers
      t.hub.bookings = [
        for (final b in booked.week())
          if (b['id'] != 'b1') b,
      ];
      slow.answer();
      await tester.pumpAndSettle();
      expect(key('booking:b1'), findsNothing);
      expect(key('booking:b2'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('another day shows the reading mark while the hub is asked: not that nothing is booked', (
      tester,
    ) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.hold();
      await tester.tap(key('book-day:${booked.tue}'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('No tables'), findsNothing, reason: 'Silva has a table that day: nobody knows yet');
      expect(reading, findsOneWidget);
      expect(key('book-days'), findsOneWidget, reason: 'the days stay to be picked from');
      slow.answer();
      await tester.pumpAndSettle();
      expect(reading, findsNothing);
      expect(key('booking:b4'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a day no hub gave says that it could not be read, and Try again asks', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.away = tuesday;
      await tester.tap(key('book-day:${booked.tue}'));
      await aMoment(tester);
      expect(middle(tester, 'book-not-read'), 'The reservations for tomorrow could not be read.');
      expect(find.textContaining('No tables'), findsNothing, reason: 'a host would tell a caller so');
      expect(reading, findsNothing);
      expect(key('book-days'), findsOneWidget);

      slow.away = (_) => false;
      await tester.tap(again('book-not-read'));
      await aMoment(tester);
      expect(key('book-not-read'), findsNothing);
      expect(key('booking:b4'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('Try again shows that it is reading while the hub is asked, and says so again if none answers', (
      tester,
    ) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.away = tuesday;
      await tester.tap(key('book-day:${booked.tue}'));
      await aMoment(tester);
      expect(key('book-not-read'), findsOneWidget);
      slow.hold();
      await tester.tap(again('book-not-read'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect((key('book-not-read').evaluate().length, reading.evaluate().length), (0, 1));
      slow.answer();
      await aMoment(tester);
      expect((key('book-not-read').evaluate().length, reading.evaluate().length), (1, 0));
      await stop(tester);
    });

    testWidgets('the day fills by itself when the hub is back', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.away = tuesday;
      await tester.tap(key('book-day:${booked.tue}'));
      await aMoment(tester);
      expect(key('book-not-read'), findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 12));
      await aMoment(tester);
      expect(key('book-not-read'), findsNothing);
      expect(key('booking:b4'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('going back to today from a day that could not be read shows today again', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.away = tuesday;
      await tester.tap(key('book-day:${booked.tue}'));
      await aMoment(tester);
      expect(key('book-not-read'), findsOneWidget);
      await tester.tap(key('book-day:${booked.mon}'));
      await tester.pumpAndSettle();
      expect(key('book-not-read'), findsNothing);
      expect(key('booking:b1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a book that could not be read at all says so, with Try again', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      slow.away = (url) => url.path == '/reservations';
      await tester.pumpWidget(bookScreen(t));
      await aMoment(tester);
      expect(middle(tester, 'book-not-read'), 'The reservations could not be read.');
      expect(find.textContaining('Nothing was read yet'), findsNothing);
      expect(find.textContaining('Reading the book'), findsNothing);
      expect(reading, findsNothing);
      slow.away = (_) => false;
      await tester.tap(again('book-not-read'));
      await aMoment(tester);
      expect(key('booking:b1'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('opened at another day it does not start with today: that day is read first', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      await t.api.reservations(); // the app has today's book
      slow.hold();
      await tester.pumpWidget(
        MaterialApp(
          home: ReservationsScreen(api: t.api, staffId: 's4', nowMs: () => booked.five, day: booked.tue),
        ),
      );
      await tester.pump();
      expect(key('booking:b1'), findsNothing, reason: 'Okafor is today\'s');
      expect(reading, findsOneWidget);
      slow.answer();
      await tester.pumpAndSettle();
      expect(key('booking:b4'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a day picked after one that could not be read starts over: it does not say the other day\'s words', (
      tester,
    ) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.away = tuesday;
      await tester.tap(key('book-day:${booked.tue}'));
      await aMoment(tester);
      expect(middle(tester, 'book-not-read'), 'The reservations for tomorrow could not be read.');
      slow.hold();
      await tester.tap(key('book-day:${booked.sat}'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(key('book-not-read'), findsNothing, reason: 'nobody knows yet whether Saturday can be read');
      expect(reading, findsOneWidget);
      slow.answer();
      await tester.pumpAndSettle();
      expect(key('booking:b5'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub that will not give the book is heard in its own words', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      slow.refuse = (url) => url.path == '/reservations' ? notEnrolled() : null;
      await tester.pumpWidget(bookScreen(t));
      await aMoment(tester);
      expect(
        middle(tester, 'book-not-read'),
        'The reservations could not be read. The hub said: This screen is not enrolled.',
      );
      expect(key('book-away'), findsNothing, reason: 'the middle has the words: the bar does not say them twice');
      await stop(tester);
    });

    testWidgets('a hub that turns the screen away with the book up is not said to be away: the bar has its words', (
      tester,
    ) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      final first = tester.getRect(key('booking:b1'));
      slow.refuse = (url) => url.path == '/reservations' ? notEnrolled() : null;
      await tester.pump(const Duration(seconds: 3));
      await aMoment(tester);
      expect(tester.widget<Text>(key('book-away')).data, 'This screen is not enrolled.');
      expect(find.textContaining('not answering'), findsNothing, reason: 'a hub answered');
      final briefer = tester.widget<BarTitle>(find.byType(BarTitle)).briefer;
      expect(briefer.first, 'This screen is not enrolled');
      expect(briefer.where((words) => words.toLowerCase().contains('hub')), isEmpty);
      expect(tester.getRect(key('booking:b1')), first);
      expect(key('book-not-read'), findsNothing, reason: 'the book is still up');
      slow.refuse = (_) => null;
      await tester.pump(const Duration(seconds: 3));
      await aMoment(tester);
      expect(key('book-away'), findsNothing);
      expect(tester.getRect(key('booking:b1')), first);
      await stop(tester);
    });

    testWidgets('with no hub the bar of a day that was not read does not say it may be behind', (tester) async {
      final (t, slow) = await bookTerminal(tester);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      slow.away = tuesday;
      await tester.tap(key('book-day:${booked.tue}'));
      await aMoment(tester);
      expect(tester.widget<Text>(key('book-away')).data, 'The hub is not answering: the book is kept there');
      await stop(tester);
    });

    testWidgets('a hub older than reservations is said as every such place says it', (tester) async {
      final (t, _) = await slowTerminal(tester, (_) => false); // a hub with no book: it answers 404
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      expect(middle(tester, 'book-older'), 'This hub is older than reservations. Update the hub for them.');
      expect(tester.widget<MiddleWords>(middleOf(key('book-older'))).icon, Icons.system_update_alt);
      await stop(tester);
    });

    testWidgets('a day with no tables booked says so as every empty place says it', (tester) async {
      final (t, _) = await bookTerminal(tester, bookings: []);
      await tester.pumpWidget(bookScreen(t));
      await tester.pumpAndSettle();
      expect(middle(tester, 'book-empty'), 'No tables are booked for today.');
      expect(tester.widget<MiddleWords>(key('book-empty')).icon, Icons.event_available_outlined);
      // in the middle of the room under the days, not at its top
      final words = tester.getCenter(find.text('No tables are booked for today.'));
      final body = tester.getRect(find.byType(Scaffold));
      expect(words.dy, greaterThan(body.height * 0.4));
      expect(words.dy, lessThan(body.height * 0.7));
      await tester.tap(key('book-day:${booked.tue}'));
      await tester.pumpAndSettle();
      expect(middle(tester, 'book-empty'), 'No tables are booked for tomorrow.');
      await stop(tester);
    });
  });

  group('The board of what is sold out', () {
    testWidgets('a board no hub could fill says so in the house words, and Try again asks', (tester) async {
      final (t, slow) = await boardTerminal(tester);
      slow.away = (url) => url.path == '/menu/86';
      await tester.pumpWidget(boardScreen(t));
      await aMoment(tester);
      expect(middle(tester, 'board-not-read'), 'What is sold out could not be read. The hub is not answering.');
      expect(reading, findsNothing);
      slow.away = (_) => false;
      await tester.tap(again('board-not-read'));
      await aMoment(tester);
      expect(key('board-not-read'), findsNothing);
      expect(key('board:D:1'), findsOneWidget);
    });

    testWidgets('a hub that will not give the board is heard in its own words', (tester) async {
      final (t, slow) = await boardTerminal(tester);
      slow.refuse = (url) => url.path == '/menu/86' ? notEnrolled() : null;
      await tester.pumpWidget(boardScreen(t));
      await aMoment(tester);
      expect(
        middle(tester, 'board-not-read'),
        'What is sold out could not be read. The hub said: This screen is not enrolled.',
      );
    });

    testWidgets('Try again shows the reading mark in a box as tall as it was: nothing moves under the finger', (
      tester,
    ) async {
      final (t, slow) = await boardTerminal(tester);
      slow.away = (url) => url.path == '/menu/86';
      await tester.pumpWidget(boardScreen(t));
      await aMoment(tester);
      final box = tester.getRect(find.byType(AlertDialog));
      final done = tester.getRect(find.text('Done'));
      slow.hold();
      await tester.tap(again('board-not-read'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(reading, findsOneWidget);
      // the words keep their room and nothing else: not seen, not pressed
      final kept = find.ancestor(of: find.text('Try again'), matching: find.byType(Visibility));
      expect(tester.widget<Visibility>(kept.first).visible, isFalse);
      expect(find.widgetWithText(OutlinedButton, 'Try again').hitTestable(), findsNothing);
      expect(tester.getRect(find.byType(AlertDialog)), box);
      expect(tester.getRect(find.text('Done')), done);
      slow.answer();
      await aMoment(tester);
      expect(middle(tester, 'board-not-read'), 'What is sold out could not be read. The hub is not answering.');
      expect(tester.getRect(find.text('Done')), done);
    });

    testWidgets('a dish that could not be brought back says so on its own row, and nothing moves', (tester) async {
      final (t, _) = await boardTerminal(tester);
      await tester.pumpWidget(boardScreen(t));
      await tester.pumpAndSettle();
      Map<String, Rect> places() => {
        for (final name in ['board:D:1', 'board:D:2', 'board-back:D:1', 'board-back:D:2'])
          name: tester.getRect(key(name)),
        'Done': tester.getRect(find.text('Done')),
        'box': tester.getRect(find.byType(AlertDialog)),
      };
      final before = places();
      t.hub.down = true;
      await tester.tap(key('board-back:D:1'));
      await aMoment(tester);
      expect(tester.widget<Text>(key('board-said:D:1')).data, 'The hub is not answering');
      expect(
        tester.widget<Text>(key('board-said:D:1')).style!.color,
        Theme.of(tester.element(key('board:D:1'))).colorScheme.error,
      );
      expect(tester.widget<Text>(key('board-said:D:2')).data, '3 of 8 left');
      expect(places(), before);
      expect(key('board:D:1'), findsOneWidget, reason: 'it is still sold out');

      // pressed again with the hub back, it goes off the board
      t.hub.down = false;
      await tester.tap(key('board-back:D:1'));
      await tester.pumpAndSettle();
      expect(key('board:D:1'), findsNothing);
      expect(find.text('The hub is not answering'), findsNothing);
      expect(tester.widget<Text>(key('board-said:D:2')).data, '3 of 8 left');
    });

    testWidgets('what a row said of an earlier press goes at the next press: it may no longer be so', (tester) async {
      final (t, slow) = await boardTerminal(tester);
      await tester.pumpWidget(boardScreen(t));
      await tester.pumpAndSettle();
      t.hub.down = true;
      await tester.tap(key('board-back:D:1'));
      await aMoment(tester);
      expect(tester.widget<Text>(key('board-said:D:1')).data, 'The hub is not answering');
      // the hub is back, and will not take the other dish off the board
      t.hub.down = false;
      slow.refuse = (url) => url.path.startsWith('/menu/86') ? notEnrolled() : null;
      await tester.tap(key('board-back:D:2'));
      await aMoment(tester);
      expect(tester.widget<Text>(key('board-said:D:2')).data, 'This screen is not enrolled.');
      expect(tester.widget<Text>(key('board-said:D:1')).data, 'Sold out · Mike', reason: 'a hub answered just now');
    });

    testWidgets('a dish that was brought back leaves the board though the board cannot be read again', (tester) async {
      final (t, slow) = await boardTerminal(tester);
      await tester.pumpWidget(boardScreen(t));
      await tester.pumpAndSettle();
      // the change goes through, and the read that follows it gets no answer
      slow.away = (url) => url.path == '/menu/86' && t.hub.boardChanges.isNotEmpty;
      await tester.tap(key('board-back:D:1'));
      await aMoment(tester);
      expect(t.hub.boardChanges, hasLength(1));
      expect(key('board:D:1'), findsNothing, reason: 'the hub took the change: the dish is on sale');
      expect(key('board:D:2'), findsOneWidget);
      expect(tester.widget<TextButton>(key('board-back:D:2')).onPressed, isNotNull, reason: 'the board is not stuck');
    });

    testWidgets('what a hub says against bringing a dish back is on the row in its own words', (tester) async {
      final (t, slow) = await boardTerminal(tester);
      await tester.pumpWidget(boardScreen(t));
      await tester.pumpAndSettle();
      slow.refuse = (url) => url.path == '/menu/86' ? notEnrolled() : null;
      await tester.tap(key('board-back:D:2'));
      await aMoment(tester);
      expect(tester.widget<Text>(key('board-said:D:2')).data, 'This screen is not enrolled.');
      // a counted dish's line is grey: what went wrong is in the colour of trouble
      expect(
        tester.widget<Text>(key('board-said:D:2')).style!.color,
        Theme.of(tester.element(key('board:D:2'))).colorScheme.error,
      );
      expect(key('board:D:2'), findsOneWidget);
    });

    testWidgets('after a dish is brought back the board is read again: what another screen did shows', (tester) async {
      final (t, _) = await boardTerminal(tester);
      await tester.pumpWidget(boardScreen(t));
      await tester.pumpAndSettle();
      t.hub.board.add({'target_id': 'D:3', 'name': 'Whole steamed fish', 'status': 'sold_out', 'by': 'Amy'});
      await tester.tap(key('board-back:D:1'));
      await tester.pumpAndSettle();
      expect(key('board:D:1'), findsNothing);
      expect(key('board:D:3'), findsOneWidget);
    });

    testWidgets('an empty board says so as every empty place says it', (tester) async {
      final (t, _) = await boardTerminal(tester, empty: true);
      await tester.pumpWidget(boardScreen(t));
      await tester.pumpAndSettle();
      expect(middle(tester, 'board-empty'), 'Nothing is sold out, and no dish has a number left.');
    });
  });
}
