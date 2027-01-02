import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/from_the_top.dart';
import 'package:pos_app/screens/report_cards.dart' show ReportPage;
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'hub.dart';
import 'menu_editor_test.dart' show row;

/// A list that shows only what is looked for starts at its top each time that is something else
/// (docs/nothing-shifts.md, "Something else looked for").
///
/// Flutter keeps a list where it was scrolled to, whatever stands in it by then. Until 2026-12-28 a server who had
/// scrolled down what "ch" found on the menu and typed on looked at the end of what "chi" found, with the best of
/// it out of sight above.
void main() {
  group('a list of what is looked for', () {
    late StateSetter say;
    late Object? of;
    late List<int> rows;
    late Set<int> built; // the rows that were built since it was emptied
    final typed = TextEditingController();

    /// Rows 40 high, each with a box to type in and three that go sideways, in a room for ten of them.
    Future<void> open(WidgetTester tester, {Object? first}) async {
      of = first;
      rows = List.generate(500, (i) => i);
      built = {};
      typed.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: 400,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    say = setState;
                    return FromTheTop(
                      of: of,
                      child: ListView.builder(
                        key: const ValueKey('rows'),
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          built.add(rows[i]);
                          return SizedBox(
                            key: ValueKey(rows[i]),
                            height: 40,
                            child: Row(
                              children: [
                                Text('row ${rows[i]}'),
                                Expanded(child: TextField(controller: rows[i] == 3 ? typed : null)),
                                Expanded(
                                  child: ListView(
                                    key: ValueKey('sideways ${rows[i]}'),
                                    scrollDirection: Axis.horizontal,
                                    children: const [SizedBox(width: 900)],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    }

    ScrollPosition list(WidgetTester tester) => _in(tester, _key('rows'));

    Future<void> look(WidgetTester tester, Object? what, List<int> found) async {
      built.clear();
      say(() {
        of = what;
        rows = found;
      });
      await tester.pump();
    }

    final all = List.generate(500, (i) => i), even = List.generate(250, (i) => i * 2);

    testWidgets('starts at its top each time that is something else, and builds the rows it shows alone', (
      tester,
    ) async {
      await open(tester);
      list(tester).jumpTo(12000);
      await tester.pump();
      await look(tester, 'e', even);
      expect(list(tester).pixels, 0);
      expect(built, everyElement(lessThan(40)), reason: 'none of the rows between its top and where it stood');
      list(tester).jumpTo(3000);
      await tester.pump();
      await look(tester, 'ev', even.sublist(20));
      expect(list(tester).pixels, 0);
      expect(find.text('row 40'), findsOne);
    });

    testWidgets('at its top it goes on as it is, with the rows it has', (tester) async {
      await open(tester);
      await look(tester, 'e', even);
      final was = list(tester);
      await look(tester, 'ev', even);
      expect(list(tester), same(was));
      was.jumpTo(300); // (looked through, and back at its top by hand)
      await tester.pump();
      was.jumpTo(0);
      await tester.pump();
      await look(tester, 'eve', even);
      expect(list(tester), same(was));
    });

    testWidgets('one that had to start again goes on too, from then on', (tester) async {
      await open(tester);
      await look(tester, 'e', even);
      list(tester).jumpTo(3000);
      await tester.pump();
      await look(tester, 'ev', even);
      final anew = list(tester);
      expect(anew.pixels, 0);
      await look(tester, 'eve', even);
      expect(list(tester), same(anew));
    });

    testWidgets('stays where it was scrolled to while the same is looked for', (tester) async {
      await open(tester);
      await look(tester, 'e', even);
      list(tester).jumpTo(3000);
      await tester.pump();
      await look(tester, 'e', even.sublist(1)); // (a row of it left: a check that was closed)
      expect(list(tester).pixels, 3000);
    });

    testWidgets('gives the whole list back where it was, without a row to build before it', (tester) async {
      await open(tester);
      list(tester).jumpTo(12000);
      await tester.pump();
      await look(tester, 'e', even);
      list(tester).jumpTo(500);
      await tester.pump();
      await look(tester, null, all);
      expect(list(tester).pixels, 12000);
      expect(find.text('row 300'), findsOne);
      expect(built, everyElement(greaterThan(290)));
    });

    testWidgets('the whole list has by then what changed while it was away', (tester) async {
      await open(tester);
      await look(tester, 'e', even);
      await look(tester, null, all.sublist(2));
      expect(find.text('row 1'), findsNothing);
      expect(find.text('row 2'), findsOne);
    });

    testWidgets('while it is away nothing in it is touched, read or typed in', (tester) async {
      await open(tester);
      await tester.tap(find.byType(TextField).at(3));
      await tester.pump();
      await tester.enterText(find.byType(TextField).at(3), 'typed');
      expect(typed.text, 'typed');
      await look(tester, 'e', even.sublist(100));
      expect(find.text('typed'), findsNothing);
      expect(find.text('typed', skipOffstage: false), findsOne, reason: 'it is kept');
      expect(tester.testTextInput.isVisible, isFalse, reason: 'and what was typed in it has not the focus any more');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final at = FocusManager.instance.primaryFocus?.context;
      expect(at?.findAncestorWidgetOfExactType<Offstage>()?.offstage ?? false, isFalse);
      await look(tester, null, all);
      expect(find.text('typed'), findsOne);
    });

    testWidgets('what goes sideways in a row of it does not count', (tester) async {
      await open(tester, first: 'e');
      final was = list(tester);
      _in(tester, _key('sideways 2'), along: Axis.horizontal).jumpTo(200);
      await tester.pump();
      await look(tester, 'ev', even);
      expect(list(tester), same(was));
    });

    testWidgets('begins with what is looked for where it comes up with that', (tester) async {
      await open(tester, first: 'this week');
      list(tester).jumpTo(3000);
      await tester.pump();
      await look(tester, 'last week', even);
      expect(list(tester).pixels, 0);
      await look(tester, null, all); // (there was no whole list yet)
      expect(list(tester).pixels, 0);
      expect(find.text('row 1'), findsOne);
    });
  });

  for (final place in _places) {
    testWidgets('${place.name}: something else looked for starts at the top', (tester) async {
      final stood = <String>[];
      final wrong = await draw(
        tester,
        place.scene,
        PosTheme.light(),
        _low,
        drawn: () async {
          await place.first(tester);
          await _settled(tester);
          final list = _in(tester, place.list);
          list.jumpTo(list.maxScrollExtent);
          await _settled(tester);
          final down = _in(tester, place.list).pixels;
          await place.then(tester);
          await _settled(tester);
          final now = _in(tester, place.list);
          stood
            ..add(down > 0 ? 'was scrolled down' : 'was not scrolled')
            ..add(now.maxScrollExtent > 0 ? 'has more than fits' : 'all of it fits')
            ..add(now.pixels == 0 ? 'at its top' : 'at ${now.pixels.round()} of ${now.maxScrollExtent.round()}');
        },
      );
      expect(wrong.where((line) => !line.contains('overflowed')), isEmpty);
      expect(stood, ['was scrolled down', 'has more than fits', 'at its top']);
    });
  }

  for (final (:name, :scene, :list, :before, :nothing, :clear) in _wholes) {
    testWidgets('$name: the whole list is back where it was, after nothing was found too', (tester) async {
      final stood = <String>[];
      int? said;
      final wrong = await draw(
        tester,
        scene,
        PosTheme.light(),
        _low,
        drawn: () async {
          await before(tester);
          await _settled(tester);
          final whole = _in(tester, list);
          whole.jumpTo((whole.maxScrollExtent * 0.7).roundToDouble());
          await _settled(tester);
          final was = _in(tester, list).pixels;
          await nothing(tester);
          await _settled(tester);
          said = find.byIcon(Icons.search_off).evaluate().length;
          await clear(tester);
          await _settled(tester);
          stood
            ..add(was > 0 ? 'was scrolled down' : 'was not scrolled')
            ..add(_in(tester, list).pixels == was ? 'back there' : 'at ${_in(tester, list).pixels} instead of $was');
        },
      );
      expect(wrong.where((line) => !line.contains('overflowed')), isEmpty);
      expect(stood, ['was scrolled down', 'back there']);
      expect(said, 1, reason: 'that nothing was found is said by the same sign everywhere (docs/one-look.md)');
    });
  }
}

/// So low that a few rows are more than fit.
const Look _low = (name: 'low', size: Size(1180, 420), type: 1.0);

/// A list and two things to look for in it, one after the other.
typedef _Place = ({
  String name,
  Scene scene,
  Finder list,
  Future<void> Function(WidgetTester tester) first,
  Future<void> Function(WidgetTester tester) then,
});

Scene _named(String name) => [...scenes, ...boxes].singleWhere((scene) => scene.name == name);

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _settled(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
}

/// Where the list under [list] stands.
ScrollPosition _in(WidgetTester tester, Finder list, {Axis along = Axis.vertical}) => tester
    .stateList<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable), matchRoot: true))
    .firstWhere((one) => axisDirectionToAxis(one.axisDirection) == along)
    .position;

/// Something typed in [box], and then something else.
_Place _typed(
  String scene,
  Finder box,
  Finder list, {
  String first = 'e',
  String then = 'a',
  String? opens,
  void Function(Hub hub)? more,
}) => (
  name: scene,
  scene: more == null ? _named(scene) : _named(scene).filled(more),
  list: list,
  first: (tester) async {
    if (opens != null) {
      await tester.tap(_key(opens));
      await _settled(tester);
    }
    await tester.enterText(box, first);
  },
  then: (tester) => tester.enterText(box, then),
);

/// A chip or a button that narrows the list, tapped after it was scrolled down.
_Place _tapped(String scene, String chip, Finder list, {String? called}) => (
  name: called ?? '$scene, $chip',
  scene: _named(scene),
  list: list,
  first: (tester) async {},
  then: (tester) => tester.tap(_key(chip)),
);

/// More dishes than the list of a box has room for.
void _longList(Hub hub) => ((hub.adminMenu!['catalog'] as Map)['item'] as List).addAll([
  for (var n = 1; n <= 20; n++)
    row('N$n', {
      'code': 'N$n',
      'category': 'mains',
      'names': {'en': 'Fried noodles $n'},
      'station': null,
      'active': true,
      'attrs': <String, dynamic>{},
      'sort': 20 + n,
    }),
]);

final _places = <_Place>[
  // the evening
  _typed('the menu', _key('menu-search'), _key('search-grid')),
  _typed('the list of checks', _key('find-check'), _key('orders-list'), opens: 'find-open', first: 'n', then: 'a'),
  _tapped('the list of checks', 'chip:cooking', _key('orders-list')),
  _typed('the texts', _key('texts-find'), _key('texts-list')),
  _typed(
    'a dish found',
    _key('dish-finder-typed'),
    find.byType(ListView),
    first: 'crispy', // (six at the most, but names of two lines, which are more than its room)
    then: 'chicken',
    more: (hub) => hub.menu = longMenu(),
  ),
  // the office
  _typed('the menu editor', _key('editor-find'), _editorsList),
  _typed('every price', _key('prices-search'), _key('prices-list')),
  _typed('every cost', _key('costs-search'), _key('costs-list')),
  _tapped('every cost', 'costs-missing', _key('costs-list')),
  _typed('a dish for another to go with', _key('dish-search'), _inABox, more: _longList),
  _typed('a layout drawn from a real ticket', _key('existing-ticket-search'), _inABox),
  _typed('Location', _key('location-search-box'), _key('location-search-results'), opens: 'location-search'),
  _typed('Settings', _key('location-search-box'), _key('location-search-results'), opens: 'settings-search'),
  _typed('the list of reports', find.byType(TextField), find.byType(ListView), opens: 'reports-hub-search'),
  _tapped('the time clock', 'clock-span:week', find.byType(ReportPage)),
  _tapped('Suggestions', 'suggestions:today', find.byType(ReportPage)),
  _tapped('Sales', 'sales:today', find.byType(ReportPage)),
  _tapped('Kitchen times', 'kitchen-times:today', find.byType(ReportPage)),
  _tapped('the print log', 'log-trouble', _key('log-list')),
];

/// A whole list, what finds nothing in it, and what brings it back.
typedef _Whole = ({
  String name,
  Scene scene,
  Finder list,
  Future<void> Function(WidgetTester tester) before,
  Future<void> Function(WidgetTester tester) nothing,
  Future<void> Function(WidgetTester tester) clear,
});

/// A whole list that is searched by what is typed in [box].
_Whole _searched(
  String scene,
  Finder box,
  Finder list, {
  String? opens,
  String? closes,
  Future<void> Function(WidgetTester tester)? before,
  void Function(Hub hub)? more,
}) => (
  name: scene,
  scene: more == null ? _named(scene) : _named(scene).filled(more),
  list: list,
  before: before ?? (_) async {},
  nothing: (tester) async {
    if (opens != null) {
      await tester.tap(_key(opens));
      await _settled(tester);
    }
    await tester.enterText(box, 'zzzz');
  },
  clear: (tester) => closes == null ? tester.enterText(box, '') : tester.tap(_key(closes)),
);

final _wholes = <_Whole>[
  _searched('the menu', _key('menu-search'), _key('categories-0')),
  _searched('the list of checks', _key('find-check'), _key('orders-list'), opens: 'find-open', closes: 'find-close'),
  _searched('the texts', _key('texts-find'), _key('texts-list')),
  _searched('the menu editor', _key('editor-find'), _editorsList),
  _searched('every price', _key('prices-search'), _key('prices-list')),
  _searched('every cost', _key('costs-search'), _key('costs-list')),
  _searched('a dish for another to go with', _key('dish-search'), _inABox, more: _longList),
  _searched('a layout drawn from a real ticket', _key('existing-ticket-search'), _inABox),
  _searched('Location', _key('location-search-box'), find.byType(ListView), opens: 'location-search'),
  _searched('Settings', _key('location-search-box'), find.byType(SingleChildScrollView), opens: 'settings-search'),
  _searched('the list of reports', find.byType(TextField), find.byType(ListView), opens: 'reports-hub-search'),
];

/// The list of a box.
final _inABox = find.descendant(of: find.byType(AlertDialog), matching: find.byType(ListView));

/// The list of dishes in the menu editor: the whole one, and what is found.
final _editorsList = find.byWidgetPredicate(
  (it) => switch (it.key) {
    ValueKey<String>(value: 'editor-list:dishes') => true,
    _ => false,
  },
);
