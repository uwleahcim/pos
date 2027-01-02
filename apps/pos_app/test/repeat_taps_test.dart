import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/floor_view.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'phone_test.dart' show FakeStack, active;
import 'voids_test.dart' show gtc, rules;

/// A tap that opens a check asks the hub a few things on its way (who takes tables, whether tables have
/// seats, the courses), and a hub that is slow to answer leaves the map as it was for a second or two. The
/// same table tapped again meanwhile, or another, opens nothing more: one tap, one check, one screen
/// (docs/one-tap-one-check.md). So does a box on the check that asks the hub for something before it opens.

const amy = Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
const mike = Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
const holly = Staff(staffId: 's4', name: 'Holly', role: 'host', method: 'pin');

/// How long the pretend hub takes over each answer a test says is slow. Under the two seconds after which
/// the app gives up on a call: this is a hub that lags, not one that is gone.
const lag = Duration(milliseconds: 900);

/// The pretend hub behind a slow wire: every call whose path [slow] says yes to takes [lag] to answer, once
/// the test has turned the lag on (the screen comes up at full speed first).
class Wire {
  Wire(this.hub, this.slow);

  final Hub hub;
  final bool Function(http.Request request) slow;
  bool lagging = false;

  /// How long a slow call takes, where a test wants some slower than others; [lag] otherwise.
  Duration Function(http.Request request)? takes;

  late final http.Client client = MockClient((request) async {
    if (lagging && slow(request)) await Future<void>.delayed(takes?.call(request) ?? lag);
    return hub.handle(request);
  });
}

/// Every call is slow.
bool everything(http.Request request) => true;

/// What a screen asks is slow, what it sends goes at once: the hub has a check before the screen that
/// opened it has drawn it.
bool reads(http.Request request) => request.method == 'GET';

