// A phone on its side with its keyboard up has 181 of an iPhone's 390 left, and the bar over a check takes
// 56 of that. What stood between the bar and the dishes (an allergy, the seats, the courses) took all of
// the rest: the box a dish's number is typed in lay under the keyboard, and so did every dish it found.
// A box over the screen kept 140 of its own around the line that is typed in, and nothing was left of the
// line. While something is typed on such a phone, what is typed has the room (docs/how-much-fits.md,
// "Typing on a phone held sideways").

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/floor_view.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/middle_words.dart';
import 'package:pos_app/screens/pad_key.dart';
import 'package:pos_app/screens/pin_prompt.dart';
import 'package:pos_app/screens/typed_in_sight.dart';

import 'bags_test.dart' show linda, toGoLine;
import 'close_check_test.dart' as closing show check, tap, tapClose;
import 'delivery_fee_test.dart' show pumpOrder;
import 'hub.dart';
import 'not_read_test.dart' show inside, sources;
import 'order_details_test.dart' show key, kinds, pumpPhone, tapKey;
import 'phone_on_its_side_test.dart' show pumpWholeApp;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'under_the_keyboard_test.dart' show keyboard, keyboardUp, lands;

const side = Size(844, 390);

/// The lowest phone there is, on its side.
const lowest = Size(812, 375);

/// Where the keyboard begins.
double above(WidgetTester tester) => tester.view.physicalSize.height - keyboard;

Future<void> keyboardGone(WidgetTester tester) async {
  tester.view.viewInsets = FakeViewPadding.zero;
  await tester.pumpAndSettle();
}

/// A table's check with a dish the kitchen has and an allergy: everything a check can have over the menu.
Map<String, dynamic> check() => table('o1', {'L1': line('Chicken Chow Fun', fired: true)})
  ..['allergies'] = [
    {
      'seat': 1,
      'allergens': ['peanut'],
      'note': '',
    },
  ];

/// The reasons a restaurant starts with, for a dish that comes off and for a check nobody paid.
const reasons = {
  'approval': 'manager',
  'reasons': [
    {'id': 'guest-changed-mind', 'name': 'Guest changed mind'},
    {'id': 'rung-in-wrong', 'name': 'Rung in wrong'},
    {'id': 'kitchen-error', 'name': 'Kitchen error'},
    {'id': 'out-of-stock', 'name': 'Out of stock'},
  ],
  'unpaid_reasons': [
    {'id': 'left', 'name': 'Left without paying'},
    {'id': 'pays-later', 'name': 'Pays later'},
    {'id': 'other', 'name': 'Other'},
  ],
};

/// The discounts a restaurant starts with.
const discounts = {
  'discounts': [
    {
      'code': 'comp',
      'name': 'Manager comp',
      'kinds': ['comp'],
      'approval': 'manager',
    },
    {
      'code': 'staff_meal',
      'name': 'Staff meal',
      'kinds': ['percent'],
      'fixed_percent': '50',
      'approval': 'manager',
    },
    {
      'code': 'loyalty',
      'name': 'Loyalty reward',
      'kinds': ['percent', 'amount'],
      'max_percent': '20',
      'max_amount': '20',
      'approval': 'none',
    },
    {
      'code': 'promotion',
      'name': 'Promotion',
      'kinds': ['percent', 'amount'],
      'max_percent': '50',
      'approval': 'manager',
    },
    {
      'code': 'service_recovery',
      'name': 'Service recovery',
      'kinds': ['percent', 'amount', 'comp'],
      'approval': 'manager',
    },
  ],
  'charges': [
    {'code': 'catering', 'name': 'Catering service', 'kind': 'percent', 'value': '18', 'automatic': false},
  ],
};

/// The app itself on a device of [size], with [check] open, on which money is owed.
Future<Terminal> pumpCheck(WidgetTester tester, {Size size = side}) async {
  final t = await terminal(tester);
  tester.view.physicalSize = size;
  t.hub
    ..voids = reasons
    ..rules = discounts
    ..check = closing.check()
    ..orders.add(check());
  await pumpWholeApp(tester, t);
  await tester.tap(find.text('A7'));
  await tester.pumpAndSettle();
  return t;
}

