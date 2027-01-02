import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/settings.dart';

import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, home, middleOf, slowTerminal;

/// A hub that is there and does not give the home screen its list of checks (docs/offline-runbook.md, "This screen
/// may be behind"). The screen stood on what it had read last and said nothing, under a cloud that said "Connected":
/// every table as it was, for as long as the hub failed on that list.
void main() {
  http.Response? broken(Uri url) => url.path == '/orders' ? http.Response('Internal Server Error', 500) : null;

  final cloud = find.byKey(const ValueKey('status'));
  final mark = find.descendant(of: cloud, matching: find.text('!'));
  final row = find.byKey(const ValueKey('behind'));
  final card = find.byKey(const ValueKey('runbook:behind'));

  String tip(WidgetTester tester) => tester.widget<IconButton>(cloud).tooltip!;
  (String, String) said(WidgetTester tester) {
    final tile = tester.widget<ListTile>(row);
    return ((tile.title! as Text).data!, (tile.subtitle! as Text).data!);
  }

  /// The home screen at 7:42 PM with a check on it, which it asks for every two seconds: no feed tells it anything.
  Future<(Terminal, Slow)> counter(WidgetTester tester, {String opensOn = Settings.listOfChecks}) async {
    final (t, slow) = await slowTerminal(tester, (_) => false, clock: () => DateTime(2099, 12, 24, 19, 42));
    t.settings.opensOn = opensOn;
    t.hub.orders.add(table('o1', {}));
    return (t, slow);
  }

  Future<void> asks(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('one list that failed is asked for again; of two in a row the cloud has a mark, and its card says why', (
    tester,
  ) async {
    final (t, slow) = await counter(tester);
    await tester.pumpWidget(home(t, 'amy'));
    await tester.pumpAndSettle();
    expect((mark.evaluate().length, tip(tester)), (0, 'Connected'));
    slow.refuse = broken;
    await asks(tester);
    expect(mark, findsNothing, reason: 'a hub hiccups: it is asked again in a moment');
    await asks(tester);
    expect(mark, findsOneWidget);
    expect(tip(tester), 'Connected. The checks may be behind');
    expect(find.byKey(const ValueKey('order-row:o1')), findsOneWidget, reason: 'what was read last stays up');
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(said(tester), (
      'The checks may be behind',
      'As read at 7:42 PM. Something went wrong on the hub. They are asked for again by themselves.',
    ));
    expect(find.text('Connected: http://hub:8000'), findsOneWidget, reason: 'the hub is there');
    expect(find.text('Everything works'), findsNothing);
    expect(card, findsOneWidget);
    // the hub gives the list again: the row goes from the open card, and the mark from the cloud
    slow.refuse = (_) => null;
    await asks(tester);
    expect(row, findsNothing);
    expect(find.text('Everything works'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect((mark.evaluate().length, tip(tester)), (0, 'Connected'));
    // and one more that fails, later on, is the first again
    slow.refuse = broken;
    await asks(tester);
    expect(mark, findsNothing);
    await stop(tester);
  });

  testWidgets('what the hub refused it says in its own words', (tester) async {
    final (t, slow) = await counter(tester);
    await tester.pumpWidget(home(t, 'amy'));
    await tester.pumpAndSettle();
    slow.refuse = (url) => url.path == '/orders' ? turnedAway(403, 'This screen may not read the checks.') : null;
    await asks(tester);
    await asks(tester);
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(said(tester).$2, startsWith('As read at 7:42 PM. The hub said: This screen may not read the checks. They'));
    await stop(tester);
  });

  testWidgets('an outage is the red cloud\'s to say: no mark, and no row', (tester) async {
    final (t, slow) = await counter(tester);
    await tester.pumpWidget(home(t, 'amy'));
    await tester.pumpAndSettle();
    slow.refuse = broken;
    await asks(tester);
    await asks(tester);
    expect(mark, findsOneWidget);
    // the hub that failed is gone altogether
    slow.away = (_) => true;
    await asks(tester);
    await asks(tester);
    expect(tip(tester), 'Not connected');
    expect(mark, findsNothing);
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect((row.evaluate().length, card.evaluate().length), (0, 0));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await stop(tester);
  });

  testWidgets('nor a mark for the moment between a hub that is back and its list', (tester) async {
    final (t, slow) = await counter(tester);
    await tester.pumpWidget(home(t, 'amy'));
    await tester.pumpAndSettle();
    slow.away = (_) => true;
    for (var time = 0; time < 5; time++) {
      await asks(tester);
    }
    expect(tip(tester), 'Not connected');
    // (something else finds it first, and the list is asked for at the next tick)
    slow.away = (_) => false;
    await t.api.health();
    await tester.pump();
    expect((mark.evaluate().length, tip(tester)), (0, 'Connected'));
    await asks(tester);
    expect((mark.evaluate().length, tip(tester)), (0, 'Connected'));
    await stop(tester);
  });

  // The checks are the longest answer the home screen gets: on slow Wi-Fi it may be the one that never arrives.
  testWidgets('a list that is lost on its way every time, from a hub that answers the rest, is behind too', (
    tester,
  ) async {
    final (t, slow) = await counter(tester);
    await tester.pumpWidget(home(t, 'amy'));
    await tester.pumpAndSettle();
    slow
      ..how = 'Connection closed before full header was received'
      ..away = (url) => url.path == '/orders';
    await asks(tester);
    expect(mark, findsNothing);
    await t.api.health(); // (what else the terminal asks goes through)
    await asks(tester);
    expect(tip(tester), 'Connected. The checks may be behind');
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(
      said(tester).$2,
      'As read at 7:42 PM. The hub took too long to answer. They are asked for again by themselves.',
    );
    await stop(tester);
  });

  testWidgets('a list that never came: the middle says so, and on the map, where every table looks free, the cloud', (
    tester,
  ) async {
    for (final opensOn in [Settings.listOfChecks, Settings.floorMap]) {
      final (t, slow) = await counter(tester, opensOn: opensOn);
      slow.refuse = broken;
      await tester.pumpWidget(home(t, opensOn));
      await tester.pumpAndSettle();
      await asks(tester);
      if (opensOn == Settings.listOfChecks) {
        expect(
          find.descendant(
            of: middleOf(find.byKey(const ValueKey('checks-away'))),
            matching: find.text('The checks could not be read. Something went wrong on the hub.'),
          ),
          findsOneWidget,
        );
      }
      expect(mark, findsOneWidget);
      expect(tip(tester), 'Connected. The checks could not be read');
      await tester.tap(cloud);
      await tester.pumpAndSettle();
      expect(said(tester), (
        'The checks could not be read',
        'Something went wrong on the hub. They are asked for again by themselves.',
      ));
      await stop(tester);
    }
  });

  testWidgets('something rung in that the hub does not take goes before it: that is what the kitchen has not got', (
    tester,
  ) async {
    Future<void> pump({required bool waits, required bool behind}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RunbookCard(level: ConnectionLevel.usual, waits: waits, behind: behind, look: true),
          ),
        ),
      ),
    );
    await pump(waits: true, behind: true);
    expect(find.byKey(const ValueKey('runbook:waits')), findsOneWidget);
    await pump(waits: false, behind: true);
    expect(card, findsOneWidget);
    await pump(waits: false, behind: false);
    expect(find.byKey(const ValueKey('runbook:look')), findsOneWidget);
  });
}
