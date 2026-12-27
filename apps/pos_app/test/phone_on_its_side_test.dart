// A phone held sideways is as wide as a small tablet and half as high: an iPhone is 844 by 390. What keeps
// the menu its room on an upright phone keeps it there too (docs/order-details.md, "On a phone"): the
// details of a to-go order are one slim line, and what opens under it lies over the menu.
//
// The line went by the width alone. A phone on its side had the two boxes and the buttons of when an order
// is for, a tablet's, and an order for later with an allergy had half a row of the menu left under them.
//
// Its camera and its round corners take a strip of each side there, 59 of an iPhone 16's 852. Every screen
// stands between the two (docs/window-size.md, "A phone's camera").

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/takeout.dart';

import 'delivery_fee_test.dart' show pumpOrder;
import 'details.dart';
import 'details_fold_test.dart' show paper;
import 'hub.dart';
import 'order_details_test.dart' show kept, key, pumpPhone, says, tapKey;
import 'phone_test.dart' show FakeStack;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'window_size_test.dart' show opens;

/// An iPhone, an iPhone of the largest size and a Galaxy, each on its side.
const sideways = [Size(844, 390), Size(956, 440), Size(915, 412)];

/// How high the menu is, under everything the order's screen says over it.
double menuHigh(WidgetTester tester) => tester.getSize(find.byType(MenuPanel)).height;

/// An iPhone 16 on its side: what its camera, its round corners and the line at the bottom take of it.
const camera = Size(852, 393), room = Rect.fromLTRB(59, 0, 793, 393);

void lay(WidgetTester tester, {bool down = true}) {
  final taken = down ? const FakeViewPadding(left: 59, right: 59, bottom: 21) : const FakeViewPadding(top: 59);
  tester.view
    ..physicalSize = down ? camera : camera.flipped
    ..devicePixelRatio = 1
    ..padding = taken
    ..viewPadding = taken;
  addTearDown(tester.view.reset);
}

/// The app itself on the terminal [t], at its home screen.
Future<void> pumpWholeApp(WidgetTester tester, Terminal t) async {
  await tester.pumpWidget(
    PosApp(
      settings: t.settings,
      api: t.api,
      outbox: t.outbox,
      session: t.session,
      camera: NoCamera(),
      photos: t.photos,
      relay: PrintRelay(t.api, t.settings),
      phone: PhoneClient(FakeStack()),
      deskPhones: DeskPhoneWatcher(t.api, t.settings),
    ),
  );
  await tester.pumpAndSettle();
}

/// A screen that counts its taps, to see whether it is the same one after the phone was turned.
class Counting extends StatefulWidget {
  const Counting({super.key});

  @override
  State<Counting> createState() => _CountingState();
}

class _CountingState extends State<Counting> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => setState(() => _taps++),
        child: Text('$_taps taps, ${MediaQuery.sizeOf(context).width} wide, ${MediaQuery.paddingOf(context)}'),
      ),
    ),
  );
}