/// Each of [these] stands whole on the screen, over the keyboard while it is up, where a finger lands on it.
void inSight(WidgetTester tester, List<Finder> these) {
  final room = Offset.zero & Size(tester.view.physicalSize.width, above(tester) + keyboard);
  final low = tester.view.viewInsets.bottom > 0 ? above(tester) : room.bottom;
  for (final one in these) {
    final at = tester.getRect(one);
    expect(at.top >= 0 && at.bottom <= low, isTrue, reason: '$one at $at');
    for (final point in [at.topCenter + const Offset(0, 1), at.center, at.bottomCenter - const Offset(0, 1)]) {
      expect(lands(tester, one, point), isTrue, reason: '$one at $at is covered at $point');
    }
  }
  expect(tester.takeException(), isNull);
}

/// [line] is tapped and the keyboard comes up: what is typed is in sight, and so are the [buttons].
Future<void> typedIn(WidgetTester tester, Finder line, List<Finder> buttons) async {
  await closing.tap(tester, line);
  await keyboardUp(tester);
  inSight(tester, [find.descendant(of: line, matching: find.byType(EditableText)), ...buttons]);
  await keyboardGone(tester);
}

void main() {
  setUpAll(deviceLetters);

  testWidgets('a dish is typed and found over the keyboard, and the check is back when it has gone', (tester) async {
    final t = await pumpOrder(tester, check(), size: side);
    final parts = [find.text('Subtotal'), find.text('Course  '), find.byType(MenuPanel)];
    final before = [for (final part in parts) tester.getTopLeft(part)];
    expect(find.textContaining('ALLERGY'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await keyboardUp(tester);
    await tester.enterText(find.byType(TextField), 'egg');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byType(TextField)), dish = tester.getRect(find.text('Egg roll'));
    expect(box.bottom, lessThan(above(tester)));
    expect(dish.top, greaterThan(box.bottom));
    expect(dish.bottom, lessThan(above(tester)));
    // the whole width is the menu's: more dishes side by side, where only one row of them fits
    expect(tester.getRect(find.byType(MenuPanel)).width, side.width);
    // what is typed in is the box that was tapped, with the cursor in it
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);

    await tester.tap(find.text('Egg roll'));
    await tester.pumpAndSettle();
    expect(kinds(t), contains('add_line'));

    await keyboardGone(tester);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ALLERGY'), findsOneWidget);
    expect([for (final part in parts) tester.getTopLeft(part)], before);
    await stop(tester);
  });

  testWidgets('the name and the number of a to-go order are typed over the keyboard', (tester) async {
    await pumpPhone(tester, size: side);
    await tapKey(tester, 'to-go');
    await tapKey(tester, 'takeout-name-line');
    for (final part in ['name', 'phone']) {
      await tapKey(tester, 'takeout-$part');
      await keyboardUp(tester);
      expect(tester.takeException(), isNull);
      final box = tester.getRect(key('takeout-$part'));
      expect(box.top, greaterThanOrEqualTo(56), reason: '$part, under the bar');
      expect(box.bottom, lessThan(above(tester)), reason: '$part, over the keyboard');
    }
    await stop(tester);
  });

  testWidgets('so they are on an order with dishes on it, whose total has no room beside the keyboard', (tester) async {
    await pumpOrder(tester, linda({'L1': toGoLine('Egg roll'), 'L2': toGoLine('Chicken Chow Fun')}), size: side);
    await tapKey(tester, 'takeout-name-line');
    await tapKey(tester, 'takeout-phone');
    await keyboardUp(tester);
    inSight(tester, [find.descendant(of: key('takeout-phone'), matching: find.byType(EditableText))]);
    await keyboardGone(tester);
    expect(find.text('Subtotal'), findsOneWidget); // (what is off the stage is not found)
    await stop(tester);
  });

  for (final size in [side, const Size(390, 844), const Size(1180, 820)]) {
    final device = 'on a screen of ${size.width.toInt()} by ${size.height.toInt()}';

    testWidgets('$device a box that is typed in leaves the check behind it as it stands', (tester) async {
      await pumpCheck(tester, size: size);
      final menu = tester.getRect(find.byType(MenuPanel));
      await closing.tap(tester, key('guest-chip')); // the number of a guest, typed in a box of its own
      await tester.pumpAndSettle();
      await keyboardUp(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(MenuPanel)), menu);
      await stop(tester);
    });

    testWidgets('$device a box that is typed in leaves the map of the tables as it stands', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = size;
      await pumpWholeApp(tester, t);
      final map = tester.getRect(find.byType(FloorView));
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(FloorView)),
          builder: (_) => const AlertDialog(content: TextField(autofocus: true)),
        ),
      );
      await tester.pumpAndSettle();
      await keyboardUp(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byType(FloorView)), map);
      await stop(tester);
    });
  }

  for (final size in [side, lowest]) {
    final phone = 'on a phone of ${size.width.toInt()} by ${size.height.toInt()}';

    testWidgets("$phone a guest's number is typed in sight, with its buttons", (tester) async {
      await pumpCheck(tester, size: size);
      await closing.tap(tester, key('guest-chip'));
      await typedIn(tester, key('guest-number-phone'), [key('guest-number-save'), find.text('Cancel')]);
      await stop(tester);
    });

    testWidgets('$phone the cash a guest gives and how else it was paid are typed in sight', (tester) async {
      await pumpCheck(tester, size: size);
      await closing.tapClose(tester);
      await closing.tap(tester, key('pay:cash'));
      await typedIn(tester, key('tendered'), [key('pay-send'), find.text('Cancel')]);
      await closing.tap(tester, key('pay:elsewhere'));
      await typedIn(tester, key('pay-note'), [key('pay-send'), find.text('Cancel')]);
      await stop(tester);
    });

    testWidgets('$phone every reason a check was not paid is in sight, and every key of the PIN after it', (
      tester,
    ) async {
      await pumpCheck(tester, size: size);
      await closing.tapClose(tester);
      await closing.tap(tester, key('pay:unpaid'));
      inSight(tester, [
        for (final reason in ['left', 'pays-later', 'other']) key('unpaid-reason:$reason'),
        key('pay-send'),
      ]);
      await tester.tap(key('unpaid-reason:left'));
      await tester.pumpAndSettle();
      await tester.tap(key('pay-send'));
      await tester.pumpAndSettle();

      final box = find.byType(PinPrompt), keys = find.descendant(of: box, matching: find.byType(PadKey));
      final line = find.descendant(of: box, matching: find.byType(EditableText));
      final told = find.descendant(of: box, matching: find.textContaining('45.01'));
      expect(told, findsOneWidget); // what the PIN is for, over the line
      expect(keys, findsNWidgets(12));
      inSight(tester, [for (var i = 0; i < 12; i++) keys.at(i), line, find.text('Cancel').last]);
      await keyboardUp(tester);
      inSight(tester, [line, find.text('Cancel').last]);
      await stop(tester);
    });

    testWidgets('$phone every reason a dish comes off is in sight', (tester) async {
      await pumpCheck(tester, size: size);
      await closing.tap(tester, find.byTooltip('Void (sent to the kitchen)'));
      inSight(tester, [
        for (final reason in ['guest-changed-mind', 'rung-in-wrong', 'kitchen-error', 'out-of-stock'])
          key('void-reason:$reason'),
        find.text('Keep it'),
      ]);
      await stop(tester);
    });

    testWidgets('$phone a discount has its buttons in sight, and its amount as it is typed', (tester) async {
      await pumpCheck(tester, size: size);
      await tester.tap(find.text('Discount'));
      await tester.pumpAndSettle();
      inSight(tester, [key('discount-apply'), find.text('Cancel')]);
      await tester.tap(key('reason:loyalty'));
      await tester.pumpAndSettle();
      await typedIn(tester, key('discount-value'), []);
      await stop(tester);
    });
  }

  testWidgets('a line at the foot of a box is in sight where the phone tells of its keyboard in one step', (
    tester,
  ) async {
    await pumpCheck(tester, size: const Size(320, 568));
    await closing.tapClose(tester);
    await closing.tap(tester, key('pay:cash'));
    await closing.tap(tester, key('tendered'));
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();
    inSight(tester, [find.descendant(of: key('tendered'), matching: find.byType(EditableText)), key('pay-send')]);
    await stop(tester);
  });

  testWidgets('a line that was scrolled out of sight by hand stays there as the room gets smaller', (tester) async {
    final height = ValueNotifier<double>(300);
    addTearDown(height.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: TypedInSight(
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: ValueListenableBuilder(
                valueListenable: height,
                builder: (_, tall, list) => SizedBox(height: tall, child: list),
                child: ListView(
                  children: [
                    const SizedBox(height: 200, child: Text('over it')),
                    const TextField(),
                    for (var i = 0; i < 20; i++) SizedBox(height: 60, child: Text('row $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Rect line() => tester.getRect(find.byType(EditableText));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    final stood = line();
    height.value = 210; // the line stood under this
    await tester.pumpAndSettle();
    expect(line().bottom, lessThan(210));
    expect(line().bottom, lessThan(stood.bottom));

    height.value = 300;
    await tester.pumpAndSettle();
    await tester.drag(find.text('over it'), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(line().top, stood.top);
    height.value = 240; // scrolled back to where it stood, a part of it is under the edge: it comes up
    await tester.pumpAndSettle();
    expect(line().bottom, lessThan(240));

    height.value = 300;
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final rows = tester.getTopLeft(find.text('row 6'));
    height.value = 200;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('row 6')), rows, reason: 'somebody reads what is under it');
  });

  testWidgets('the PIN box is the same box when the phone is turned, with what was typed in it', (tester) async {
    await pumpCheck(tester);
    await closing.tapClose(tester);
    await closing.tap(tester, key('pay:unpaid'));
    await tester.tap(key('unpaid-reason:left'));
    await tester.pumpAndSettle();
    await tester.tap(key('pay-send'));
    await tester.pumpAndSettle();
    final box = find.byType(PinPrompt);
    final field = find.descendant(of: box, matching: find.byType(TextField));
    await tester.tap(find.descendant(of: box, matching: find.text('9')).last);
    final typing = tester.state(find.descendant(of: field, matching: find.byType(EditableText)));
    tester.view.physicalSize = side.flipped;
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '9');
    expect(tester.state(find.descendant(of: field, matching: find.byType(EditableText))), typing);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    await stop(tester);
  });

  testWidgets('what an empty list says stands in little room, and scrolls in less than it needs', (tester) async {
    Future<void> pump(double height) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            height: height,
            child: const MiddleWords(icon: Icons.search_off, words: 'No check matches.'),
          ),
        ),
      ),
    );
    await pump(400);
    final icon = tester.getCenter(find.byIcon(Icons.search_off)), words = tester.getCenter(find.byType(Text));
    expect((icon.dy + words.dy) / 2, closeTo(300, 20), reason: 'in the middle of its room');
    await pump(100);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(MiddleWords), const Offset(0, -60));
    await tester.pumpAndSettle();
    expect(find.byType(Text).hitTestable(), findsOneWidget);
  });

  test('every box that is typed in gives its line the room on a phone held sideways', () {
    final typed = RegExp(r'\b(TextField|TextFormField|PhoneBox)\(');
    // next to nothing around the title and around the line, or the title goes up with the rest
    final slim = RegExp(r'titlePadding: boxTitle\(context[\s\S]*contentPadding: boxInside\(context');
    final whole = RegExp(r'scrollable: (true|onItsSide\(context\))');
    final wide = RegExp(r'insetPadding: (?!boxInset\()'); // what it keeps clear of the screen's edges is its own
    final stuck = <String>[];
    var boxes = 0;
    for (final file in sources()) {
      for (final box in inside(file.readAsStringSync(), 'AlertDialog(')) {
        if (!typed.hasMatch(box)) continue;
        boxes++;
        if (!slim.hasMatch(box) && !whole.hasMatch(box) || wide.hasMatch(box)) stuck.add(file.path);
      }
    }
    expect(boxes, greaterThan(50)); // the scan still finds them
    expect(stuck, isEmpty);
  });
}
