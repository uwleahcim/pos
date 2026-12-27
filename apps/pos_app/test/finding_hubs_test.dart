import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/hub_finder.dart';
import 'package:pos_app/screens/hubs_found.dart';
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/under_a_box.dart';
import 'package:pos_app/setting_search.dart';
import 'package:pos_app/settings.dart';

// A terminal's Settings with the device's own name and the hubs found on the network
// (docs/finding-hubs.md): the owner, 2026-12-05, "In settings, device name should default to the name of the
// device. Backend address should have a method to auto discover hubs on the same network."

const hub1 = FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000');
const hub2 = FoundHub(name: 'pos-hub2', address: 'http://172.19.1.180:8000');

class HandSearch extends ValueNotifier<HubsFound> implements HubSearch {
  HandSearch([super.value = const HubsFound(looking: true)]);
  bool stopped = false;
  @override
  void stop() => stopped = true;
}

/// A finder whose searches a test moves by hand.
class HandFinder implements HubFinder {
  HandFinder([this.first = const HubsFound(looking: true)]);
  final HubsFound first;
  final searches = <HandSearch>[];
  HandSearch get search => searches.single;

  @override
  HubSearch look() {
    final search = HandSearch(first);
    searches.add(search);
    return search;
  }
}

const nameBox = ValueKey('terminal:device');
const addressBox = ValueKey('terminal:endpoints');
const foundRow = ValueKey('terminal:hubs-found');
const save = ValueKey('settings-save');

String typedIn(WidgetTester tester, Key box) => tester.widget<TextField>(find.byKey(box)).controller!.text;
String? under(WidgetTester tester, Key box) =>
    (tester.widget<TextField>(find.byKey(box)).decoration!.helper as LineUnderBox?)?.words;
FilterChip chip(WidgetTester tester, FoundHub hub) => tester.widget<FilterChip>(find.byKey(HubsFoundRow.keyOf(hub)));

/// The Settings of a terminal: one that is being set up when [settings] is not given.
Future<Settings> pumpSettings(
  WidgetTester tester, {
  Settings? settings,
  HubFinder? finder,
  String ownName = '',
  Map<String, List<String>> heard = const {},
  Size size = const Size(390, 844),
}) async {
  final kept = settings ?? Settings(device: '', endpoints: const []);
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: PosTheme.light(),
      home: SettingsScreen(
        settings: kept,
        firstRun: !kept.isConfigured,
        finder: finder,
        ownName: ownName,
        namesAt: (base) async => heard[base],
      ),
    ),
  );
  await tester.pump();
  return kept;
}