void main() {
  setUpAll(deviceLetters); // a test's own letters are squares: a name takes lines that no device gives it

  group('the camera and the round corners of a phone on its side', () {
    testWidgets('a screen stands between the two strips, and is laid out for the width it has there', (tester) async {
      lay(tester);
      await tester.pumpWidget(opens(() => const Counting()));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Counting)), room);
      expect(find.text('0 taps, 734.0 wide, EdgeInsets(0.0, 0.0, 0.0, 21.0)'), findsOneWidget);
    });

    testWidgets('turned upright and back it keeps what was done on it', (tester) async {
      lay(tester);
      await tester.pumpWidget(opens(() => const Counting()));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TextButton));
      lay(tester, down: false);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(Counting)), Offset.zero & camera.flipped);
      expect(find.text('1 taps, 393.0 wide, EdgeInsets(0.0, 59.0, 0.0, 0.0)'), findsOneWidget);
      lay(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 taps, 734.0 wide'), findsOneWidget);
    });

    testWidgets('the home screen and a check do too, and a dish is named in whole words', (tester) async {
      final t = await terminal(tester);
      lay(tester);
      t.hub.orders.add(table('o1', {'L1': line('Chicken Chow Fun')}));
      await pumpWholeApp(tester, t);
      expect(tester.getRect(find.byType(OrdersScreen)), room);
      await tester.tap(find.text('A7'));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(OrderScreen)), room);
      expect(tester.takeException(), isNull);
      // The name of a dish has the room it has on a screen of that width with nothing at its sides. (It had
      // a letter or two to a line: the strips were kept clear a second time inside the check's row.)
      final name = find.text('Chicken Chow Fun');
      final here = tester.getSize(name);
      tester.view
        ..physicalSize = room.size
        ..padding = FakeViewPadding.zero
        ..viewPadding = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(here, tester.getSize(name));
      expect(here.height, lessThan(50)); // two lines
      await stop(tester);
    });
  });

  for (final size in sideways) {
    final phone = 'on a phone of ${size.width.toInt()} by ${size.height.toInt()}';

    testWidgets('$phone a new to-go order says its name, its number and its time in one slim line', (tester) async {
      await pumpPhone(tester, size: size);
      await tapKey(tester, 'to-go');
      expect(
        [
          for (final part in ['name', 'phone', 'when']) says(tester, 'takeout-$part-line'),
        ],
        ['Name', 'Phone', 'ASAP'],
      );
      for (final box in ['takeout-name', 'takeout-phone', 'when:asap']) {
        expect(key(box), findsNothing);
      }
      expect(tester.getSize(key('order-details')).height, lessThan(36));
      // the bar, the line and the chips over the menu are what it does not have
      expect(menuHigh(tester), greaterThan(size.height - 150));
      await stop(tester);
    });
  }

  testWidgets('the buttons of when it is for come out under the word that was tapped, and a pick puts them back', (
    tester,
  ) async {
    await pumpPhone(tester, size: sideways.first);
    await tapKey(tester, 'to-go');
    final high = menuHigh(tester);
    await tapKey(tester, 'takeout-when-line');
    expect(key('when:30'), findsOneWidget);
    final word = tester.getRect(key('takeout-when-line')), out = tester.getRect(paper);
    expect(out.left <= word.left && out.right >= word.right, isTrue, reason: '$word over $out');
    expect(menuHigh(tester), high); // over the menu, which keeps its room
    await tapKey(tester, 'when:30');
    expect(key('when:30'), findsNothing);
    expect(says(tester, 'takeout-when-line'), isNot('ASAP'));
    await stop(tester);
  });

  testWidgets('the arrow stands at the end of what it opens, takes a finger, and closes it again', (tester) async {
    await pumpPhone(tester, size: sideways.first);
    await tapKey(tester, 'to-go');
    final arrow = tester.getRect(key('details-more')), reach = tester.getRect(key('details-more-reach'));
    expect((reach.left, reach.right), (arrow.left, arrow.right));
    expect(reach.top, lessThanOrEqualTo(arrow.bottom + 1)); // the line's own edge is between the two
    expect(reach.bottom - arrow.top, greaterThanOrEqualTo(44));
    await tester.tapAt(reach.center);
    await tester.pumpAndSettle();
    expect(detailsOpen(tester), isTrue);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(paper).right, moreOrLessEquals(arrow.right, epsilon: 1));
    expect(key('takeout-name'), findsOneWidget); // the boxes, over the rest
    await closeDetails(tester);
    expect(key('takeout-name'), findsNothing);
    await stop(tester);
  });

  testWidgets('an order for later with an allergy keeps its menu, while its day and time are out too', (tester) async {
    final now = DateTime.now();
    final noon = DateTime(now.year, now.month, now.day + 1, 12, 30);
    final order = kept('o7', promisedAt: noon)
      ..['allergies'] = [
        {
          'seat': null,
          'allergens': ['peanuts', 'sesame'],
          'note': '',
        },
      ];
    await pumpOrder(tester, order, size: sideways.first);
    expect(find.textContaining('ALLERGY'), findsOneWidget);
    expect(says(tester, 'takeout-when-line'), whenShort(noon.millisecondsSinceEpoch, now));
    final high = menuHigh(tester);
    expect(high, greaterThan(150));
    await tapKey(tester, 'takeout-when-line');
    await tapKey(tester, 'when:later');
    expect(key('takeout-time'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(menuHigh(tester), high);
    await stop(tester);
  });

  testWidgets('a bar tab has its name on the slim line', (tester) async {
    await pumpPhone(tester, size: sideways.first);
    await tapKey(tester, 'new-tab');
    expect(says(tester, 'tab-name-line'), 'Name on the tab');
    expect(tester.getSize(key('order-details')).height, lessThan(36));
    await tapKey(tester, 'tab-name-line');
    expect(tester.widget<TextField>(key('tab-name')).focusNode!.hasFocus, isTrue);
    await stop(tester);
  });
}
