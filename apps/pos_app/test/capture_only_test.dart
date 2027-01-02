import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/floor.dart';
import 'package:pos_app/local_order.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/menu_panel.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ADR 6: with every backend gone, a screen keeps taking orders against what it read last.

Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;

/// A pretend hub and cloud serving the fixtures; any address can be switched off.
class FakeBackends {
  final Set<String> down = {};
  final List<Map<String, dynamic>> ops = [];
  final List<String> requests = []; // the path of every read that reached a backend
  int revision = 3; // the menu's revision; a save moves it

  /// What the hub's checks say of which rates tax which class of dish; none from a hub older than the table.
  Map<String, dynamic>? taxTable;

  /// The checks of other orders, by the order's id: `/orders/o1/check` is the fixture's dine-in check.
  final Map<String, Map<String, dynamic>> checks = {};

  int reads(String path) => requests.where((p) => p == path).length;

  /// Between [hold] and [letGo] a backend takes each call and says nothing back: a hub that is switched
  /// off on its own network, which a call waits its whole time for. [waiting] are the calls that wait now.
  Completer<void>? _held;
  int waiting = 0;

  void hold() => _held = Completer<void>();

  void letGo() {
    _held?.complete();
    _held = null;
  }

  http.Client client() => MockClient((request) async {
    if (_held case final gate?) {
      waiting++;
      await gate.future;
      waiting--;
    }
    final base = '${request.url.scheme}://${request.url.host}:${request.url.port}';
    if (down.contains(base)) throw http.ClientException('connection refused', request.url);
    if (request.method == 'GET') requests.add(request.url.path);
    if (request.method == 'POST' && request.url.path.endsWith('/ops')) {
      final batch = (jsonDecode(request.body) as List).cast<Map<String, dynamic>>();
      ops.addAll(batch);
      return http.Response(
        jsonEncode({
          'accepted': [for (final op in batch) op['op_id']],
          'cursor': 1,
        }),
        202,
      );
    }
    final body = switch (request.url.path) {
      '/menu' => fixture('menu')..['revision'] = revision,
      '/menu/revision' => {'revision': revision},
      '/menu/items/GTC' => fixture('item_gtc'),
      '/menu/items' => {
        'revision': revision,
        'items': [
          {...fixture('item_gtc'), 'entry_id': 'dinner:87'},
        ],
      },
      '/menu/price' => {'name': "General Tso's Chicken (Pint)", 'unit_price': '13.95', 'problems': []},
      '/floor' => fixture('floor'),
      '/orders/o1/check' => {...fixture('check'), 'tax_table': ?taxTable},
      final path when path.endsWith('/check') => checks[path.split('/')[2]],
      _ => null,
    };
    if (body == null) return http.Response('{"detail":"no such thing"}', 404);
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  });
}

/// A terminal: its settings, a pretend hub and cloud, its outbox and its saved reads, in [folder] (a new
/// one by default; the folder of an earlier terminal makes this one the same device after a restart).
Future<(FakeBackends, PosApi, Outbox, ReadCache)> harness({
  List<String> endpoints = const ['http://hub:8000'],
  Directory? folder,
  FakeBackends? backends,
  Duration timeout = const Duration(milliseconds: 200),
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(device: 't1', endpoints: endpoints, prefs: prefs);
  backends ??= FakeBackends();
  if (folder == null) {
    folder = await Directory.systemTemp.createTemp('pos_read_cache');
    final made = folder;
    addTearDown(() => removed(made));
  }
  final cache = await ReadCache.open(folder);
  final api = PosApi(settings, client: backends.client(), timeout: timeout, cache: cache);
  final outbox = Outbox(api, settings, store: MemoryStore());
  return (backends, api, outbox, cache);
}

/// Removes a terminal's [folder] when its test is over. A file that lands in it while it is being emptied
/// leaves it "not empty" and fails the test from its tear-down, as CI once did to a test whose body had
/// passed (`Directory not empty, errno = 39`). These tests do not wait for a screen's read to finish: they
/// go on once the pretend hub was asked, and the save of its answer (`ReadCache.putText`) may still be in
/// hand at the end. So the folder is emptied again a moment later, a few times. Nothing is let go in
/// between: what was being written lands, and no new write can start.
void removed(Directory folder) {
  for (var left = 5; ; left--) {
    try {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      return;
    } on FileSystemException {
      if (left == 0) rethrow;
      sleep(const Duration(milliseconds: 100));
    }
  }
}

/// Lets real work (files, a worker isolate) finish: a pause, then a frame, until [done] or a few seconds pass.
Future<void> settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await tester.pump();
  }
  expect(done(), isTrue);
}

