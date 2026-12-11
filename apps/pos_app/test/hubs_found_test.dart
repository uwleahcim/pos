import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/hub_finder.dart';
import 'package:pos_app/screens/hubs_found.dart';
import 'package:pos_app/screens/theme.dart';

// The line of hubs found on the network, as it stands over the box of the backend addresses
// (docs/finding-hubs.md).

const hub1 = FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000');
const hub2 = FoundHub(name: 'pos-hub2', address: 'http://172.19.1.180:8000');
const hub3 = FoundHub(name: 'pos-hub3', address: 'http://172.19.1.181:8000');

/// A search a test moves by hand.
class HandSearch extends ValueNotifier<HubsFound> implements HubSearch {
  HandSearch([super.value = const HubsFound(looking: true)]);
  bool stopped = false;
  @override
  void stop() => stopped = true;
}

const below = ValueKey('below');
const row = ValueKey('row');

/// The line over a box of addresses, with something under both, in the app's own look.
Future<TextEditingController> pumpRow(
  WidgetTester tester,
  ValueListenable<HubsFound> search, {
  String typed = '',
  Size size = const Size(390, 844),
  double text = 1,
  ThemeData? theme,
}) async {
  final addresses = TextEditingController(text: typed);
  addTearDown(addresses.dispose);
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? PosTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              HubsFoundRow(key: row, search: search, addresses: addresses),
              TextField(controller: addresses, minLines: 3, maxLines: 6),
              const Text('below', key: below),
            ],
          ),
        ),
      ),
    ),
  );
  return addresses;
}

FilterChip chip(WidgetTester tester, Key key) => tester.widget<FilterChip>(find.byKey(key));

