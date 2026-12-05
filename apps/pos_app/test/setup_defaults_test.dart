import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/hub_finder.dart';
import 'package:pos_app/screens/setup_defaults.dart';

// What a terminal's Settings fill in by themselves (docs/finding-hubs.md): the device's own name, with a
// number when the hub says another screen has it, and the hubs found on a terminal that keeps no address.

const hub1 = FoundHub(name: 'pos-hub1', address: 'http://172.19.1.179:8000');
const hub2 = FoundHub(name: 'pos-hub2', address: 'http://172.19.1.180:8000');

/// The two boxes of the screen, and what the hubs are asked.
class Boxes {
  Boxes({String name = '', String addresses = ''})
    : name = TextEditingController(text: name),
      addresses = TextEditingController(text: addresses);

  final TextEditingController name;
  final TextEditingController addresses;
  final nameFocus = FocusNode();
  final addressesFocus = FocusNode();

  /// What each hub hears from, by its address; a hub that is not here does not answer.
  final heard = <String, List<String>>{};
  final asked = <String>[];

  Future<List<String>?> namesAt(String base) async {
    asked.add(base);
    return heard[base];
  }

  SetupDefaults defaults({String ownName = '', bool fillsAddresses = false}) {
    final made = SetupDefaults(
      name: name,
      addresses: addresses,
      nameFocus: nameFocus,
      addressesFocus: addressesFocus,
      ownName: ownName,
      fillsAddresses: fillsAddresses,
      namesAt: namesAt,
    );
    addTearDown(() {
      made.dispose();
      name.dispose();
      addresses.dispose();
      nameFocus.dispose();
      addressesFocus.dispose();
    });
    return made;
  }
}

Future<void> answered() => Future<void>.delayed(Duration.zero);