void main() {
  test('with every backend down, the saved menu, dishes, floor and tax rates still serve', () async {
    final (backends, api, _, cache) = await harness();
    ConnectionLevel level() => api.connection.value.levelWith(api.settings.endpoints);

    // Nothing saved yet: an outage leaves the screen with nothing to work from.
    backends.down.add('http://hub:8000');
    await expectLater(api.menus(), throwsA(isA<ApiException>()));
    expect(level(), ConnectionLevel.lost);
    expect(api.connection.value.capturing, isFalse);

    backends.down.clear();
    final (revision, menus) = await api.menus();
    expect(revision, 3);
    expect(await api.prefetchItems(revision: revision), 1);
    await api.floor();
    await api.check('o1');
    expect(level(), ConnectionLevel.usual);
    expect(cache.hasMenu, isTrue);

    backends.down.add('http://hub:8000');
    final (again, saved) = await api.menus();
    expect(again, 3);
    expect(saved.map((m) => m.menu), menus.map((m) => m.menu));
    expect(api.connection.value.capturing, isTrue);
    expect(level(), ConnectionLevel.capturing);
    final detail = await api.item('GTC', entryId: 'dinner:87'); // saved by the prefetch
    expect(detail.groups.map((g) => g.groupId), ['spice', 'rice', 'addons']);
    expect((await api.item('GTC')).item, 'GTC'); // never read without an entry: any saved size of the dish
    await expectLater(api.item('WINGS'), throwsA(isA<ApiException>())); // never saved at all
    expect((await api.floor()).checksAt('A7'), hasLength(1)); // the last picture of the floor
    expect(api.savedTaxes!.taxLines.map((t) => t.ratePct), ['6.25', '0.75']);
    expect((api.savedTaxes!.estimated, api.savedTaxes!.taxRatePct), (true, '7.00'));
    expect(cache.menuAt, isNotNull);
  });

  test('a saved dish that this app can make nothing of counts as none, and it is the hub that is missing', () async {
    final (backends, api, _, cache) = await harness();
    await cache.putText('item:GTC|dinner:87:en', '{"item": "GTC"}'); // (its sizes and choices are not in it)
    backends.down.add('http://hub:8000');
    await expectLater(
      api.item('GTC', entryId: 'dinner:87'),
      throwsA(isA<ApiException>().having((err) => err.away, 'no hub answers', isTrue)),
    );
  });

  test('operations stamped while capturing only carry the offline flag, the rest do not', () async {
    final (backends, api, outbox, _) = await harness();
    await api.menus();
    await outbox.add('o1', 'create', {'table': 'A7'});
    await outbox.flush();
    expect(backends.ops.single['data'], {'table': 'A7'});

    backends.down.add('http://hub:8000');
    await expectLater(api.menuRevision(), throwsA(isA<ApiException>())); // the poll that notices
    expect(api.connection.value.capturing, isTrue);
    await outbox.add('o1', 'add_line', {'line_id': 'L1', 'item': 'Egg roll', 'qty': 1});
    await outbox.flush();
    expect(outbox.pendingOps.single['data'], {'line_id': 'L1', 'item': 'Egg roll', 'qty': 1, 'offline': true});

    backends.down.clear();
    await outbox.flush();
    expect(outbox.pending, 0);
    expect(backends.ops.last['data']['offline'], isTrue);
    expect(api.connection.value.capturing, isFalse);
  });

  test('a check opened with no backend works its tax from the saved rates and prices dishes from the menu', () async {
    final (_, api, _, _) = await harness();
    await api.check('o1'); // the rates come with every check read
    final order = withLocalOps(const Order.empty('o2'), [
      {
        'order_id': 'o2',
        'kind': 'create',
        'data': {'table': 'B2'},
      },
      {
        'order_id': 'o2',
        'kind': 'add_line',
        'data': {'line_id': 'L1', 'item': 'GTC', 'qty': 2},
      },
    ]);
    final check = estimateCheck(api.savedTaxes, order, {'L1': const LocalLine(unitPrice: '13.95')});
    expect((check.estimated, check.subtotal, check.tax, check.total), (true, '27.90', '1.95', '29.85'));

    final gtc = ItemDetail.fromJson(fixture('item_gtc'));
    final request = LineRequest(
      variantId: 'GTC:quart',
      entryId: 'dinner:87',
      selections: {
        'rice': ['rice:brown'],
        'addons': ['addons:shrimp', 'addons:sauce'],
      },
      prefixes: {'addons:shrimp': 'no'},
    );
    final priced = localPrice('GTC (Quart)', gtc.variants, gtc, request);
    // 24.95 + 1.00 brown rice + 0.50 sauce; the shrimp marked "no" costs nothing, as on the hub
    expect((priced.unitPrice, priced.estimated, priced.ok), ('26.45', true, true));
    final missing = localPrice('GTC', gtc.variants, gtc, LineRequest(variantId: 'GTC:pint'));
    expect(missing.problems, ['Choose rice']);
  });

  test("a check opened with no backend taxes each dish by its class, from the last check's table", () async {
    const rate = {'jurisdiction': 'MA'};
    final backends = FakeBackends()
      ..taxTable = {
        'rounding': 'check',
        'rates': [
          {...rate, 'component': 'ma_meals', 'name': 'MA meals tax', 'rate_pct': '6.25'},
          {...rate, 'component': 'ma_local_meals', 'name': 'Local meals tax', 'rate_pct': '0.75'},
          {...rate, 'component': 'liquor', 'name': 'Liquor tax', 'rate_pct': '2.5'},
        ],
        'classes': {
          'default': ['ma_meals', 'ma_local_meals'],
          'alcohol': ['ma_meals', 'ma_local_meals', 'liquor'],
          'gift_card': <String>[],
        },
      };
    final (_, api, _, _) = await harness(backends: backends);
    await api.check('o1'); // the table comes with every check read, and is kept with the rates
    backends.down.add('http://hub:8000');
    Map<String, dynamic> add(String id) => {
      'order_id': 'o2',
      'kind': 'add_line',
      'data': {'line_id': id, 'item': id, 'qty': 1},
    };
    final order = withLocalOps(const Order.empty('o2'), [add('roll'), add('beer'), add('card'), add('soup')]);
    final check = estimateCheck(api.savedTaxes, order, {
      'roll': const LocalLine(unitPrice: '10.00', taxClass: 'prepared_food'),
      'beer': const LocalLine(unitPrice: '8.00', taxClass: 'alcohol'),
      'card': const LocalLine(unitPrice: '50.00', taxClass: 'gift_card'),
      'soup': const LocalLine(unitPrice: '2.00'), // the menu on disk did not say: taxed as food
    });
    // the meals taxes on the food and the drink, the liquor tax on the drink alone, nothing on the card
    expect(
      [for (final t in check.taxLines) (t.component, t.amount)],
      [('ma_meals', '1.25'), ('ma_local_meals', '0.15'), ('liquor', '0.20')],
    );
    expect((check.subtotal, check.tax, check.taxRatePct, check.total), ('70.00', '1.60', '9.50', '71.60'));
  });

  test('the saved rates are kept for each kind of order: a takeout check opened with no backend is taxed by '
      'the takeout table, though a dine-in check was read last', () async {
    // a location where food to take out pays no local meals tax (the hub's table depends on the kind of order)
    const meals = {'component': 'ma_meals', 'name': 'MA meals tax', 'jurisdiction': 'MA', 'rate_pct': '6.25'};
    const local = {'component': 'ma_local_meals', 'name': 'Local meals tax', 'jurisdiction': 'MA', 'rate_pct': '0.75'};
    Map<String, dynamic> table(List<String> onFood) => {
      'rounding': 'check',
      'rates': [meals, local],
      'classes': {'default': onFood},
    };
    final backends = FakeBackends()
      ..taxTable = table(['ma_meals', 'ma_local_meals'])
      ..checks['o5'] = {
        ...fixture('check'),
        'order_id': 'o5',
        'order_type': 'takeout',
        'tax_lines': [
          {...meals, 'base': '38.95', 'amount': '2.43'},
        ],
        'tax': '2.43',
        'total': '41.38',
        'tax_rate_pct': '6.25',
        'tax_table': table(['ma_meals']),
      };
    final folder = await Directory.systemTemp.createTemp('pos_read_cache');
    addTearDown(() => removed(folder));
    final (_, api, _, _) = await harness(backends: backends, folder: folder);
    await api.check('o5'); // a takeout check
    await api.check('o1'); // then a dine-in check, the last one read before the hub went
    backends.down.add('http://hub:8000');

    Check estimate(PosApi api, String? kind) {
      final order = withLocalOps(const Order.empty('o6'), [
        {
          'order_id': 'o6',
          'kind': 'create',
          'data': {'order_type': ?kind, 'customer_name': 'Linda'},
        },
        {
          'order_id': 'o6',
          'kind': 'add_line',
          'data': {'line_id': 'L1', 'item': 'Egg roll', 'qty': 1},
        },
      ]);
      return estimateCheck(api.savedTaxesFor(order.orderType), order, {'L1': const LocalLine(unitPrice: '10.00')});
    }

    expect((estimate(api, 'takeout').taxRatePct, estimate(api, 'takeout').tax), ('6.25', '0.63'));
    expect((estimate(api, 'dine_in').taxRatePct, estimate(api, 'dine_in').tax), ('7.00', '0.71'));
    expect(estimate(api, null).tax, '0.71'); // an order that names no kind is dine-in, as on the hub
    // a kind no check was read of: the rates of the last check read, as before
    expect(api.savedTaxesFor('delivery')!.taxRatePct, '7.00');
    expect(api.savedTaxes!.taxRatePct, '7.00');

    // and they are still there when the app starts again with no hub
    final (_, restarted, _, _) = await harness(backends: backends, folder: folder);
    expect(estimate(restarted, 'takeout').tax, '0.63');
    expect(estimate(restarted, 'dine_in').tax, '0.71');
  });

  test('checks opened offline are listed and on the floor until a backend has them', () async {
    final (backends, _, outbox, _) = await harness();
    backends.down.add('http://hub:8000');
    await outbox.add('o3', 'create', {'table': 'B2', 'guests': 3, 'server': 'Amy'});
    await outbox.addAll('o3', [
      ('add_line', {'line_id': 'L1', 'item': 'Egg roll', 'qty': 2, 'course': '1'}),
      ('fire', {'course': '1'}),
    ]);
    await outbox.add('o4', 'add_line', {'line_id': 'L1', 'item': 'Tea'}); // the backend has o4 already
    await outbox.flush();
    final queued = queuedOrders(outbox);
    expect(queued.map((o) => o.orderId), ['o3']);
    expect(queued.single.activeLines.single.qty, 2);
    final checks = queuedChecks(outbox);
    final b2 = checks['B2']!.single;
    expect((b2.orderId, b2.guests, b2.server, b2.items), ('o3', 3, 'Amy', 2));
    expect(b2.fired, ['1']);
    expect(b2.held, isEmpty);
    expect((b2.stage, b2.openedMs == null), ('fired', false));
    final plan = FloorPlan.fromJson(fixture('floor')).withChecks(checks);
    expect(plan.checksAt('B2').single.orderId, 'o3');
    expect(plan.checksAt('A7'), hasLength(1));
  });

  testWidgets('the status icon goes amber on a backup, and red with the bar and the card when nothing answers', (
    tester,
  ) async {
    // files are real work: the harness and the read that saves the menu run as such
    final (backends, api, outbox, _) = (await tester.runAsync(() async {
      final made = await harness(endpoints: ['http://hub:8000', 'http://cloud:8000']);
      await made.$2.menus(); // saved while the hub answers
      return made;
    }))!;
    // the bar as the order screen has it: what the outage means is said under the title, and the screen
    // under the bar is the same screen in the same place
    await tester.pumpWidget(
      MaterialApp(
        theme: PosTheme.light(),
        home: Scaffold(
          appBar: WhileCapturing(
            api: api,
            bar: (context, capturing) => AppBar(
              backgroundColor: awayBarColor(context, away: capturing),
              title: BarTitle(
                title: const Text('Table 4', key: ValueKey('title')),
                note: capturing ? captureWords : null,
                noteKey: const ValueKey('capture-note'),
              ),
              actions: [StatusIcon(api: api, outbox: outbox)],
            ),
          ),
          body: Column(
            children: [FilledButton(key: const ValueKey('first'), onPressed: () {}, child: const Text('First'))],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Rect at(String key) => tester.getRect(find.byKey(ValueKey(key)));
    Color? barColor() => tester.widget<AppBar>(find.byType(AppBar)).backgroundColor;
    final (title, first) = (at('title'), at('first'));
    expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-note')), findsNothing);
    expect(barColor(), isNull);

    backends.down.add('http://hub:8000');
    await api.menuRevision(); // the cloud answers
    await tester.pumpAndSettle();
    expect(api.connection.value.endpoint, 'http://cloud:8000');
    expect(find.byIcon(Icons.cloud_sync_outlined), findsOneWidget);
    expect(find.byKey(const ValueKey('capture-note')), findsNothing);
    expect(barColor(), isNull);
    await tester.tap(find.byKey(const ValueKey('status')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('runbook:backup')), findsOneWidget);
    expect(find.textContaining('On a backup: http://cloud:8000'), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const ValueKey('runbook:backup')))).pop();
    await tester.pumpAndSettle();

    backends.down.add('http://cloud:8000');
    await expectLater(api.menuRevision(), throwsA(isA<ApiException>()));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(const ValueKey('status')), matching: find.byIcon(Icons.cloud_off)),
      findsOneWidget,
    );
    // The bar is the colour of trouble and says what it means, in the room it already had: its title and
    // the first thing on the screen are exactly where they were (the owner's rule: nothing drops in by
    // itself and pushes the screen down).
    final scheme = Theme.of(tester.element(find.byType(AppBar))).colorScheme;
    expect(barColor(), scheme.errorContainer);
    expect(tester.widget<Text>(find.byKey(const ValueKey('capture-note'))).data, captureWords);
    expect((at('title'), at('first')), (title, first));
    final note = at('capture-note');
    expect(note.top >= title.bottom && note.bottom <= kToolbarHeight, isTrue, reason: '$note under $title');
    await tester.tap(find.byKey(const ValueKey('status')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('runbook:capturing')), findsOneWidget);
    expect(find.text('Hubs and internet down: taking orders only'), findsOneWidget);
    expect(find.textContaining('Menu saved just now'), findsOneWidget);
    expect(find.textContaining('Tax rates not saved yet'), findsOneWidget);
    expect(find.textContaining('Nothing prints: tell the kitchen by hand.'), findsOneWidget);
  });

  testWidgets('the item sheet prices a dish from the saved menu when nothing answers and still adds it', (
    tester,
  ) async {
    final (backends, api, _, _) = (await tester.runAsync(() async {
      final made = await harness();
      await made.$2.menus();
      await made.$2.prefetchItems(revision: 3);
      return made;
    }))!;
    backends.down.add('http://hub:8000');
    await expectLater(api.menuRevision(), throwsA(isA<ApiException>()));

    final chefs = ((fixture('menu')['menus'] as List)[0]['sections'] as List)[1] as Map<String, dynamic>;
    final entry = MenuEntry.fromJson((chefs['entries'] as List)[0] as Map<String, dynamic>);
    ChosenLine? result;
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<ChosenLine>(
              context: context,
              builder: (_) => ItemSheet(api: api, entry: entry),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    // the sheet reads the saved dish from its file: real work again
    await tester.runAsync(() async {
      await tester.tap(find.text('open'));
      await settle(tester, () => find.byKey(const ValueKey('price-estimated')).evaluate().isNotEmpty);
      expect(find.text('\$13.95'), findsOneWidget); // the pint with its free defaults
      await tester.tap(find.text('Add'));
      await settle(tester, () => result != null);
    });
    expect(result!.unitPrice, '13.95');
    expect(result!.taxClass, 'prepared_food'); // as the saved dish says: the check taxes it as food
    expect(result!.request.selections['rice'], ['rice:white']);
  });
  test('every dish is saved once per menu revision: another screen, or a restart, downloads nothing', () async {
    final (backends, api, _, cache) = await harness();
    final prefs = await SharedPreferences.getInstance();
    await api.menus();
    expect(await api.prefetchItems(revision: 3), 1);
    expect(cache.itemsRevision(), 3);
    expect(await api.prefetchItems(revision: 3), 0);
    expect(backends.reads('/menu/items'), 1);
    // nothing of it lands in the preference store, which rewrites itself whole on every write
    expect(prefs.getKeys().where((k) => k.startsWith('read')), isEmpty);

    // the app starts over on the same device: the dishes are still there
    final (_, restarted, _, again) = await harness(folder: cache.folder, backends: backends);
    expect(again.itemsRevision(), 3);
    expect(await restarted.prefetchItems(revision: 3), 0);
    expect(backends.reads('/menu/items'), 1);
    expect((await restarted.item('GTC', entryId: 'dinner:87')).item, 'GTC');

    // a manager saved the menu: the dishes are read again, once, however many screens ask at the same time
    backends.revision = 4;
    final both = await Future.wait([restarted.prefetchItems(revision: 4), restarted.prefetchItems(revision: 4)]);
    expect(both, [1, 1]);
    expect(backends.reads('/menu/items'), 2);
    expect(again.itemsRevision(), 4);
  });

  testWidgets('opening the menu twice reads the menu twice and the dishes once', (tester) async {
    await tester.runAsync(() async {
      final (backends, api, _, _) = await harness();
      Widget panel() => MaterialApp(
        home: Scaffold(
          body: MenuPanel(api: api, onChosen: (_) {}),
        ),
      );
      await tester.pumpWidget(panel());
      await settle(tester, () => backends.reads('/menu/items') == 1);
      expect(backends.reads('/menu'), 1);
      await tester.pumpWidget(const SizedBox()); // the order screen closes
      await tester.pumpWidget(panel()); // and the next order opens
      await settle(tester, () => backends.reads('/menu') == 2);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(backends.reads('/menu/items'), 1);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