void main() {
  testWidgets('while it looks, the line says so on a button that cannot be tapped', (tester) async {
    final search = HandSearch();
    await pumpRow(tester, search);
    expect(find.text('Looking for hubs…'), findsOneWidget);
    expect(chip(tester, HubsFoundRow.none).onSelected, isNull);

    search.value = const HubsFound();
    await tester.pump();
    expect(find.text('No hub found'), findsOneWidget);
    expect(find.text('Looking for hubs…'), findsNothing);
    expect(chip(tester, HubsFoundRow.none).onSelected, isNull);
  });

  testWidgets('with no hub found, whoever asks is told both ways it looked, and the name the network would know', (
    tester,
  ) async {
    // (the owner, 2026-12-11: hubs on other networks. A hub there is found by its name, lib/hub_by_name.dart.)
    final search = HandSearch();
    await pumpRow(tester, search);
    expect(chip(tester, HubsFoundRow.none).tooltip, contains('by name'));

    search.value = const HubsFound();
    await tester.pump();
    final told = chip(tester, HubsFoundRow.none).tooltip!;
    expect(told, contains('on this network'));
    expect(told, contains('pos-hub1'));
    expect(told, contains('typed below'));
  });

  testWidgets('a found hub says where it is, whichever network that is on', (tester) async {
    await pumpRow(tester, HandSearch(const HubsFound(hubs: [hub1])));
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).tooltip, 'Found at http://172.19.1.179:8000. Tap to add it.');
    expect(
      tester
          .widget<Tooltip>(find.ancestor(of: find.byIcon(Icons.wifi_find_outlined), matching: find.byType(Tooltip)))
          .message,
      'Hubs found from this device',
    );
  });

  testWidgets('a device that may not look says so, and why to whoever asks', (tester) async {
    final search = HandSearch(const HubsFound(trouble: 'This device could not look for hubs on its network (no).'));
    await pumpRow(tester, search);
    expect(find.text('Cannot look for hubs here'), findsOneWidget);
    expect(chip(tester, HubsFoundRow.none).tooltip, 'This device could not look for hubs on its network (no).');
  });

  testWidgets('a hub that is found is a button with its name, and nothing under the line moves', (tester) async {
    final search = HandSearch();
    await pumpRow(tester, search);
    final before = tester.getRect(find.byKey(below));
    final line = tester.getSize(find.byKey(row));

    search.value = const HubsFound(hubs: [hub1]);
    await tester.pump();
    expect(find.text('pos-hub1'), findsOneWidget);
    expect(find.byKey(HubsFoundRow.none), findsNothing);
    expect(tester.getRect(find.byKey(below)), before);
    expect(tester.getSize(find.byKey(row)), line);

    search.value = const HubsFound(hubs: [hub1, hub2]);
    await tester.pump();
    expect(tester.getRect(find.byKey(below)), before);
    expect(tester.getSize(find.byKey(row)), line);
  });

  testWidgets('a button keeps its place: a hub found later goes to the end, one that leaves stays', (tester) async {
    // (the standby happened to answer first)
    final search = HandSearch(const HubsFound(hubs: [hub2]));
    await pumpRow(tester, search);
    final second = tester.getRect(find.byKey(HubsFoundRow.keyOf(hub2)));

    search.value = const HubsFound(hubs: [hub1, hub2]);
    await tester.pump();
    expect(tester.getRect(find.byKey(HubsFoundRow.keyOf(hub2))), second, reason: 'nothing slides under a finger');
    final first = tester.getRect(find.byKey(HubsFoundRow.keyOf(hub1)));
    expect(first.left, greaterThan(second.right));

    // the standby leaves the network (it restarts): its button stays, and so does the other's place
    search.value = const HubsFound(hubs: [hub1]);
    await tester.pump();
    expect(tester.getRect(find.byKey(HubsFoundRow.keyOf(hub2))), second);
    expect(tester.getRect(find.byKey(HubsFoundRow.keyOf(hub1))), first);
    search.value = const HubsFound();
    await tester.pump();
    expect(find.byKey(HubsFoundRow.none), findsNothing);
    expect(tester.getRect(find.byKey(HubsFoundRow.keyOf(hub1))), first);
  });

  testWidgets('a search that was swapped for another is followed, and the first let go', (tester) async {
    final one = HandSearch(const HubsFound(hubs: [hub1]));
    final other = HandSearch(const HubsFound(hubs: [hub2]));
    final addresses = TextEditingController();
    addTearDown(addresses.dispose);
    Widget line(HandSearch search) => MaterialApp(
      theme: PosTheme.light(),
      home: Scaffold(
        body: HubsFoundRow(search: search, addresses: addresses),
      ),
    );
    await tester.pumpWidget(line(one));
    await tester.pumpWidget(line(other));
    expect(find.text('pos-hub1'), findsOneWidget);
    expect(find.text('pos-hub2'), findsOneWidget);
    // ignore: invalid_use_of_protected_member
    expect(one.hasListeners, isFalse);
    other.value = const HubsFound(hubs: [hub2, hub3]);
    await tester.pump();
    expect(find.text('pos-hub3'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    // ignore: invalid_use_of_protected_member
    expect(other.hasListeners, isFalse);
  });

  testWidgets('the line keeps its height at the largest letters too', (tester) async {
    final search = HandSearch();
    await pumpRow(tester, search, text: 2);
    final before = tester.getRect(find.byKey(below));
    search.value = const HubsFound(hubs: [hub1, hub2]);
    await tester.pump();
    expect(tester.getRect(find.byKey(below)), before);
    search.value = const HubsFound(hubs: [hub1, hub2], trouble: 'no');
    await tester.pump();
    expect(tester.getRect(find.byKey(below)), before);
  });

  testWidgets('a tap puts the hub\'s address into the box and lights the button; another takes it out', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub1, hub2]));
    final addresses = await pumpRow(tester, search);
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isFalse);

    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub1)));
    await tester.pump();
    expect(addresses.text, hub1.address);
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isTrue);
    expect(chip(tester, HubsFoundRow.keyOf(hub2)).selected, isFalse);

    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub2)));
    await tester.pump();
    expect(addresses.text, '${hub1.address}\n${hub2.address}');

    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub1)));
    await tester.pump();
    expect(addresses.text, hub2.address);
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isFalse);
    expect(chip(tester, HubsFoundRow.keyOf(hub2)).selected, isTrue);
  });

  testWidgets('the first hub goes over its standby in the box, whichever was tapped first', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub2]));
    final addresses = await pumpRow(tester, search);
    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub2)));
    await tester.pump();
    search.value = const HubsFound(hubs: [hub1, hub2]);
    await tester.pump();
    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub1)));
    await tester.pump();
    expect(addresses.text, '${hub1.address}\n${hub2.address}');
  });

  testWidgets('a hub goes after the hubs in the box and before the cloud', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub1, hub2]));
    final addresses = await pumpRow(tester, search, typed: '${hub1.address}\nhttps://pos.example.com');
    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub2)));
    await tester.pump();
    expect(addresses.text, '${hub1.address}\n${hub2.address}\nhttps://pos.example.com');
  });

  testWidgets('the buttons follow what is typed in the box by hand', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub1]));
    await pumpRow(tester, search);
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isFalse);
    // (typed the short way: no http, a stroke at the end)
    await tester.enterText(find.byType(TextField), '172.19.1.179:8000/');
    await tester.pump();
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isTrue);
    await tester.enterText(find.byType(TextField), '172.19.1.17');
    await tester.pump();
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isFalse);
  });

  testWidgets('a picked hub is lit, with no tick', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub1]));
    await pumpRow(tester, search, typed: hub1.address);
    final picked = chip(tester, HubsFoundRow.keyOf(hub1));
    expect(picked.selected, isTrue);
    // the look is the theme's (theme.dart): the button says nothing of its own about a tick or a colour
    expect(picked.showCheckmark, isNull);
    expect(picked.avatar, isNull);
    expect(picked.selectedColor, isNull);
    expect(picked.labelStyle, isNull);
    expect(ChipTheme.of(tester.element(find.byKey(HubsFoundRow.keyOf(hub1)))).showCheckmark, isFalse);
  });

  testWidgets('two hubs that go by one name are told apart by where they are', (tester) async {
    const twin = FoundHub(name: 'pos-hub1', address: 'http://172.19.1.200:8000');
    final search = HandSearch(const HubsFound(hubs: [hub1, twin, hub2]));
    await pumpRow(tester, search, size: const Size(900, 700));
    expect(find.text('pos-hub1 · 172.19.1.179'), findsOneWidget);
    expect(find.text('pos-hub1 · 172.19.1.200'), findsOneWidget);
    expect(find.text('pos-hub2'), findsOneWidget);
  });

  testWidgets('more hubs than a phone is wide are reached by moving the line sideways', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub1, hub2, hub3]));
    final addresses = await pumpRow(tester, search, size: const Size(320, 640));
    final before = tester.getRect(find.byKey(below));
    await tester.dragUntilVisible(
      find.byKey(HubsFoundRow.keyOf(hub3)),
      find.descendant(of: find.byKey(row), matching: find.byType(SingleChildScrollView)),
      const Offset(-80, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(HubsFoundRow.keyOf(hub3)));
    await tester.pump();
    expect(addresses.text, hub3.address);
    expect(tester.getRect(find.byKey(below)).top, before.top);
  });

  testWidgets('the line reads the same in the dark look', (tester) async {
    final search = HandSearch(const HubsFound(hubs: [hub1]));
    await pumpRow(tester, search, theme: PosTheme.dark(), typed: hub1.address);
    expect(chip(tester, HubsFoundRow.keyOf(hub1)).selected, isTrue);
  });
}
