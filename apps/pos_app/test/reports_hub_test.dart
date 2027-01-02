import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/reports_hub_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'contests_test.dart' show maiTais;
import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;

/// The list of reports (lib/screens/reports_hub_screen.dart): three of its rows say how things stand, each by an answer
/// of its own, and every row leads on whatever became of that.
void main() {
  /// What each of the three rows asks for, and what it says then.
  const asks = {'board': '/menu/86', 'online-orders': '/online/status', 'contests': '/settings/contests'};
  const told = {
    'board': '1 sold out',
    'online-orders': 'Today 12 came, 11 on the POS',
    'contests': 'Running: Mai Tai month',
  };

  /// What they say before a hub told them.
  const untold = {
    'board': 'What is sold out, and what has a number left',
    'online-orders': 'How the orders from the website arrive, and the ones to look at',
    'contests': 'A board of who rings in the most sales, or the most of a dish',
  };

  Finder row(String id) => find.byKey(ValueKey('reports-hub:$id'));

  Map<String, String> says(WidgetTester tester) => {
    for (final id in asks.keys) id: (tester.widget<ListTile>(row(id)).subtitle! as Text).data!,
  };

  /// The list on a terminal that is on its hub, and what it has asked for of the three.
  Future<(Terminal, Slow, List<String>)> open(
    WidgetTester tester, {
    void Function(Hub hub, Slow slow)? before,
    Set<String>? holds,
  }) async {
    final (t, slow) = await slowTerminal(tester, (url) => asks.containsValue(url.path));
    await t.api.health(); // (one lost call is no outage then)
    final asked = <String>[];
    slow
      ..how = 'Connection closed before full header was received'
      ..on = (url) {
        if (!asks.containsValue(url.path)) return false;
        asked.add(url.path);
        return true;
      };
    maiTais(t.hub);
    t.hub
      ..board = [
        {'target_id': 'GTC:quart', 'name': "General Tso's Chicken (Quart)", 'status': 'sold_out'},
      ]
      ..online = Hub.onlineStatus(came: 12, placed: 11);
    before?.call(t.hub, slow);
    tester.view.physicalSize = const Size(1100, 2000);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        builder: (context, child) => HubLink(api: t.api, child: child!),
        home: ReportsHubScreen(api: t.api, token: 'tok-admin', by: 'Mike', device: 't1', holds: holds),
      ),
    );
    return (t, slow, asked);
  }

  final rows = find.byType(ListTile);

  void everyRowLeadsOn(WidgetTester tester) {
    expect(rows, findsWidgets);
    for (final tile in tester.widgetList<ListTile>(rows)) {
      expect((tile.onTap != null, tile.trailing != null), (true, true), reason: '${tile.key}');
    }
  }

  testWidgets('the list comes up with its answers, which are asked for all at once', (tester) async {
    final (_, slow, asked) = await open(tester, before: (_, slow) => slow.hold());
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked, asks.values.toList(), reason: 'one after the other, the third row was told after three trips');
    expect(rows, findsNothing, reason: 'a row that says more once it was told pushes those under it down');
    slow.answer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(says(tester), told);
    everyRowLeadsOn(tester);
    await stop(tester);
  });

  testWidgets('it waits 0.4 seconds for them and no longer', (tester) async {
    final (_, slow, _) = await open(tester, before: (_, slow) => slow.hold());
    await tester.pump(const Duration(milliseconds: 399));
    expect(rows, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(says(tester), untold);
    everyRowLeadsOn(tester);
    slow.answer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(says(tester), told);
    await stop(tester);
  });

  testWidgets('and for nothing where no hub is in reach', (tester) async {
    final (t, slow) = await slowTerminal(tester, (_) => false);
    slow.away = (_) => true;
    await t.api.health().then((_) {}, onError: (_) {});
    expect(t.api.connection.value.isOnline, isFalse);
    tester.view.physicalSize = const Size(1100, 2000);
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: ReportsHubScreen(api: t.api, token: 'tok-admin', by: 'Mike', device: 't1'),
      ),
    );
    expect(says(tester), untold);
    everyRowLeadsOn(tester);
    await stop(tester);
  });

  for (final id in asks.keys) {
    testWidgets('what the row $id was to say is asked for again when it was lost on its way, and nothing else', (
      tester,
    ) async {
      var cut = 0;
      final (_, _, asked) = await open(
        tester,
        before: (_, slow) => slow.away = (url) => url.path == asks[id] && cut++ < 2,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(says(tester), {...told, id: untold[id]});
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(says(tester), {...told, id: untold[id]}, reason: 'lost a second time');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 100));
      expect(says(tester), told);
      await tester.pump(const Duration(seconds: 10));
      expect(asked, [...asks.values, asks[id], asks[id]]);
      await stop(tester);
    });
  }

  testWidgets('what a hub failed on is not asked for again, and its row leads on all the same', (tester) async {
    final (_, slow, asked) = await open(
      tester,
      before: (_, slow) => slow.refuse = (url) => asks.containsValue(url.path) ? http.Response('no', 500) : null,
    );
    await goBy(tester, 10);
    expect(says(tester), untold);
    expect(asked, asks.values.toList());
    everyRowLeadsOn(tester);
    slow.refuse = (_) => null;
    await stop(tester);
  });

  testWidgets('the contests are not asked for where whoever looks has no row for them', (tester) async {
    final (_, _, asked) = await open(tester, holds: {'menu'});
    await goBy(tester, 1);
    expect(row('contests'), findsNothing);
    expect(asked, [asks['board'], asks['online-orders']]);
    await stop(tester);
  });
}
