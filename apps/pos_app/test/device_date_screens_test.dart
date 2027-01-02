import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/status_bar.dart';

import 'device_date_test.dart' show api, handshake, notOurs, notYet, ranOut, settings;
import 'hub.dart' show wholeSettings;
import 'screens_screen_test.dart' show bringUpSetting, textOf;

/// What the screens say on a device whose own date or time is wrong (docs/tls.md, "A device with a wrong
/// date"; the calls are in device_date_test.dart): Settings names the date and time the device has and
/// says to set it, and the status card says the same under "What the system said".

/// What a device at work has saved: its menu, read a moment ago. Nothing else of the saved reads is asked
/// for by the status card or by the one call these tests make.
class MenuSaved implements ReadCache {
  @override
  bool get hasMenu => true;

  @override
  DateTime? get menuAt => DateTime.now();

  @override
  bool has(String name) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  group('what the screens say', () {
    /// Settings, at Encrypted, on a device whose calls to the hub fail at the handshake with what [failing]
    /// gives at that moment (null: they go through).
    Future<PosApi> settingsScreen(WidgetTester tester, {required Object? Function() failing}) async {
      final kept = await settings();
      final hub = api(kept, lan: failing);
      tester.view
        ..physicalSize = wholeSettings
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: kept, api: hub),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:encrypted');
      return hub;
    }

    testWidgets('Settings, Encrypted: the date and time this device has, and to set it; not to forget anything', (
      tester,
    ) async {
      final hub = await settingsScreen(tester, failing: () => handshake(notYet));
      final line = textOf(tester, 'tls-line');
      expect(line, contains('10.27.1.224'));
      expect(line, contains('is not good at the date and time this device has, Jan 1, 2001, 9:05 AM'));
      expect(line, contains('If that is wrong, set the date and time on this device'));
      expect(line, endsWith('If it is right, the hub\'s own date is off.'), reason: 'the other way it can be');
      expect(line, isNot(contains('forget')));
      expect(find.text('Not encrypted'), findsOneWidget);
      hub.dispose();
    });

    testWidgets('Settings, Encrypted: a certificate that is not the hub\'s is said as before', (tester) async {
      final hub = await settingsScreen(tester, failing: () => handshake(notOurs));
      final line = textOf(tester, 'tls-line');
      expect(line, contains('The certificate at 10.27.1.224 is not the hub\'s'));
      expect(line, contains('forget the authority here'));
      expect(line, isNot(contains('date')));
      hub.dispose();
    });

    testWidgets('Settings, open, follows a certificate that is then turned away for another reason', (tester) async {
      // the same address both times: only what was found of the certificate changes
      Object failing = handshake(notYet);
      final hub = await settingsScreen(tester, failing: () => failing);
      expect(textOf(tester, 'tls-line'), contains('Jan 1, 2001, 9:05 AM'));
      failing = handshake(notOurs);
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      await tester.pump();
      expect(textOf(tester, 'tls-line'), contains('The certificate at 10.27.1.224 is not the hub\'s'));
      failing = handshake(ranOut);
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      await tester.pump();
      expect(textOf(tester, 'tls-line'), contains('is not good at the date and time this device has'));
      hub.dispose();
    });

    testWidgets('Settings, open, says so when a certificate is first turned away, and when calls go through again', (
      tester,
    ) async {
      Object? failing;
      final hub = await settingsScreen(tester, failing: () => failing);
      expect(textOf(tester, 'tls-line'), isNot(contains('10.27.1.224 is not')));
      failing = handshake(notOurs); // nothing in doubt about the clock: only the address is new
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      await tester.pump();
      expect(textOf(tester, 'tls-line'), contains('The certificate at 10.27.1.224 is not the hub\'s'));
      failing = null;
      await hub.health();
      await tester.pump();
      expect(textOf(tester, 'tls-line'), isNot(contains('10.27.1.224 is not')));
      hub.dispose();
    });

    testWidgets('the status card names the date in its first line, and what the system said under it', (tester) async {
      final kept = await settings();
      final hub = api(kept, lan: () => handshake(notYet));
      final outbox = Outbox(hub, kept, store: MemoryStore());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [StatusIcon(api: hub, outbox: outbox)],
            ),
          ),
        ),
      );
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('status')));
      await tester.pumpAndSettle();
      // the first line under "Not connected" (the card under it says the same, and what to do)
      expect(find.descendant(of: find.byType(ListTile).first, matching: find.text(clockLooksWrong)), findsOneWidget);
      final said = tester.widget<ListTile>(find.byKey(const ValueKey('what-the-system-said'))).subtitle! as Text;
      expect(said.data, contains('Jan 1, 2001, 9:05 AM'));
      expect(said.data, contains('set the date and time on this device'));
      outbox.dispose();
      hub.dispose();
    });

    /// The status card, open, on a device whose calls fail at the handshake with [failing].
    Future<PosApi> statusCard(WidgetTester tester, {required Object failing, ReadCache? cache}) async {
      final kept = await settings();
      final hub = api(kept, lan: () => failing, cache: cache);
      final outbox = Outbox(hub, kept, store: MemoryStore());
      addTearDown(hub.dispose);
      addTearDown(outbox.dispose);
      tester.view
        ..physicalSize = wholeSettings
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [StatusIcon(api: hub, outbox: outbox)],
            ),
          ),
        ),
      );
      await expectLater(hub.health(), throwsA(isA<ApiException>()));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('status')));
      await tester.pumpAndSettle();
      return hub;
    }

    testWidgets('on a device at work the card says the clock and to set it, not that hubs and internet are down', (
      tester,
    ) async {
      await statusCard(tester, failing: handshake(notYet), cache: MenuSaved());
      expect(find.text('Capturing only'), findsOneWidget);
      expect(find.textContaining('$clockLooksWrong; orders are kept on this screen'), findsOneWidget);
      expect(find.textContaining('The hub is not answering'), findsNothing);
      // what to do, in the card that says what still works
      expect(find.byKey(const ValueKey('runbook:capturing')), findsOneWidget);
      expect(find.text('$clockLooksWrong: taking orders only'), findsOneWidget);
      expect(find.text('Hubs and internet down: taking orders only'), findsNothing);
      final lines = [
        for (final text in tester.widgetList<Text>(
          find.descendant(of: find.byKey(const ValueKey('runbook:capturing')), matching: find.bySubtype<Text>()),
        ))
          text.data ?? '',
      ].where((line) => line.trim() != '•').toList();
      expect(lines[1], startsWith('Set the date and time in this device\'s own settings'), reason: 'first: the cure');
      expect(lines, contains(startsWith('Take the order as usual')), reason: 'what still works is the same');
      expect(lines, contains(startsWith('Nothing prints')));
      expect(lines.join(' '), isNot(contains('ten minutes')), reason: 'waiting cures nothing here');
    });

    testWidgets('with no menu saved the card says to set the clock, not to check the addresses', (tester) async {
      await statusCard(tester, failing: handshake(notYet));
      expect(find.byKey(const ValueKey('runbook:lost')), findsOneWidget);
      expect(find.text(clockLooksWrong), findsWidgets);
      expect(find.textContaining('Set the date and time in this device\'s own settings'), findsOneWidget);
      expect(find.textContaining('check the addresses in Settings'), findsNothing);
      expect(find.text('Not connected, and no menu saved on this screen'), findsNothing);
    });

    testWidgets('a hub that is simply away has the card it always had', (tester) async {
      await statusCard(tester, failing: const SocketException('Connection refused'), cache: MenuSaved());
      expect(find.text('Hubs and internet down: taking orders only'), findsOneWidget);
      expect(find.text('The hub is not answering; orders are kept on this screen'), findsOneWidget);
      expect(find.textContaining('ten minutes'), findsOneWidget);
      expect(find.textContaining('Set the date and time'), findsNothing);
    });

    testWidgets('and says for how long, from the first minute on', (tester) async {
      final hub = await statusCard(tester, failing: const SocketException('Connection refused'), cache: MenuSaved());
      DateTime ago(Duration time) => DateTime.now().subtract(time + const Duration(seconds: 20));
      Future<void> show(Connection now) async {
        hub.connection.value = now;
        await tester.pumpAndSettle();
      }

      await show(Connection(error: hubAway, capturing: true, since: ago(const Duration(minutes: 4))));
      expect(find.text('The hub has not answered for 4 min; orders are kept on this screen'), findsOneWidget);
      await show(Connection(error: clockLooksWrong, capturing: true, since: ago(const Duration(minutes: 4))));
      expect(find.text('$clockLooksWrong; orders are kept on this screen'), findsOneWidget);
      // on a backup, which hub it is that is away
      final usual = hub.settings.endpoints.first;
      await show(Connection(endpoint: 'http://cloud:8000', since: ago(Duration.zero)));
      expect(find.text('The usual hub ($usual) is not answering'), findsOneWidget);
      await show(Connection(endpoint: 'http://cloud:8000', since: ago(const Duration(minutes: 65))));
      expect(find.text('The usual hub ($usual) has not answered for 1 h 5 min'), findsOneWidget);
    });
  });
}
