import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/enrolled_screens.dart';
import 'package:pos_app/hub_tls.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/screens_screen.dart';
import 'package:pos_app/screens/settings_screen.dart';

import 'hub.dart';
import 'keychain.dart';
import 'location_rows.dart';

/// Each screen's own key (docs/screens.md), on the screens: a manager enrolls this screen from its Settings
/// with a PIN typed here, and under Location, Screens, sees every screen, takes a key back, and turns the
/// rule on once every screen is enrolled.

String textOf(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;

Future<Terminal> pumpThisScreen(WidgetTester tester, {void Function(Hub hub)? hub}) async {
  final t = await terminal(tester);
  hub?.call(t.hub);
  tester.view.physicalSize = wholeSettings;
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(settings: t.settings, api: t.api),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

Future<void> bringUpSetting(WidgetTester tester, String key) async {
  final row = find.byKey(ValueKey(key));
  if (row.evaluate().isEmpty) {
    final list = find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(row, 200, scrollable: list, maxScrolls: 200);
  }
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
}

Future<void> typePin(WidgetTester tester, String pin) async {
  await tester.enterText(find.byType(TextField).last, pin);
  await tester.pumpAndSettle();
}

Future<Terminal> pumpScreens(
  WidgetTester tester, {
  void Function(Hub hub)? hub,
  String? myKey,
  List<EnrolledScreens>? told,
}) async {
  final t = await terminal(tester);
  hub?.call(t.hub);
  if (myKey != null) await t.settings.saveScreenKey(key: myKey, screenId: myKey.substring(4), name: 't1');
  final screens = (await t.api.enrolledScreens('tok-admin'))!;
  tester.view.physicalSize = const Size(700, 1600);
  await tester.pumpWidget(
    MaterialApp(
      home: ScreensScreen(
        api: t.api,
        token: 'tok-admin',
        screens: screens,
        onChanged: told?.add,
        now: () => DateTime.fromMillisecondsSinceEpoch(Hub.staffAtMs),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return t;
}

void main() {
  group('this screen, in Settings', () {
    testWidgets('a manager PIN typed here enrolls the screen, and the key is kept on the device', (tester) async {
      final t = await pumpThisScreen(tester);
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(find.text('This screen is not enrolled'), findsOneWidget);
      expect(textOf(tester, 'screen-line'), contains('Not enrolled'));
      expect(textOf(tester, 'screen-line'), contains('still takes calls from every screen'));
      await tester.tap(find.byKey(const ValueKey('enroll')));
      await tester.pumpAndSettle();
      await typePin(tester, '9999');
      await tester.pumpAndSettle();
      expect(t.settings.enrolled, isTrue);
      expect(t.settings.screenKey, 'key-s1');
      expect((t.settings.screenName, t.settings.screenBy), ('t1', 'Mike'));
      expect(t.hub.screensAuth, 'Bearer tok-admin', reason: 'the enrollment carries the session the PIN bought');
      expect(find.text('This screen is enrolled'), findsOneWidget);
      expect(textOf(tester, 'screen-line'), startsWith('Enrolled as t1 by Mike'));
      expect(textOf(tester, 'screen-line'), isNot(contains('keychain')), reason: 'this device has none for the app');
      expect(find.text('Enroll again'), findsOneWidget);
      // from here every call carries the key
      await t.api.devicesSeen();
      expect(t.hub.screenKeys.last, 'key-s1');
    });

    testWidgets('a server\'s PIN enrolls nothing', (tester) async {
      final t = await pumpThisScreen(tester);
      await bringUpSetting(tester, 'terminal:this-screen');
      await tester.tap(find.byKey(const ValueKey('enroll')));
      await tester.pumpAndSettle();
      await typePin(tester, '1111');
      await tester.pumpAndSettle();
      expect(t.settings.enrolled, isFalse);
      expect(t.hub.screensKept, isEmpty);
      expect(find.textContaining('Only a manager'), findsOneWidget);
    });

    testWidgets('a hub older than the keys says so, and offers nothing', (tester) async {
      await pumpThisScreen(tester, hub: (hub) => hub.screensKept = null);
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(textOf(tester, 'screen-line'), contains('older than screen keys'));
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('enroll'))).onPressed, isNull);
    });

    testWidgets('a key the hub does not know is said under the line, with the way out', (tester) async {
      final t = await terminal(tester);
      final kept = DateTime(2020, 11, 3).millisecondsSinceEpoch;
      await t.settings.saveScreenKey(key: 'key-gone', screenId: 'gone', name: 't1', by: 'Mike', atMs: kept);
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(
        textOf(tester, 'screen-line'),
        startsWith('Enrolled as t1 by Mike on Nov 3, 2020. The hub does not know this key: enroll again.'),
      );
    });

    testWidgets('on a device with a keychain the line says the key is there, for this device alone', (tester) async {
      final keychain = Keychain();
      final t = await terminal(tester, keys: keychain.keys);
      await t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1', by: 'Mike');
      expect(keychain.held, {'screen_key': 'key-s1'});
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(
        textOf(tester, 'screen-line'),
        startsWith('Enrolled as t1 by Mike. Its key is in this device\'s keychain, for this device alone.'),
      );
    });

    testWidgets('a key the keychain did not take is said, and where it is instead', (tester) async {
      final keychain = Keychain()..refuses = true;
      final t = await terminal(tester, keys: keychain.keys);
      await t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1', by: 'Mike');
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(textOf(tester, 'screen-line'), contains('The keychain did not take its key'));
      expect(textOf(tester, 'screen-line'), contains('which a backup of this device carries'));
      expect(t.settings.screenKey, 'key-s1', reason: 'the screen is enrolled all the same');
    });

    testWidgets('the line says until when the key is good, and whether this hub makes it again', (tester) async {
      final t = await terminal(tester);
      t.hub.screensKept!.add(Hub.onScreens('s1', 't1'));
      await t.settings.saveScreenKey(key: Hub.screenToken('s1'), screenId: 's1', name: 't1', by: 'Mike');
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(textOf(tester, 'screen-line'), startsWith('Enrolled as t1 by Mike'));
      expect(textOf(tester, 'screen-line'), contains('Key good until Mar 17, 2030, made again as the screen is used.'));
      // the cloud, or a hub restored from before this screen was enrolled: no line for it, so no key again
      t.hub.screenListed = false;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(textOf(tester, 'screen-line'), contains('Key good until Mar 17, 2030, and this hub has no list'));
    });

    testWidgets('a key that ran out where the hub has no line for it is said, with the way out', (tester) async {
      final t = await terminal(tester);
      t.hub.expiredKeys.add('key-gone');
      await t.settings.saveScreenKey(key: 'key-gone', screenId: 'gone', name: 't1', by: 'Mike');
      tester.view.physicalSize = wholeSettings;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(settings: t.settings, api: t.api),
        ),
      );
      await tester.pumpAndSettle();
      await bringUpSetting(tester, 'terminal:this-screen');
      expect(
        textOf(tester, 'screen-line'),
        contains('This key ran out, and this hub has no list to make it again from'),
      );
    });
  });

  group('the Screens row under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, {void Function(Hub hub)? hub}) async {
      final t = await terminal(tester);
      hub?.call(t.hub);
      tester.view.physicalSize = wholeLocation;
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', staffId: 's3', device: 't1'),
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('the row says how the screens stand and opens the list', (tester) async {
      await pumpLocation(
        tester,
        hub: (hub) => hub
          ..screensKept = [Hub.onScreens('s1', 'ipad1'), Hub.onScreens('s2', 'mac1')]
          ..devices = ['ipad1', 'laptop'],
      );
      await bringUp(tester, 'screens');
      final row = tester.widget<ListTile>(find.byKey(const ValueKey('screens')));
      expect(
        (row.subtitle! as Text).data,
        '2 screens enrolled, 1 heard from without a key · every screen still let in',
      );
      await tester.tap(find.byKey(const ValueKey('screens')));
      await tester.pumpAndSettle();
      expect(find.byType(ScreensScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('screen:s1')), findsOneWidget);
      expect(find.byKey(const ValueKey('unenrolled:laptop')), findsOneWidget);
    });

    testWidgets('on a hub older than the keys the row says so and opens nothing', (tester) async {
      await pumpLocation(tester, hub: (hub) => hub.screensKept = null);
      await bringUp(tester, 'screens');
      final row = tester.widget<ListTile>(find.byKey(const ValueKey('screens')));
      expect((row.subtitle! as Text).data, contains('older than screen keys'));
      expect(row.onTap, isNull);
    });
  });

  group('the list of screens', () {
    testWidgets('a key is taken back after a word of warning, and the row that led here is told', (tester) async {
      final told = <EnrolledScreens>[];
      final t = await pumpScreens(
        tester,
        hub: (hub) => hub.screensKept = [Hub.onScreens('s1', 'ipad1'), Hub.onScreens('s2', 'mac1')],
        myKey: 'key-s1',
        told: told,
      );
      expect(find.byKey(const ValueKey('revoke:s1')), findsNothing, reason: 'not this screen\'s own');
      await tester.tap(find.byKey(const ValueKey('revoke:s2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('revoke-ask')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('revoke-yes')));
      await tester.pumpAndSettle();
      expect(t.hub.screensKept!.last['revoked_ms'], isNotNull);
      expect(find.byKey(const ValueKey('revoke:s2')), findsNothing);
      expect(find.text('1 key taken back'), findsOneWidget);
      expect(told.last.live.map((s) => s.screenId), ['s1']);
      expect(find.text('mac1 is turned away from its next call on'), findsOneWidget);
    });

    // The key was gone and stood in the list all the same, with its button beside it, until the page was opened anew.
    testWidgets('a key that was taken back is off the list though the list was lost on its way', (tester) async {
      final told = <EnrolledScreens>[];
      final t = await pumpScreens(
        tester,
        hub: (hub) => hub.screensKept = [Hub.onScreens('s1', 'ipad1'), Hub.onScreens('s2', 'mac1')],
        myKey: 'key-s1',
        told: told,
      );
      await tester.tap(find.byKey(const ValueKey('revoke:s2')));
      await tester.pumpAndSettle();
      t.hub.cut.add('/screens');
      await tester.tap(find.byKey(const ValueKey('revoke-yes')));
      await tester.pumpAndSettle();
      expect(t.hub.cut, isEmpty);
      expect(find.byKey(const ValueKey('revoke:s2')), findsNothing);
      expect(told.last.live.map((s) => s.screenId), ['s1']);
    });

    testWidgets('the rule is turned on from an enrolled screen, and not from one that is not', (tester) async {
      final t = await pumpScreens(tester, hub: (hub) => hub.screensKept = [Hub.onScreens('s1', 'ipad1')]);
      final off = tester.widget<SwitchListTile>(find.byKey(const ValueKey('screens-rule')));
      expect(off.value, isFalse);
      expect(off.onChanged, isNull, reason: 'this screen is not enrolled: the rule would shut it out');
      expect(textOf(tester, 'screens-rule-line'), contains('Enroll this screen first'));
      // enrolled, the switch is live
      await t.settings.saveScreenKey(key: 'key-s1', screenId: 's1', name: 't1');
      await tester.pumpWidget(const SizedBox());
      final screens = (await t.api.enrolledScreens('tok-admin'))!;
      await tester.pumpWidget(
        MaterialApp(
          home: ScreensScreen(api: t.api, token: 'tok-admin', screens: screens),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('screens-rule')));
      await tester.pumpAndSettle();
      expect(t.hub.enrolledOnly, isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('screens-rule'))).value, isTrue);
      expect(textOf(tester, 'screens-rule-line'), startsWith('A screen without a key is turned away'));
      // and off again
      await tester.tap(find.byKey(const ValueKey('screens-rule')));
      await tester.pumpAndSettle();
      expect(t.hub.enrolledOnly, isFalse);
    });

    testWidgets('a hub without a secret is told its keys do not outlast a restart', (tester) async {
      await pumpScreens(tester, hub: (hub) => hub.screensKeptKeys = false);
      expect(find.byKey(const ValueKey('screens-unkept')), findsOneWidget);
      expect(find.byKey(const ValueKey('screens-none')), findsOneWidget);
    });
  });

  group('encrypted (docs/tls.md)', () {
    testWidgets('a screen takes the hub\'s authority when Settings opens, and says it reaches the hub encrypted', (
      tester,
    ) async {
      final t = await pumpThisScreen(tester, hub: (hub) => hub.servesTls = true);
      expect(t.settings.hubAuthority?.port, 8443);
      await bringUpSetting(tester, 'terminal:encrypted');
      await tester.pumpAndSettle();
      expect(textOf(tester, 'tls-line'), contains('reaches the hub over https (port 8443)'));
      // (a line may end after each of its colons, where it is wider than the line: nowhere else)
      expect(
        textOf(tester, 'tls-line').split('\u200B').join(),
        contains('alone: 3A:CC:7E:DD:29:E2:67:ED… On the hub,'),
      );
      await t.api.health();
      expect(t.hub.overHttps, contains('/health'));
    });

    testWidgets('a hub that serves no https is said, and nothing is taken', (tester) async {
      final t = await pumpThisScreen(tester);
      expect(t.settings.hubAuthority, isNull);
      await bringUpSetting(tester, 'terminal:encrypted');
      expect(textOf(tester, 'tls-line'), startsWith('Plain http'));
      expect(find.byKey(const ValueKey('forget-authority')), findsNothing);
    });

    testWidgets('the authority is forgotten by hand, and taken again from the hub', (tester) async {
      final t = await pumpThisScreen(tester, hub: (hub) => hub.servesTls = true);
      await bringUpSetting(tester, 'forget-authority');
      await tester.tap(find.byKey(const ValueKey('forget-authority')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('forget-authority-sure')));
      await tester.pumpAndSettle();
      expect(t.settings.hubAuthority?.port, 8443, reason: 'asked again at once, as Settings does when it opens');
    });

    testWidgets('the rule on plain http is turned on from a screen that reaches the hub encrypted', (tester) async {
      await pumpScreens(tester, hub: (hub) => hub.servesTls = true);
      final off = tester.widget<SwitchListTile>(find.byKey(const ValueKey('screens-encrypted-rule')));
      expect(off.value, isFalse);
      expect(off.onChanged, isNull, reason: 'this screen holds no authority yet');
      expect(textOf(tester, 'screens-encrypted-line'), contains('does not reach the hub encrypted yet'));
    });

    testWidgets('and turned on over https', (tester) async {
      final t = await pumpScreens(tester, hub: (hub) => hub.servesTls = true);
      await t.settings.saveHubAuthority(HubAuthority.fromJson(Hub.tls)!);
      await tester.pumpWidget(
        MaterialApp(
          home: ScreensScreen(
            api: t.api,
            token: 'tok-admin',
            screens: (await t.api.enrolledScreens('tok-admin'))!,
            now: () => DateTime.fromMillisecondsSinceEpoch(Hub.staffAtMs),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('screens-encrypted-rule')));
      await tester.pumpAndSettle();
      expect(t.hub.encryptedOnly, isTrue);
      expect(t.hub.overHttps, contains('/screens/rule'));
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('screens-encrypted-rule'))).value, isTrue);
      expect(textOf(tester, 'screens-encrypted-line'), startsWith('A screen that calls in plain http is turned away'));
    });

    testWidgets('a hub that serves no https shows no such switch', (tester) async {
      await pumpScreens(tester);
      expect(find.byKey(const ValueKey('screens-encrypted-rule')), findsNothing);
    });
  });
}