void main() {
  group('a terminal that is being set up', () {
    testWidgets('starts with the device\'s own name in the box, and Save keeps it', (tester) async {
      final settings = await pumpSettings(tester, ownName: 'MichaelsMacBookPro');
      expect(typedIn(tester, nameBox), 'MichaelsMacBookPro');
      expect(under(tester, nameBox), 'Letters and digits, unique per terminal, e.g. bar1 or ipad3');
      expect(settings.device, '', reason: 'nothing is kept before Save');

      await tester.enterText(find.byKey(addressBox), 'http://172.19.1.179:8000');
      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.device, 'MichaelsMacBookPro');
      expect(settings.endpoints, ['http://172.19.1.179:8000']);
    });

    testWidgets('a name typed over the device\'s own is the one kept', (tester) async {
      final settings = await pumpSettings(tester, ownName: 'iPad');
      await tester.enterText(find.byKey(nameBox), 'bar1');
      await tester.enterText(find.byKey(addressBox), 'http://172.19.1.179:8000');
      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.device, 'bar1');
    });

    testWidgets('a box left empty is kept under the device\'s own name, not a made-up one', (tester) async {
      final settings = await pumpSettings(tester, ownName: 'iPad');
      await tester.enterText(find.byKey(nameBox), '');
      await tester.enterText(find.byKey(addressBox), 'http://172.19.1.179:8000');
      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.device, 'iPad');
    });

    testWidgets('a device that says nothing of itself gets a made-up name, as before', (tester) async {
      final settings = await pumpSettings(tester);
      expect(typedIn(tester, nameBox), '');
      await tester.enterText(find.byKey(addressBox), 'http://172.19.1.179:8000');
      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.device, matches(RegExp(r'^dev\d{4}$')));
    });

    testWidgets('a hub that is found is written into the addresses, lit in the line, and kept with Save', (
      tester,
    ) async {
      final finder = HandFinder();
      final settings = await pumpSettings(tester, finder: finder, ownName: 'iPad');
      expect(find.text('Looking for hubs…'), findsOneWidget);
      expect(typedIn(tester, addressBox), '');
      final box = tester.getRect(find.byKey(addressBox));
      final line = tester.getRect(find.byKey(foundRow));
      final next = tester.getRect(find.text('Printing & bills').first);

      finder.search.value = const HubsFound(hubs: [hub1]);
      await tester.pump();
      expect(typedIn(tester, addressBox), hub1.address);
      expect(chip(tester, hub1).selected, isTrue);
      // nothing moved: the line and the box stand where they stood, and so does what comes after them
      expect(tester.getRect(find.byKey(foundRow)), line);
      expect(tester.getRect(find.byKey(addressBox)), box);
      expect(tester.getRect(find.text('Printing & bills').first), next);
      expect(settings.endpoints, isEmpty, reason: 'nothing is kept before Save');

      // the standby comes up a moment later: after the first hub, and still nothing moves
      finder.search.value = const HubsFound(hubs: [hub1, hub2]);
      await tester.pump();
      expect(typedIn(tester, addressBox), '${hub1.address}\n${hub2.address}');
      expect(tester.getRect(find.byKey(addressBox)), box);
      expect(tester.getRect(find.text('Printing & bills').first), next);

      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.device, 'iPad');
      expect(settings.endpoints, [hub1.address, hub2.address]);
    });

    testWidgets('a hub found before the screen was drawn is in the box from the first frame', (tester) async {
      final finder = HandFinder(const HubsFound(hubs: [hub1]));
      await pumpSettings(tester, finder: finder);
      expect(typedIn(tester, addressBox), hub1.address);
      expect(chip(tester, hub1).selected, isTrue);
    });

    testWidgets('a name another screen of the hub has gets a number, and the line under the box says why', (
      tester,
    ) async {
      final finder = HandFinder();
      final settings = await pumpSettings(
        tester,
        finder: finder,
        ownName: 'iPad',
        heard: {
          hub1.address: ['bar1', 'iPad'],
        },
      );
      final box = tester.getRect(find.byKey(nameBox));
      final below = tester.getRect(find.byKey(addressBox));

      finder.search.value = const HubsFound(hubs: [hub1]);
      await tester.pump(); // the hub's answer
      await tester.pump();
      expect(typedIn(tester, nameBox), 'iPad2');
      expect(under(tester, nameBox), 'The hub already has a screen named iPad');
      expect(tester.getRect(find.byKey(nameBox)), box, reason: 'the line under the box has the room of both');
      expect(tester.getRect(find.byKey(addressBox)), below);

      await tester.tap(find.byKey(save));
      await tester.pump();
      expect(settings.device, 'iPad2');
    });

    testWidgets('an address typed by hand is not touched by a hub that is found, which is offered beside it', (
      tester,
    ) async {
      final finder = HandFinder();
      await pumpSettings(tester, finder: finder);
      await tester.enterText(find.byKey(addressBox), 'http://10.0.0.5:8000');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      finder.search.value = const HubsFound(hubs: [hub1]);
      await tester.pump();
      expect(typedIn(tester, addressBox), 'http://10.0.0.5:8000');
      expect(chip(tester, hub1).selected, isFalse);

      await tester.tap(find.byKey(HubsFoundRow.keyOf(hub1)));
      await tester.pump();
      expect(typedIn(tester, addressBox), 'http://10.0.0.5:8000\n${hub1.address}');
      expect(chip(tester, hub1).selected, isTrue);
    });
  });

  group('a terminal that is set up', () {
    Settings set() =>
        Settings(device: 'bar1', endpoints: const ['http://172.19.1.179:8000', 'https://pos.example.com']);

    testWidgets('keeps its name and its addresses whatever is found, and shows which hub it has', (tester) async {
      final finder = HandFinder();
      final settings = await pumpSettings(
        tester,
        settings: set(),
        finder: finder,
        ownName: 'iPad',
        heard: {
          hub1.address: ['bar1', 'iPad'],
        },
      );
      finder.search.value = const HubsFound(hubs: [hub1, hub2]);
      await tester.pump();
      await tester.pump();
      expect(typedIn(tester, nameBox), 'bar1');
      expect(typedIn(tester, addressBox), 'http://172.19.1.179:8000\nhttps://pos.example.com');
      expect(chip(tester, hub1).selected, isTrue);
      expect(chip(tester, hub2).selected, isFalse);
      expect(find.text('Changes not saved'), findsNothing, reason: 'nothing changed, so there is nothing to save');
      expect(settings.device, 'bar1');
    });

    testWidgets('a tap on a found standby puts it between the hub and the cloud, and the Save bar comes up', (
      tester,
    ) async {
      final finder = HandFinder(const HubsFound(hubs: [hub1, hub2]));
      final settings = await pumpSettings(tester, settings: set(), finder: finder);
      await tester.tap(find.byKey(HubsFoundRow.keyOf(hub2)));
      await tester.pump();
      expect(typedIn(tester, addressBox), 'http://172.19.1.179:8000\n${hub2.address}\nhttps://pos.example.com');
      expect(find.text('Changes not saved'), findsOneWidget);
      expect(settings.endpoints, ['http://172.19.1.179:8000', 'https://pos.example.com'], reason: 'not before Save');

      // and a second tap takes it out again: the bar goes with it
      await tester.tap(find.byKey(HubsFoundRow.keyOf(hub2)));
      await tester.pump();
      expect(typedIn(tester, addressBox), 'http://172.19.1.179:8000\nhttps://pos.example.com');
      expect(find.text('Changes not saved'), findsNothing);
    });

    testWidgets('the search runs while the screen is open, and is stopped when it closes', (tester) async {
      final finder = HandFinder();
      await pumpSettings(tester, settings: set(), finder: finder);
      expect(finder.search.stopped, isFalse);
      await tester.pumpWidget(const SizedBox());
      expect(finder.search.stopped, isTrue);
      // ignore: invalid_use_of_protected_member
      expect(finder.search.hasListeners, isFalse);
      // (what it says after that reaches nobody)
      finder.search.value = const HubsFound(hubs: [hub1]);
    });

    testWidgets('a system with no search shows no line, and the two boxes stand as they did', (tester) async {
      await pumpSettings(tester, settings: set());
      expect(find.byKey(foundRow), findsNothing);
      expect(typedIn(tester, nameBox), 'bar1');
    });

    testWidgets('the line fits a phone and a wide window without spilling', (tester) async {
      for (final size in const [Size(320, 640), Size(390, 844), Size(1180, 820)]) {
        final finder = HandFinder(const HubsFound(hubs: [hub1, hub2]));
        await pumpSettings(tester, settings: set(), finder: finder, size: size);
        expect(find.byKey(HubsFoundRow.keyOf(hub1)), findsOneWidget, reason: '$size');
        expect(tester.takeException(), isNull, reason: '$size');
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  test('"find hubs" in the search of Settings leads to the backend addresses', () {
    for (final typed in ['find hub', 'discover', 'automatic', 'look for hub']) {
      expect(
        findSettings(typed, terminalSettings).map((entry) => entry.row),
        contains('terminal:endpoints'),
        reason: typed,
      );
    }
  });
}
