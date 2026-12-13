import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/menu_admin.dart';

import 'menu_editor_look_test.dart' show LookHub, key, part, phone, pick, showEditor, tablet;

/// A dish's two names for its kitchen ticket (docs/kitchen-names.md): a box for the English one and a box
/// for the Chinese one, where there was one box for both. What the hub makes of them (both on a line, the
/// Chinese first, or one alone where a paper's layout says so) is the hub's.

/// The small menu with a dish whose ticket has both names, as a hub of today sends it: an old menu's one
/// box is read as the two by the hub (pos.menu.kitchen_names), never by this app.
class TwoNamesHub extends LookHub {
  @override
  Map<String, dynamic> catalog() {
    final json = super.catalog();
    final items = ((json['catalog'] as Map)['item'] as List).cast<Map<String, dynamic>>();
    final chicken = items.firstWhere((item) => item['code'] == 'GTC');
    chicken['names'] = {...chicken['names'] as Map, 'kitchen': 'GEN TSO CHK', 'kitchen_zh': '左宗鸡'};
    return json;
  }
}

/// The names of the dish in the change the editor sent last.
Map<String, dynamic> sentNames(LookHub hub, String code) {
  final changes = (hub.sent.last['changes'] as List).cast<Map<String, dynamic>>();
  final change = changes.firstWhere((c) => c['kind'] == 'item' && (c['data'] as Map)['code'] == code);
  return ((change['data'] as Map)['names'] as Map).cast<String, dynamic>();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.text('Save 1'));
  await tester.pump(); // sent
  await tester.pump(); // answered, and the menu read again
  await tester.pump();
  await tester.pump();
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 12),
  );
}

String boxed(WidgetTester tester, String name) => tester.widget<TextFormField>(key(name)).initialValue ?? '';

void main() {
  testWidgets('a dish has a box for each language of its ticket, each holding its own name', (tester) async {
    await showEditor(tester, hub: TwoNamesHub());
    await pick(tester, 'item:GTC');
    expect(boxed(tester, 'GTC/kitchen'), 'GEN TSO CHK');
    expect(boxed(tester, 'GTC/kitchen_zh'), '左宗鸡');
    final names = find.byKey(const ValueKey('part:names'));
    expect(find.descendant(of: names, matching: find.text('On the kitchen ticket, English')), findsOneWidget);
    expect(find.descendant(of: names, matching: find.text('On the kitchen ticket, Chinese')), findsOneWidget);
    expect(find.text('On the kitchen ticket'), findsNothing); // the one box there was
    // the dish is still called by its name on the menu, in the list and at the head of its page
    expect(
      find.descendant(of: key('editor-row:item:GTC'), matching: find.text("General Tso's Chicken")),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dish with no Chinese name for its ticket has the box empty, and it may stay empty', (tester) async {
    final hub = await showEditor(tester);
    await pick(tester, 'item:GTC');
    expect(boxed(tester, 'GTC/kitchen'), '');
    expect(boxed(tester, 'GTC/kitchen_zh'), '');
    await tester.enterText(key('GTC/kitchen'), 'GEN TSO CHK');
    await tester.pumpAndSettle();
    await save(tester);
    expect(sentNames(hub, 'GTC'), {'en': "General Tso's Chicken", 'kitchen': 'GEN TSO CHK'});
  });

  testWidgets('each box changes its own name and nothing else of the dish', (tester) async {
    final hub = await showEditor(tester, hub: TwoNamesHub());
    await pick(tester, 'item:GTC');
    await tester.enterText(key('GTC/kitchen_zh'), ' 左宗棠鸡 ');
    await tester.pumpAndSettle();
    await save(tester);
    expect(sentNames(hub, 'GTC'), {'en': "General Tso's Chicken", 'kitchen': 'GEN TSO CHK', 'kitchen_zh': '左宗棠鸡'});

    // emptied, a name is gone from the dish: the hub is sent no empty name
    await pick(tester, 'item:GTC');
    await tester.enterText(key('GTC/kitchen_zh'), '');
    await tester.pumpAndSettle();
    await save(tester);
    expect(sentNames(hub, 'GTC'), {'en': "General Tso's Chicken", 'kitchen': 'GEN TSO CHK'});
  });

  testWidgets('the two boxes stand side by side on a tablet and one under the other on a phone', (tester) async {
    await showEditor(tester, hub: TwoNamesHub());
    await pick(tester, 'item:GTC');
    var card = part(tester, 'names');
    var english = tester.getRect(key('GTC/kitchen')), chinese = tester.getRect(key('GTC/kitchen_zh'));
    final en = tester.getRect(key('GTC/en')), zh = tester.getRect(key('GTC/zh'));
    expect((english.left, english.width), (en.left, en.width));
    expect((chinese.left, chinese.width), (zh.left, zh.width));
    expect(english.top, chinese.top);
    expect(english.top, greaterThan(en.bottom));
    expect(chinese.right, card.right - 14);
    // the category's box is under them, as wide as a name's
    final category = tester.getRect(
      find.descendant(of: key('part:names'), matching: find.byType(DropdownButtonFormField<String>)),
    );
    expect((category.left, category.width), (en.left, en.width));
    expect(category.top, greaterThan(english.bottom));
    await tester.pumpWidget(const SizedBox());

    await showEditor(tester, hub: TwoNamesHub(), size: phone);
    await pick(tester, 'item:GTC');
    card = part(tester, 'names');
    english = tester.getRect(key('GTC/kitchen'));
    chinese = tester.getRect(key('GTC/kitchen_zh'));
    for (final box in [english, chinese]) {
      expect((box.left, box.right), (card.left + 14, card.right - 14));
    }
    expect(chinese.top, greaterThan(english.bottom));
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('a small phone', const Size(320, 568), 1.0),
    ('a phone with large type', phone, 1.5),
    ('a tablet', tablet, 1.0),
    ('a tablet in the dark', tablet, 1.0),
  ]) {
    testWidgets('the names of a dish fit on $name', (tester) async {
      await showEditor(tester, hub: TwoNamesHub(), size: size, scale: scale, dark: name.endsWith('dark'));
      await pick(tester, 'item:GTC');
      await tester.ensureVisible(key('GTC/kitchen_zh'));
      await tester.pumpAndSettle();
      expect(key('GTC/kitchen'), findsOneWidget);
      expect(key('GTC/kitchen_zh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('a dish is never called by a name of its ticket', () {
    expect(
      nameOf({
        'code': 'GTC',
        'names': {'kitchen': 'GEN TSO CHK', 'kitchen_zh': '左宗鸡'},
      }),
      'GTC',
    );
    expect(
      nameOf({
        'code': 'GTC',
        'names': {'kitchen_zh': '左宗鸡', 'zh': '左宗棠鸡'},
      }),
      '左宗棠鸡',
    );
    expect(kitchenNames, {'kitchen', 'kitchen_zh'});
  });
}
