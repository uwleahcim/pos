import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/home_bar.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';

import 'every_look.dart';
import 'hub.dart';
import 'opens_test.dart' show homeHasRead, opened, until;

/// How the home screen opens at the first sign-in after the app was started (docs/nothing-shifts.md, "How a screen
/// opens").
///
/// The next person to sign in finds the bar's buttons where the last one had them (nothing_shifts_test.dart). The
/// first one of the day had nobody before them: the bar stood there with "Reservations" and "Orders ahead" in
/// words, then Deliveries, the online orders and the waitlist came, one after another, and each of them moved the
/// others, 330 points of a tablet's bar in all, while a finger was on its way to one.
void main() {
  final bar = find.byType(HomeBar), wait = find.byKey(const ValueKey('waitlist-open'));
  Finder quick(String id) => find.byKey(ValueKey('home-quick:$id'));

  /// An evening on which the hub has something for every button of the bar.
  void everything(Hub hub) {
    evening(hub);
    hub
      ..parties = [Hub.waitParty('p1', 'Chen', 4, atMs: hub.clockNow - 5 * 60000, quoted: 20)]
      ..bookings = [Hub.booking('b1', 'Garcia', 6, time: '19:30')]
      ..shipday = Hub.shipdayStands()
      ..online = Hub.onlineStatus(came: 4, byPush: 4, placed: 4);
  }

  /// The first sign-in: this terminal is on its hub, and has read nothing.
  Future<void> justStarted(Terminal t) => t.api.health();

  for (final (view, opensOn) in [('the floor', Settings.floorMap), ('the list of checks', Settings.listOfChecks)]) {
    for (final look in [phone, tabletSide]) {
      testWidgets('nothing on it steps aside at the first sign-in: $view, ${look.name}', (tester) async {
        final first = Scene(view, (t) {
          t.settings.opensOn = opensOn;
          return theOrders(t);
        }, fill: everything);
        final off = await opened(tester, first, look, before: justStarted);
        expect(off, isEmpty, reason: off.join('\n'));
      });
    }
  }

  /// The home screen's first frame, on a hub that takes 10 ms to answer.
  Future<(Terminal, Near)> signedIn(
    WidgetTester tester, {
    String role = 'manager',
    void Function(Near near)? but,
    Future<void> Function(Terminal t)? before,
  }) async {
    final near = Near();
    final t = await terminal(tester, near: near, role: role);
    everything(near.hub);
    await until(tester, (before ?? justStarted)(t));
    near.asked.clear();
    but?.call(near);
    await tester.pumpWidget(MaterialApp(home: theOrders(t)));
    return (t, near);
  }

  Future<void> leave(WidgetTester tester) async {
    await stop(tester);
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('it is there with the last of its answers, and asks for each of them once', (tester) async {
    final (_, near) = await signedIn(tester);
    expect(bar, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    for (final id in ['reservations', 'ahead', 'deliveries', 'online']) {
      expect(quick(id), findsOneWidget, reason: id);
    }
    expect(wait, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(near.out, 0);
    final twice = [
      for (final path in near.asked.toSet())
        if (near.asked.where((asked) => asked == path).length > 1) path,
    ];
    expect(twice, isEmpty);
    await leave(tester);
  });

  testWidgets('it waits for each of them: every one brings a button, a mark or words that take room', (tester) async {
    const waited = [
      '/orders',
      '/settings/quotes',
      '/staff',
      '/waitlist',
      '/reservations',
      '/online/status',
      '/texts/unread',
      '/shipday',
    ];
    final early = <String>[], late = <String>[];
    for (final path in waited) {
      await signedIn(tester, but: (near) => near.took = (asked) => Duration(milliseconds: asked == path ? 200 : 10));
      await tester.pump(const Duration(milliseconds: 190));
      if (bar.evaluate().isNotEmpty) early.add(path);
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
      if (bar.evaluate().isEmpty) late.add(path);
      await leave(tester);
    }
    expect(early, isEmpty, reason: 'the bar stood there without them');
    expect(late, isEmpty);
  });

  testWidgets('a server is the first of the day as well', (tester) async {
    await signedIn(tester, role: 'server');
    expect(bar, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(quick('ahead'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('one slow answer holds it for 0.4 seconds at the most', (tester) async {
    await signedIn(tester, but: (near) => near.took = (path) => Duration(milliseconds: path == '/shipday' ? 1500 : 10));
    await tester.pump(const Duration(milliseconds: 390));
    expect(bar, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(bar, findsOneWidget);
    expect(quick('online'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));
    await leave(tester);
  });

  testWidgets('where no hub answers it is there from the first frame', (tester) async {
    final (t, _) = await signedIn(
      tester,
      but: (near) => near.hub.down = true,
      before: (t) async {
        t.hub.down = true;
        await t.api.health().then<void>((_) {}, onError: (Object _) {});
      },
    );
    expect(t.api.connection.value.isOnline, isFalse);
    expect(bar, findsOneWidget);
    await leave(tester);
  });

  testWidgets('and so it is for whoever signs in next', (tester) async {
    await signedIn(tester, before: homeHasRead);
    for (final id in ['reservations', 'ahead', 'deliveries', 'online']) {
      expect(quick(id), findsOneWidget, reason: id);
    }
    expect(wait, findsOneWidget);
    await leave(tester);
  });

  testWidgets('with drivers of our own too: who works here is known from the first frame', (tester) async {
    await signedIn(
      tester,
      before: (t) async {
        t.hub.shipday = null;
        await homeHasRead(t);
      },
    );
    expect(quick('deliveries'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('on a hub from before the online orders too', (tester) async {
    await signedIn(
      tester,
      before: (t) async {
        t.hub.online = null;
        await homeHasRead(t);
      },
    );
    expect(bar, findsOneWidget);
    expect(quick('online'), findsNothing);
    await leave(tester);
  });

  testWidgets('a manager is the first to be told of the online orders: the bar waits for them too', (tester) async {
    await signedIn(
      tester,
      // (a server had the screen before, whom nobody tells)
      before: (t) async {
        await Future.wait([
          t.api.health(),
          t.api.listOrders(status: 'open'),
          t.api.quotes(),
          t.api.waitlist(),
          t.api.reservations(),
          t.api.shipday(),
          t.api.staff(),
        ]);
      },
    );
    expect(bar, findsNothing);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
    expect(quick('online'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a manager who takes over a screen that a server left finds them as the last manager did', (
    tester,
  ) async {
    final (t, near) = await signedIn(tester, before: homeHasRead);
    await tester.pump(const Duration(milliseconds: 100));
    await leave(tester);
    t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
    await tester.pumpWidget(MaterialApp(home: theOrders(t)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(quick('online'), findsNothing);
    near.took = (_) => const Duration(seconds: 1);
    t.session.staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    t.session.notifyListeners();
    await tester.pump();
    expect(quick('online'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await leave(tester);
  });
}
