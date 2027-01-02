import 'dart:async' show Timer, unawaited;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/dish_names.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'hub.dart';
import 'prices_waiting_test.dart' show newYear;
import 'reading_nothing_failed_test.dart' show slowTerminal;

/// One answer of the many a screen asks for is lost on its way, on a bad moment of the Wi-Fi, and the others come: the
/// screen asks for it again by itself, two seconds later, and says then what it says when nothing was lost
/// (docs/one-look.md, "A place the hub could not fill").
///
/// Tried on every screen on 2026-12-29: 23 of 184 openings went on waiting for somebody to press Try again. A page that
/// asks for several things went by how the terminal's last call had ended, and that was one of the others: Printers,
/// Today, the waste log, the menu editor, Location, and five rows of this device's Settings. The list of what is sold
/// out still did, and went on waiting where another call of the terminal was answered in the very moment its own was
/// lost, as happens here. So nothing goes by that any more: whoever draws the place says whether it was lost
/// ([Unread.lost]).

/// What a screen does not find again by itself, and why that is so.
const _leftToAHand = {
  // the tap itself sends it, and may not be sent twice by a screen of its own accord: whoever tapped is told that
  // the guest may have been texted all the same, and taps again
  ('a party of the waitlist just texted that its table is ready', '/waitlist/*/text'): 'a text is sent by a tap alone',
};

/// What opens once the hub has given it, on a device that has no copy of it yet: the page of a dish. (A dish tapped on
/// the menu is among the screens, in `menu_in_use.dart`.) Lost once, it waited for a second tap.
final _tapped = [
  Scene(
    'a dish of the check, opened',
    theCheck,
    fill: (hub) => hub.orders.add(
      table('o1', {
        'L1': {
          ...line("General Tso's Chicken (Quart)"),
          'request': {'variant_id': 'GTC:quart', 'entry_id': 'dinner:87'},
          'priced': {'item': 'GTC', 'entry_id': 'dinner:87', 'variant_id': 'GTC:quart'},
        },
      }),
    ),
    then: (tester) => tapFirst(tester, find.textContaining("General Tso's Chicken (Quart)")),
  ),
];

/// An id in an address says which one, not what was asked for.
String _kind(String path) =>
    path.split('/').map((part) => part.contains(RegExp('[0-9]')) && part != '86' ? '*' : part).join('/');

/// Every line on the screen, but for marks that turn and single signs.
Set<String> _says(WidgetTester tester) => {
  for (final e in find.byType(RichText).evaluate())
    if ((e.widget as RichText).text.toPlainText() case final words when words.contains(RegExp('[A-Za-z]{2}'))) words,
};

/// [scene] with the first call for [loses] cut on its way, and each one after it answered: what it says in the end,
/// what it asked for, and which of the app's screens it is.
Future<(Set<String>, List<String>, Type)> _opened(WidgetTester tester, Scene scene, String? loses) async {
  final asked = <String>[];
  var cut = false;
  final (t, slow) = await slowTerminal(tester, (_) => false, clock: theNight);
  slow
    ..how =
        'Connection closed before full header was received' // (one call cut is no outage)
    ..away = (url) {
      asked.add(url.path);
      if (cut || url.path != loses) return false;
      Timer.run(() => unawaited(t.api.health())); // (sent the moment it was lost, and answered at once)
      return cut = true;
    };
  await t.api.health(); // (the terminal is on its hub: one lost call is no outage then)
  scene.fill?.call(t.hub);
  final screen = scene.screen(t);
  tester.view.physicalSize = const Size(1180, 3200);
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey('${scene.name} $loses'),
      theme: PosTheme.light(),
      builder: (context, child) => HubLink(
        api: t.api,
        child: DishLanguage(chinese: false, child: child!),
      ),
      home: screen,
    ),
  );
  Future<void> moments(int seconds) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  await moments(2);
  await scene.then?.call(tester);
  await moments(loses == null ? 1 : 5);
  expect(loses == null || cut, isTrue, reason: '${scene.name} did not ask for $loses');
  final says = _says(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
  return (says, asked, screen.runtimeType);
}

/// What [says] has that the [whole] screen has not, and what it leaves out.
List<String> _wrong(Set<String> says, Set<String> whole) => [
  for (final words in says.difference(whole)) 'says still: $words',
  for (final words in whole.difference(says)) 'never says: $words',
];

void main() {
  testWidgets('every screen finds the one answer that was lost by itself', (tester) async {
    final waits = <String, List<String>>{};
    final tried = <String>{};
    addTearDown(tester.view.reset);
    for (final scene in scenes) {
      if (scene.chinese) continue;
      final (whole, asked, screen) = await _opened(tester, scene, null);
      for (final path in {...asked}) {
        // (each kind of thing once: a check asks for the same whatever is on it)
        final kind = _kind(path);
        if (path == '/health' || !tried.add('$screen $kind')) continue;
        final (says, _, _) = await _opened(tester, scene, path);
        final wrong = _wrong(says, whole);
        if (wrong.isNotEmpty && !_leftToAHand.containsKey((scene.name, kind))) {
          waits['${scene.name}, $path'] = wrong.take(3).toList();
        }
      }
    }
    expect(waits, isEmpty, reason: listed(waits));
    expect(tried.length, greaterThan(100), reason: 'so many answers were lost, each on its own');
  });

  // What is asked for only once, as a page or a box comes up, and is not missed when it is not there: the page of a
  // dish said of a station with no printer that the dish prints there, and a dish's price stood there as an estimate
  // for as long as nobody picked something else.
  group('what is asked for only once is asked for once more where its answer was lost:', () {
    final aims = {'aim_percent': 5, 'categories': <String, int>{}, 'dishes': <String, int>{}};
    for (final (what, path, name, fill) in <(String, String, String, void Function(Hub hub)?)>[
      ('which printer serves a station', '/print/stations', 'a dish in the editor', null),
      ('the food cost aimed for', '/settings/food_cost', 'every cost', (hub) => hub.foodCost = aims),
      (
        'the prices that wait for a day',
        '/admin/menu/prices-ahead',
        'every price',
        (hub) => hub.pricesAhead = [newYear()],
      ),
      ('what a dish comes to', '/menu/price', "a dish's options", null),
      ('a dish of the check, tapped to change it', '/menu/items/GTC', 'a dish of the check, opened', null),
    ]) {
      testWidgets(what, (tester) async {
        addTearDown(tester.view.reset);
        final scene = [..._tapped, ...boxes].singleWhere((it) => it.name == name).filled(fill ?? (_) {});
        final (whole, asked, _) = await _opened(tester, scene, null);
        expect(asked.where((it) => it == path), hasLength(1), reason: 'once, as it comes up');
        final (says, askedThen, _) = await _opened(tester, scene, path);
        expect(_wrong(says, whole), isEmpty);
        expect(askedThen.where((it) => it == path), hasLength(2));
      });
    }
  });
}