void main() {
  group('the name', () {
    test('a terminal with no name starts with the device\'s own in the box', () {
      final boxes = Boxes();
      final defaults = boxes.defaults(ownName: 'MichaelsMacBookPro');
      expect(boxes.name.text, 'MichaelsMacBookPro');
      expect(defaults.nameToKeep, 'MichaelsMacBookPro');
      expect(defaults.note.value, isNull);
    });

    test('a name the terminal keeps is never changed, and no hub is asked about it', () async {
      final boxes = Boxes(name: 'bar1')..heard[hub1.address] = ['bar1', 'iPad'];
      final defaults = boxes.defaults(ownName: 'iPad')..found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.name.text, 'bar1');
      expect(defaults.nameToKeep, 'bar1');
      expect(defaults.note.value, isNull);
      expect(boxes.asked, isEmpty);
    });

    test('a device that says nothing of itself leaves the box empty, as before', () async {
      final boxes = Boxes()..heard[hub1.address] = ['bar1'];
      final defaults = boxes.defaults()..found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.name.text, '');
      expect(defaults.nameToKeep, '');
      expect(boxes.asked, isEmpty);
    });

    test('a box left empty is kept as the device\'s own name', () {
      final boxes = Boxes();
      final defaults = boxes.defaults(ownName: 'iPad');
      boxes.name.text = '';
      expect(defaults.nameToKeep, 'iPad');
      boxes.name.text = '  ';
      expect(defaults.nameToKeep, 'iPad');
    });

    test('a name another screen of the hub has gets the first free number, and the line says why', () async {
      final boxes = Boxes()..heard[hub1.address] = ['bar1', 'ipad', 'iPad2'];
      final defaults = boxes.defaults(ownName: 'iPad');
      expect(boxes.name.text, 'iPad');
      defaults.found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.name.text, 'iPad3');
      expect(defaults.nameToKeep, 'iPad3');
      expect(defaults.note.value, 'The hub already has a screen named iPad');
    });

    test('a name no screen of the hub has stays as it is', () async {
      final boxes = Boxes()..heard[hub1.address] = ['bar1', 'mac1'];
      final defaults = boxes.defaults(ownName: 'iPad')..found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.name.text, 'iPad');
      expect(defaults.note.value, isNull);
    });

    test('what a person typed is theirs: it gets no number, and no line', () async {
      final boxes = Boxes()..heard[hub1.address] = ['iPad', 'bar1'];
      final defaults = boxes.defaults(ownName: 'iPad');
      boxes.name.text = 'bar1';
      defaults.found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.name.text, 'bar1');
      expect(defaults.note.value, isNull);
      // (a box emptied after that is still kept under a name the hub does not have)
      boxes.name.text = '';
      expect(defaults.nameToKeep, 'iPad2');
    });

    test('a person who types the device\'s own name back keeps it', () async {
      final boxes = Boxes()..heard[hub1.address] = ['iPad'];
      final defaults = boxes.defaults(ownName: 'iPad')..found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.name.text, 'iPad2');
      boxes.name.text = 'iPad';
      expect(defaults.note.value, isNull, reason: 'the line says its usual words once the box is the person\'s');
      defaults.found(const HubsFound(hubs: [hub1, hub2]));
      await answered();
      expect(boxes.name.text, 'iPad');
      expect(defaults.nameToKeep, 'iPad');
    });

    test('a hub that does not answer is passed over for the next, and asked again later', () async {
      final boxes = Boxes();
      final defaults = boxes.defaults(ownName: 'iPad')..found(const HubsFound(hubs: [hub1]));
      await answered();
      expect(boxes.asked, [hub1.address]);
      expect(boxes.name.text, 'iPad');

      boxes.heard[hub2.address] = ['iPad'];
      defaults.found(const HubsFound(hubs: [hub1, hub2]));
      await answered();
      expect(boxes.asked, [hub1.address, hub1.address, hub2.address]);
      expect(boxes.name.text, 'iPad2');

      // one answer is enough: the hubs are not asked again while the screen is open
      defaults.found(const HubsFound(hubs: [hub1, hub2]));
      await answered();
      expect(boxes.asked, hasLength(3));
    });

    test('nothing is asked twice at once', () async {
      final boxes = Boxes();
      final waits = Completer<List<String>?>();
      var asks = 0;
      final defaults = SetupDefaults(
        name: boxes.name,
        addresses: boxes.addresses,
        nameFocus: boxes.nameFocus,
        addressesFocus: boxes.addressesFocus,
        ownName: 'iPad',
        namesAt: (_) {
          asks++;
          return waits.future;
        },
      );
      addTearDown(defaults.dispose);
      defaults
        ..found(const HubsFound(hubs: [hub1]))
        ..found(const HubsFound(hubs: [hub1, hub2]));
      expect(asks, 1);
      waits.complete(['iPad']);
      await answered();
      expect(boxes.name.text, 'iPad2');
    });

    test('an answer that comes after the screen closed changes nothing', () async {
      final boxes = Boxes();
      final waits = Completer<List<String>?>();
      final defaults = SetupDefaults(
        name: boxes.name,
        addresses: boxes.addresses,
        nameFocus: boxes.nameFocus,
        addressesFocus: boxes.addressesFocus,
        ownName: 'iPad',
        namesAt: (_) => waits.future,
      )..found(const HubsFound(hubs: [hub1]));
      defaults.dispose();
      waits.complete(['iPad']);
      await answered();
      expect(boxes.name.text, 'iPad');
    });

    testWidgets('a box somebody is typing in is left alone', (tester) async {
      final boxes = Boxes()..heard[hub1.address] = ['iPad'];
      final defaults = boxes.defaults(ownName: 'iPad');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(controller: boxes.name, focusNode: boxes.nameFocus),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(boxes.nameFocus.hasFocus, isTrue);
      defaults.found(const HubsFound(hubs: [hub1]));
      await tester.pump();
      expect(boxes.name.text, 'iPad', reason: 'no letter changes under a cursor');
      expect(defaults.note.value, isNull);
      // left without a letter typed, the box gets its number then
      boxes.nameFocus.unfocus();
      await tester.pump();
      expect(boxes.name.text, 'iPad2');
      expect(defaults.note.value, 'The hub already has a screen named iPad');
    });

    testWidgets('a box somebody typed in while the hub was asked keeps what they typed when they leave it', (
      tester,
    ) async {
      final boxes = Boxes()..heard[hub1.address] = ['iPad'];
      final defaults = boxes.defaults(ownName: 'iPad');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(controller: boxes.name, focusNode: boxes.nameFocus),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      defaults.found(const HubsFound(hubs: [hub1]));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'host1');
      boxes.nameFocus.unfocus();
      await tester.pump();
      expect(boxes.name.text, 'host1');
      expect(defaults.note.value, isNull);
    });
  });

  group('the addresses', () {
    test('a terminal with no address gets the hubs that are found, the first hub before its standby', () {
      final boxes = Boxes();
      final defaults = boxes.defaults(fillsAddresses: true);
      // (the standby happened to answer first)
      defaults.found(const HubsFound(hubs: [hub2]));
      expect(boxes.addresses.text, hub2.address);
      defaults.found(const HubsFound(hubs: [hub1, hub2]));
      expect(boxes.addresses.text, '${hub1.address}\n${hub2.address}');
    });

    test('a hub that leaves the network stays in the box', () {
      final boxes = Boxes();
      final defaults = boxes.defaults(fillsAddresses: true)
        ..found(const HubsFound(hubs: [hub1, hub2]))
        ..found(const HubsFound(hubs: [hub2]))
        ..found(const HubsFound());
      expect(boxes.addresses.text, '${hub1.address}\n${hub2.address}');
      expect(defaults.nameToKeep, '');
    });

    test('a terminal that keeps an address gets nothing written into its box', () {
      final boxes = Boxes(addresses: 'http://10.0.0.5:8000');
      boxes.defaults().found(const HubsFound(hubs: [hub1]));
      expect(boxes.addresses.text, 'http://10.0.0.5:8000');
    });

    test('once a person typed in the box, nothing more is written into it', () {
      final boxes = Boxes();
      final defaults = boxes.defaults(fillsAddresses: true)..found(const HubsFound(hubs: [hub1]));
      boxes.addresses.text = '${hub1.address}\nhttps://pos.example.com';
      defaults.found(const HubsFound(hubs: [hub1, hub2]));
      expect(boxes.addresses.text, '${hub1.address}\nhttps://pos.example.com');
    });

    test('a person who emptied the box keeps it empty', () {
      final boxes = Boxes();
      final defaults = boxes.defaults(fillsAddresses: true)..found(const HubsFound(hubs: [hub1]));
      boxes.addresses.text = '';
      defaults.found(const HubsFound(hubs: [hub1, hub2]));
      expect(boxes.addresses.text, '');
    });

    testWidgets('a box somebody is typing in is left alone', (tester) async {
      final boxes = Boxes();
      final defaults = boxes.defaults(fillsAddresses: true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(controller: boxes.addresses, focusNode: boxes.addressesFocus),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pump();
      defaults.found(const HubsFound(hubs: [hub1]));
      expect(boxes.addresses.text, '');
    });
  });
}