/// The home screen of a terminal [who] is signed in at, on its floor map (A7 is Amy's with the check o1, the
/// rest are free), with the hub behind a [Wire].
Future<(Terminal, Wire)> pumpHome(
  WidgetTester tester,
  Staff who, {
  bool Function(http.Request request) slow = everything,
  void Function(Hub hub)? hub,
  PhoneClient? phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
  final pretend = Hub();
  hub?.call(pretend);
  final wire = Wire(pretend, slow);
  final api = PosApi(settings, client: wire.client);
  final session = Session(api)..staff = who;
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = const Size(1100, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: OrdersScreen(
        api: api,
        outbox: outbox,
        settings: settings,
        session: session,
        camera: NoCamera(),
        photos: photos,
        phone: phone,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (Terminal(pretend, api, outbox, photos, session, settings), wire);
}

/// Every check's screen that is up, the ones under another screen too: a second one over the first is two.
Finder checkScreens() => find.byType(OrderScreen, skipOffstage: false);

/// The checks the terminal opened, by order id.
List<String> opened(Hub hub) => [
  for (final (id, op) in hub.sent)
    if (op['kind'] == 'create') id,
];

/// The hub has answered everything it was asked, slow as it is, and the screen has drawn what came of it.
Future<void> answered(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

/// The end of a test: the screen goes, and what it had still asked of the slow hub is answered to nobody.
Future<void> finish(WidgetTester tester, Wire wire) async {
  wire.lagging = false;
  await stop(tester);
  await tester.pump(const Duration(seconds: 4));
}

/// A tap at a spot of the screen, whatever is drawn there by now, and a moment after it.
Future<void> tapTable(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 120));
}

void main() {
  testWidgets('a free table tapped again and again while the hub is slow to answer opens one check', (tester) async {
    final (t, wire) = await pumpHome(tester, mike);
    final at = tester.getCenter(find.text('A8'));
    wire.lagging = true;
    for (var tap = 0; tap < 4; tap++) {
      await tapTable(tester, at);
    }
    await answered(tester);
    expect(opened(t.hub), hasLength(1));
    expect(checkScreens(), findsOneWidget);
    await finish(tester, wire);
  });

  testWidgets('tapped again once the hub has its check and the screen is still on its way: still one check', (
    tester,
  ) async {
    // the hub took the new check at once, so the map no longer holds it as one of this screen's own, and
    // has not read the floor again yet: for that moment the table looks free
    final (t, wire) = await pumpHome(tester, mike, slow: reads);
    final at = tester.getCenter(find.text('A8'));
    wire.lagging = true;
    await tapTable(tester, at);
    await tester.pump(lag); // whose table it is and whether it has seats: answered, and the check is sent
    expect(opened(t.hub), hasLength(1));
    expect(checkScreens(), findsNothing); // the courses are still being asked for
    await tapTable(tester, at);
    await tapTable(tester, at);
    await answered(tester);
    expect(opened(t.hub), hasLength(1));
    expect(checkScreens(), findsOneWidget);
    await finish(tester, wire);
  });

  testWidgets('a seated table tapped twice while the hub is slow opens its check once', (tester) async {
    final (t, wire) = await pumpHome(tester, mike, hub: (hub) => hub.orders.add(table('o1', {})));
    final at = tester.getCenter(find.text('A7'));
    wire.lagging = true;
    await tapTable(tester, at);
    await tapTable(tester, at);
    await answered(tester);
    expect(checkScreens(), findsOneWidget);
    expect(opened(t.hub), isEmpty);
    await finish(tester, wire);
  });

  testWidgets('another table tapped while the first is still opening opens nothing', (tester) async {
    final (t, wire) = await pumpHome(tester, mike);
    final first = tester.getCenter(find.text('A8'));
    final other = tester.getCenter(find.text('A9'));
    wire.lagging = true;
    await tapTable(tester, first);
    await tapTable(tester, other);
    await answered(tester);
    expect(opened(t.hub), hasLength(1));
    final (_, op) = t.hub.sent.singleWhere((sent) => sent.$2['kind'] == 'create');
    expect((op['data'] as Map)['table'], 'A8');
    expect(checkScreens(), findsOneWidget);
    await finish(tester, wire);
  });

  testWidgets('the table that was tapped stands out until its check is on the screen', (tester) async {
    final (_, wire) = await pumpHome(tester, mike);
    OrdersScreenProbe probe() => OrdersScreenProbe(tester);
    expect(probe().opening, isNull);
    final at = tester.getCenter(find.text('A8'));
    final before = tester.getRect(find.byKey(const ValueKey('table-look:A8')));
    wire.lagging = true;
    await tapTable(tester, at);
    expect(probe().opening, 'A8');
    // it is the table's own edge that says so: nothing was added, and nothing moved
    expect(tester.getRect(find.byKey(const ValueKey('table-look:A8'))), before);
    await answered(tester);
    expect(checkScreens(), findsOneWidget);
    expect(probe().opening, isNull);
    await finish(tester, wire);
  });

  testWidgets('back at the map the next table opens as before', (tester) async {
    final (t, wire) = await pumpHome(tester, mike);
    final first = tester.getCenter(find.text('A8'));
    final other = tester.getCenter(find.text('A9'));
    wire.lagging = true;
    await tapTable(tester, first);
    await answered(tester);
    expect(checkScreens(), findsOneWidget);
    await tester.pageBack();
    await answered(tester);
    expect(checkScreens(), findsNothing);
    await tapTable(tester, other);
    await answered(tester);
    expect(checkScreens(), findsOneWidget);
    expect(opened(t.hub), hasLength(2));
    await finish(tester, wire);
  });

  testWidgets('a host who thinks better of it can tap the table again', (tester) async {
    final (t, wire) = await pumpHome(tester, holly);
    final at = tester.getCenter(find.text('A8'));
    wire.lagging = true;
    await tapTable(tester, at);
    await tapTable(tester, at); // while the hub is asked who takes tables: one box comes up, not two
    await answered(tester);
    expect(find.text('Seat A8'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Seat A8'), findsNothing);
    expect(opened(t.hub), isEmpty);
    await tapTable(tester, at);
    await answered(tester);
    expect(find.text('Seat A8'), findsOneWidget);
    await finish(tester, wire);
  });

  testWidgets('a call picked up while a table is opening still gets its order: only taps wait their turn', (
    tester,
  ) async {
    final stack = FakeStack();
    final phone = PhoneClient(stack, clock: () => DateTime(2026, 11, 3, 18));
    await phone.apply(active);
    stack.events!.registered();
    final (t, wire) = await pumpHome(tester, mike, phone: phone);
    final at = tester.getCenter(find.text('A8'));
    wire.lagging = true;
    await tapTable(tester, at);
    stack.events!.incomingCall('c1', number: '+17815551234');
    stack.events!.callAccepted('c1');
    await answered(tester);
    // the table's check and, over it, the caller's new order
    expect(opened(t.hub), hasLength(1));
    expect(checkScreens(), findsNWidgets(2));
    expect(find.byKey(const ValueKey('order-details')), findsOneWidget);
    await finish(tester, wire);
  });

  testWidgets('a check in the list tapped twice while the hub is slow opens once', (tester) async {
    final (_, wire) = await pumpHome(tester, mike, hub: (hub) => hub.orders.add(table('o1', {})));
    await tester.tap(find.byTooltip('List of checks'));
    await tester.pumpAndSettle();
    final at = tester.getCenter(find.byKey(const ValueKey('order-row:o1')));
    wire.lagging = true;
    await tapTable(tester, at);
    await tapTable(tester, at);
    await answered(tester);
    expect(checkScreens(), findsOneWidget);
    await finish(tester, wire);
  });

  testWidgets('Tab tapped twice while the hub is slow opens one tab', (tester) async {
    final (_, wire) = await pumpHome(tester, mike);
    final at = tester.getCenter(find.byKey(const ValueKey('new-tab')));
    wire.lagging = true;
    await tapTable(tester, at);
    await tapTable(tester, at);
    await answered(tester);
    expect(checkScreens(), findsOneWidget);
    await finish(tester, wire);
  });

  /// That it opens once, however often it is tapped, is in one_tap_test.dart.
  group('a box that asks the hub before it opens', () {
    const chicken = "General Tso's Chicken (Quart)";

    /// A7's check on the screen, with a chicken the kitchen has, at a hub that is slow from then on.
    Future<(Terminal, Wire)> pumpCheck(WidgetTester tester) async {
      final (t, wire) = await pumpHome(
        tester,
        mike,
        hub: (hub) => hub
          ..voids = rules
          ..orders.add(table('o1', {'L1': gtc()})),
      );
      await tester.tap(find.text('A7'));
      await tester.pumpAndSettle();
      wire.lagging = true;
      return (t, wire);
    }

    testWidgets('does not come up over what was opened while it was on its way', (tester) async {
      final (_, wire) = await pumpCheck(tester);
      wire.takes = (request) => Duration(milliseconds: request.url.path.contains('/menu/items/') ? 1600 : 400);
      await tapTable(tester, tester.getCenter(find.text(chicken)));
      await tapTable(tester, tester.getCenter(find.byKey(const ValueKey('bin-L1'))));
      await answered(tester);
      expect(find.text('Void $chicken?'), findsOneWidget);
      expect(find.byType(ItemSheet), findsNothing);
      await finish(tester, wire);
    });

    testWidgets('says nothing where the check was left before the hub had no answer for it', (tester) async {
      final (t, wire) = await pumpCheck(tester);
      for (final what in [chicken, 'Discount']) {
        await tapTable(tester, tester.getCenter(find.text(what)));
      }
      t.hub.down = true;
      Navigator.of(tester.element(checkScreens())).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(checkScreens(), findsNothing);
      await answered(tester); // (that it breaks nothing is what is tried here)
      expect(find.byType(SnackBar), findsNothing);
      t.hub.down = false;
      await tester.pump(const Duration(seconds: 5));
      await finish(tester, wire);
    });
  });
}

/// What the floor map was told to draw.
class OrdersScreenProbe {
  OrdersScreenProbe(this.tester);

  final WidgetTester tester;

  /// The table the map outlines as the one being opened.
  String? get opening => tester.widget<FloorView>(find.byType(FloorView, skipOffstage: false)).opening;
}
