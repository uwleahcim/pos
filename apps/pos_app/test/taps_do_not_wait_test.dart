// Taps that do not wait (audit of 2026-12-24, part 4): what a tap does shows before this device's disk has
// written it down, and what the screen already holds is not asked of the hub again before a dialog opens.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/desk_phone_watcher.dart';
import 'package:pos_app/main.dart';
import 'package:pos_app/menu.dart';
import 'package:pos_app/mishaps.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/print_relay.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/screens/floor_view.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/tile_picture.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:pos_app/takeout.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'counter_test.dart' show takeout;
import 'hub.dart';
import 'phone_test.dart' show FakeStack;

const eggRoll = 'e:dinner:1:EGGROLL';

/// A check with money still to take: two egg rolls and the tax.
const owing = {
  'lines': [
    {'line_id': 'L1', 'name': 'Egg roll', 'qty': 2, 'total': '10.00'},
  ],
  'subtotal': '10.00',
  'tax_rate_pct': '7.00',
  'tax': '0.70',
  'total': '10.70',
  'paid': '0.00',
  'due': '10.70',
};

/// A disk that is slow to take what is added to the queue: nothing is written until [gate] opens.
class SlowDisk extends MemoryStore {
  var gate = Completer<void>();

  @override
  Future<void> add(List<Map<String, dynamic>> added) async {
    await gate.future;
    return super.add(added);
  }
}

/// A disk that refuses what is added while [broken].
class BadDisk extends MemoryStore {
  var broken = false;

  @override
  Future<void> add(List<Map<String, dynamic>> added) async {
    if (broken) throw const FileSystemException('No space left on device');
    return super.add(added);
  }
}

/// Lets everything happen that needs no time to pass.
Future<void> settle() async {
  for (var turn = 0; turn < 20; turn++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<(Hub, PosApi, Settings)> bench() async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(
    device: 't1',
    endpoints: const ['http://hub:8000'],
    prefs: await SharedPreferences.getInstance(),
  );
  final hub = Hub();
  return (hub, PosApi(settings, client: MockClient(hub.handle)), settings);
}

void main() {
  group('what is rung in shows before the disk has it', () {
    test('the screens are told as soon as a tap is in the queue, and it is sent once it is written down', () async {
      final (hub, api, settings) = await bench();
      final disk = SlowDisk();
      final outbox = Outbox(api, settings, store: disk);
      var told = 0;
      outbox.addListener(() => told++);
      final adding = outbox.add('o1', 'create');
      await settle();
      expect(told, 1, reason: 'the check draws from the queue: it is told now, not a disk write later');
      expect(outbox.pendingOps.single['kind'], 'create');
      expect(hub.requests.where((r) => r.startsWith('POST')), isEmpty, reason: 'written down first, then sent');
      disk.gate.complete();
      await adding;
      await outbox.flush();
      expect(outbox.pending, 0);
      expect(hub.requests.where((r) => r.startsWith('POST')), hasLength(1));
      outbox.dispose();
      api.dispose();
    });

    test('a write that went well says nothing more; one the disk refused is said when it is known', () async {
      final (hub, api, settings) = await bench();
      hub.down = true; // nothing is sent: only the queue speaks
      final disk = BadDisk();
      final outbox = Outbox(api, settings, store: disk);
      var told = 0;
      outbox.addListener(() => told++);
      await outbox.add('o1', 'create');
      await settle();
      expect((told, outbox.diskTrouble), (1, null), reason: 'one tap, one word to the screens');
      disk.broken = true;
      await outbox.add('o1', 'fire');
      await settle();
      expect(outbox.diskTrouble, isNotNull);
      expect(told, 3, reason: 'the tap, then the trouble the status icon shows');
      disk.broken = false;
      await outbox.add('o1', 'fire');
      await settle();
      expect(outbox.diskTrouble, isNull);
      expect(told, 5, reason: 'the tap, then the trouble gone');
      outbox.dispose();
      api.dispose();
    });

    test('a queue let go of while a tap is being written tells nobody', () async {
      final (_, api, settings) = await bench();
      final disk = SlowDisk();
      final outbox = Outbox(api, settings, store: disk);
      unawaited(outbox.add('o1', 'create'));
      outbox.dispose(); // (a listener told after this would throw: a disposed notifier takes no call)
      await settle();
      disk.gate.complete();
      await settle();
      api.dispose();
    });

    test('nobody is told inside the call that queues a tap, only once it has handed back', () async {
      // A check that is closing queues what was said of it while its widgets are being taken down: a
      // screen told to draw at that moment is an error of the program.
      final (hub, api, settings) = await bench();
      hub.down = true;
      final outbox = Outbox(api, settings, store: MemoryStore());
      var inside = false;
      var told = 0;
      var toldInside = 0;
      outbox.addListener(() {
        told++;
        if (inside) toldInside++;
      });
      inside = true;
      final adding = outbox.add('o1', 'create');
      inside = false;
      await adding;
      await settle();
      expect((told, toldInside), (1, 0));
      outbox.dispose();
      api.dispose();
    });

    testWidgets('a dish is on the check in the frame after its tap, with the disk still writing', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(table('o1', {}));
      final disk = SlowDisk();
      final outbox = Outbox(t.api, t.settings, store: disk);
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      if (find.byKey(const ValueKey(eggRoll)).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('s:dinner/apps')));
        await tester.pumpAndSettle();
      }
      final onCheck = find.descendant(of: find.byKey(const ValueKey('check-list')), matching: find.text('Egg roll'));
      expect(onCheck, findsNothing);
      await tester.tap(find.byKey(const ValueKey(eggRoll)));
      await tester.pump();
      expect(outbox.pendingOps.where((op) => op['kind'] == 'add_line'), hasLength(1));
      expect(disk.items, isEmpty, reason: 'the disk has not taken it yet');
      expect(onCheck, findsOneWidget, reason: 'and the check shows it');
      disk.gate.complete();
      await tester.pumpAndSettle();
      await stop(tester);
      outbox.dispose();
    });
  });

  group('what is under an open check is not drawn again at every tap', () {
    /// Whether [screen] has been told to build again and has not yet.
    bool dirty(WidgetTester tester, Type screen) => tester.element(find.byType(screen, skipOffstage: false)).dirty;

    Future<void> cover(WidgetTester tester) async {
      unawaited(
        Navigator.of(tester.element(find.byType(OrdersScreen)))
            .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('a check')))),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the list of checks: drawn for a tap while it is in front, left alone under a check', (tester) async {
      final t = await pumpOrders(tester, [table('o1', {})]);
      await t.outbox.add('o1', 'fire');
      expect(dirty(tester, OrdersScreen), isTrue, reason: 'in front: what is waiting to be sent is its to show');
      await tester.pumpAndSettle();
      await cover(tester);
      await t.outbox.add('o1', 'fire');
      expect(dirty(tester, OrdersScreen), isFalse, reason: 'nobody sees it: every dish rung in built it again');
      await tester.pumpAndSettle();
      // back in front, it is drawn as things stand now
      Navigator.of(tester.element(find.text('a check'))).pop();
      await tester.pump();
      expect(dirty(tester, OrdersScreen) || tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('a check'), findsNothing);
      await t.outbox.add('o1', 'fire');
      expect(dirty(tester, OrdersScreen), isTrue, reason: 'in front again');
      await tester.pumpAndSettle();
      await stop(tester);
    });

    testWidgets('the floor map: the same', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(table('o1', {}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrdersScreen(
            api: t.api,
            outbox: t.outbox,
            settings: t.settings,
            session: t.session,
            camera: NoCamera(),
            photos: t.photos,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FloorView), findsOneWidget);
      await t.outbox.add('o1', 'fire');
      expect(dirty(tester, FloorView), isTrue);
      await tester.pumpAndSettle();
      await cover(tester);
      await t.outbox.add('o1', 'fire');
      expect(dirty(tester, FloorView), isFalse);
      await tester.pumpAndSettle();
      await stop(tester);
    });
  });

  group('the look is built once', () {
    test('asked for again, the same look is the same object: nothing is built, and nothing differs', () {
      expect(identical(PosTheme.light(), PosTheme.light()), isTrue);
      expect(
        identical(
          PosTheme.dark(highContrast: true, palette: 'ocean'),
          PosTheme.dark(highContrast: true, palette: 'ocean'),
        ),
        isTrue,
      );
      expect(
        identical(PosTheme.light(palette: 'no such palette'), PosTheme.light()),
        isTrue,
        reason: 'a palette nobody knows is the first one: no look is kept under a made-up name',
      );
      // and each look is still its own
      expect(PosTheme.light().brightness, Brightness.light);
      expect(PosTheme.dark().brightness, Brightness.dark);
      expect(identical(PosTheme.light(), PosTheme.light(highContrast: true)), isFalse);
      expect(PosTheme.light(palette: 'ocean').colorScheme.primary, isNot(PosTheme.light().colorScheme.primary));
      expect(
        PosTheme.dark(highContrast: true).colorScheme.outline,
        isNot(PosTheme.dark().colorScheme.outline),
        reason: 'high contrast darkens the outlines',
      );
    });

    test('a look is kept for the system it was built for', () {
      final here = PosTheme.light();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final there = PosTheme.light();
      expect(there.platform, TargetPlatform.iOS);
      expect(identical(here, there), isFalse);
      debugDefaultTargetPlatformOverride = null;
      expect(identical(PosTheme.light(), here), isTrue);
    });

    test('a developer who changes the look sees it: the looks kept are let go of when the code is loaded again', () {
      final before = PosTheme.light();
      PosTheme.forget();
      expect(identical(PosTheme.light(), before), isFalse);
    });

    testWidgets('the app lets go of the looks kept when a developer loads its code again', (tester) async {
      final t = await terminal(tester);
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
      final before = PosTheme.light();
      unawaited(tester.binding.reassembleApplication()); // what a hot reload does
      await tester.pumpAndSettle();
      expect(identical(PosTheme.light(), before), isFalse);
      await stop(tester);
    });

    testWidgets('an app built again with the look it has starts no animation', (tester) async {
      // Somebody signing in, out or locking builds the app again (main.dart listens to the session): a new
      // theme each time was 200 ms of every widget under it animating to a look that was the same.
      final session = ValueNotifier(0);
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: session,
          builder: (context, _) => MaterialApp(
            theme: PosTheme.light(),
            darkTheme: PosTheme.dark(),
            home: Scaffold(
              body: Column(
                children: [
                  FilledButton(onPressed: () {}, child: const Text('Send')),
                  Switch(value: true, onChanged: (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      session.value++;
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'an animation would ask for the next frame');
    });
  });

  // On bad Wi-Fi the first tap on a dish with choices stood there for up to two seconds with nothing to see, and
  // whoever tapped again had the dish twice. The device has had every dish of the menu all along.
  group('a dish the hub takes its time over comes from this device', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('pos_dishes'));
    tearDown(() => folder.deleteSync(recursive: true));

    late LiveHub live;
    late ReadCache cache;
    late PosApi api;
    Completer<void>? gate;
    late bool gone;

    /// What the hub is asked for a dish waits from now on, until [answer].
    void hold() => gate = Completer<void>();
    void answer() {
      gate?.complete();
      gate = null;
    }

    /// A dish as a hub gives it, called [name].
    Map<String, dynamic> dish(String name) => {...fixture('item_gtc'), 'name': name};

    /// A terminal that shows the menu of revision 3 and has its dishes saved, as they were [saved]; the hub calls the
    /// dish "The hub's" since. A call is out for a minute before it is given up: one that was would hand over the
    /// saved dish too, and is not what these are about. With [saved] null it has the dish from being opened once, and
    /// has read no menu yet.
    Future<void> device({int? saved = 3}) async {
      final (hub, _, settings) = await bench();
      hub
        ..revision = 3
        ..items['GTC'] = dish("The hub's");
      live = LiveHub(hub);
      gone = false;
      cache = await ReadCache.open(folder);
      const name = 'item:GTC|dinner:87:en';
      final own = jsonEncode(dish("The device's"));
      saved == null ? cache.keepText(name, own) : await cache.saveItems({name: own}, revision: saved);
      api = PosApi(
        settings,
        client: MockClient.streaming((request, body) async {
          if (request.url.path.startsWith('/menu/items/')) {
            await gate?.future;
            if (gone) return http.StreamedResponse(Stream.value(utf8.encode('{"detail":"Not Found"}')), 404);
          }
          return live.handle(request, body);
        }),
        cache: cache,
        timeout: const Duration(minutes: 1),
      );
      if (saved != null) await api.menus();
      addTearDown(() async {
        answer();
        await settle();
        await cache.settled();
        live.close();
        api.dispose();
      });
    }

    Future<ItemDetail> tapped() => api.item('GTC', entryId: 'dinner:87');

    /// A dish [asked] for is not here before the hub has answered, and then as the hub has it.
    Future<void> waitsForTheHub(Future<ItemDetail> Function() asked) async {
      hold();
      ItemDetail? got;
      unawaited(asked().then((detail) => got = detail));
      await Future<void>.delayed(PosTransport.tapPatience * 2);
      expect(got, isNull);
      answer();
      await settle();
      expect(got!.name, "The hub's");
    }

    test('a moment after the tap, though the hub has said nothing yet', () async {
      await device();
      hold();
      expect((await tapped()).name, "The device's");
    });

    test('and what the hub says then is what the device has from then on', () async {
      await device();
      hold();
      await tapped();
      answer();
      await settle();
      expect((await cache.get('item:GTC|dinner:87:en'))!['name'], "The hub's");
      hold();
      expect((await tapped()).name, "The hub's");
    });

    test('and a hub that turns the dish down then is nobody\'s trouble: the line is what it will turn down', () async {
      await device();
      hold();
      expect((await tapped()).name, "The device's");
      gone = true;
      answer();
      await settle();
    });

    test('a hub that answers in time is the one heard', () async {
      await device();
      expect((await tapped()).name, "The hub's");
      gone = true;
      await expectLater(tapped(), throwsA(isA<ApiException>().having((err) => err.status, 'status', 404)));
    });

    test('dishes saved of another menu are not this one: the hub is waited for', () async {
      await device(saved: 2);
      await waitsForTheHub(tapped);
    });

    test('and where no menu was read yet nobody can tell of which one a saved dish is', () async {
      await device(saved: null);
      await waitsForTheHub(tapped);
    });

    test('and so it is for a dish this device never saved', () async {
      await device();
      await waitsForTheHub(() => api.item('GTC', entryId: 'lunch:12'));
    });

    test('a saved copy this app can make nothing of is no copy', () async {
      await device();
      cache.keepText('item:GTC|dinner:87:en', '{"item": 7}');
      await waitsForTheHub(tapped);
    });

    // Kept as if the hub had said it, the device's own copy was what every tap had until the menu changed again: a
    // choice sold out since the menu was saved was offered all evening.
    test('one that the hub failed on is asked for again at the next tap', () async {
      await device();
      live.hub.failsOn.add('/menu/items/GTC');
      expect((await tapped()).name, "The device's");
      live.hub.failsOn.clear();
      expect((await tapped()).name, "The hub's");
      hold();
      expect((await tapped()).name, "The hub's", reason: 'and that one is kept');
    });

    test('one whose answer was lost on its way is asked for again at once', () async {
      await device();
      api.live.start();
      await api.health();
      await settle();
      live.hello(heartbeat: 600);
      await settle();
      expect(api.live.isLive, isTrue);
      live.cut.add('/menu/items/GTC');
      expect((await tapped()).name, "The hub's");
      expect(live.cut, isEmpty, reason: 'it was lost, and nobody saw it');
    });
  });

  // (what every tap that asks first goes through: a dish, a comp, a void, the bag, the bill's printer)
  group('a tap is answered by whoever is there first', () {
    /// What is heard, and how often the device was asked, where the hub takes [hub] ms and the device [device].
    (Object?, int) heard({required int hub, int device = 0, String? saved = 'device', bool lost = false}) =>
        fakeAsync((async) {
          var asked = 0;
          Object? got;
          PosTransport.soonest<String>(
            Future.delayed(Duration(milliseconds: hub), () => lost ? throw ApiException(hubAway) : 'hub'),
            () {
              asked++;
              return Future.delayed(Duration(milliseconds: device), () => saved);
            },
          ).then<void>((value) => got = value, onError: (Object err) => got = err.runtimeType);
          async.elapse(const Duration(seconds: 3));
          expect(async.pendingTimers, isEmpty);
          return (got, asked);
        });

    test('the hub, where it takes no longer than a tap waits, and the device is not read for it', () {
      expect(heard(hub: 140), ('hub', 0));
      expect(heard(hub: 140, lost: true), (ApiException, 0));
    });

    test('the device after that, whatever becomes of the call then', () {
      expect(heard(hub: 1900), ('device', 1));
      expect(heard(hub: 1900, lost: true), ('device', 1));
    });

    test('the hub, where it answers while the device is still being read, or the device has nothing', () {
      expect(heard(hub: 200, device: 100), ('hub', 1));
      expect(heard(hub: 200, device: 100, lost: true), (ApiException, 1));
      expect(heard(hub: 1900, saved: null), ('hub', 1));
      expect(heard(hub: 1900, saved: null, lost: true), (ApiException, 1));
    });
  });

  group('a fresh answer is shown before it is saved', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('pos_taps'));
    tearDown(() => folder.deleteSync(recursive: true));

    Future<(Hub, PosApi, ReadCache)> reading() async {
      final (hub, _, settings) = await bench();
      final cache = await ReadCache.open(folder);
      return (hub, PosApi(settings, client: MockClient(hub.handle), cache: cache), cache);
    }

    test('a read hands its answer over while the disk is still writing the copy', () async {
      final (_, api, cache) = await reading();
      final quotes = await api.quotes();
      final file = File('${folder.path}/${ReadCache.fileName('quotes')}');
      // (a file is written by the system, which answers no sooner than this test next gives way to it)
      expect(file.existsSync(), isFalse, reason: 'the screen waited for two flushed files before it drew');
      // on its way, it is as good as saved: whoever asks for the copy gets it, and when it came
      expect((cache.has('quotes'), cache.readAt('quotes') != null), (true, true));
      expect(cache.names('quo'), ['quotes']);
      expect(Quotes.fromJson((await cache.get('quotes'))!).minutes, quotes.minutes);
      expect(file.existsSync(), isFalse, reason: 'read back from memory: no waiting for a file either');
      await cache.settled();
      expect(file.existsSync(), isTrue);
      expect((cache.has('quotes'), cache.readAt('quotes') != null), (true, true));
      expect(cache.names('quo'), ['quotes']);
      expect(Quotes.fromJson((await cache.get('quotes'))!).minutes, quotes.minutes);
      api.dispose();
    });

    test('the copy is there for a hub that goes away the moment after it answered', () async {
      final (hub, api, cache) = await reading();
      final before = await api.quotes();
      hub.down = true;
      // the saved copy is asked for at once, before the disk has it: it is read back from memory
      expect((await api.quotes()).minutes, before.minutes);
      await cache.settled();
      api.dispose();
    });

    test('two saves of one answer are kept in the order they came', () async {
      final cache = await ReadCache.open(folder);
      // The first is long to write and the others short: written side by side, the first would land last.
      cache
        ..keepText('floor', jsonEncode({'n': 1, 'padding': 'x' * (4 * 1024 * 1024)}))
        ..keepText('floor', '{"n": 2}')
        ..keepText('floor', '{"n": 3}');
      expect((await cache.get('floor'))!['n'], 3, reason: 'read back while they are written: the last one said');
      await cache.settled();
      // (the answer and the index, and no file still being written beside them)
      while (folder.listSync().length > 2) {
        await Future<void>.delayed(Duration.zero);
      }
      final again = await ReadCache.open(folder);
      expect(again.has('floor'), isTrue);
      expect((await again.get('floor'))!['n'], 3);
    });

    test('while an older save is being written, the newer answer is the one read back', () async {
      final cache = await ReadCache.open(folder);
      cache
        ..keepText('floor', jsonEncode({'n': 1, 'padding': 'x' * (1024 * 1024)}))
        ..keepText('floor', jsonEncode({'n': 2, 'padding': 'x' * (1024 * 1024)}));
      var written = false;
      unawaited(cache.settled().then((_) => written = true));
      final read = <Object?>{};
      while (!written) {
        read.add((await cache.get('floor'))!['n']);
        await Future<void>.delayed(Duration.zero);
      }
      expect(read, {2}, reason: 'the first one landing on the disk is no reason to read it back');
      expect((await cache.get('floor'))!['n'], 2);
    });

    test(
      'a save that fails in a way nobody wrote for is kept for whoever looks, and is not in the way of the next',
      () async {
        // (The time is asked for as each answer is handed over, and again once a file is written: that third
        // asking fails here, as nothing in a save is expected to.)
        var asked = 0;
        final cache = await ReadCache.open(
          folder,
          now: () => ++asked == 3 ? throw StateError('no clock') : DateTime(2026, 12, 24, 12),
        );
        Mishaps.shared.clear();
        addTearDown(Mishaps.shared.clear);
        cache
          ..keepText('floor', '{"n": 1}')
          ..keepText('floor', '{"n": 2}');
        await cache.settled();
        expect(Mishaps.shared.kept.map((mishap) => mishap.where), ['saving what a hub answered']);
        // One save that failed used to be answered to every save behind it (the index's own chain once did
        // that): the copy was never kept again until the app was started anew.
        expect((await cache.get('floor'))!['n'], 2, reason: 'the save behind it was written all the same');
        expect((await (await ReadCache.open(folder)).get('floor'))!['n'], 2);
      },
    );

    test('a disk that refuses the copy costs the copy, and says so; the read stands', () async {
      final (_, api, cache) = await reading();
      folder.deleteSync(recursive: true);
      File(folder.path).writeAsStringSync('a file where the folder was'); // nothing can be written under it
      addTearDown(() {
        File(folder.path).deleteSync();
        folder.createSync(); // for the group's own tidying up
      });
      expect((await api.quotes()).minutes, isNotEmpty);
      expect(cache.has('quotes'), isTrue, reason: 'still on its way');
      await cache.settled();
      expect(cache.trouble, isNotNull);
      expect(cache.has('quotes'), isFalse);
      expect(await cache.get('quotes'), isNull);
      api.dispose();
    });
  });

  group('what a screen already holds is not asked of the hub before a tap is answered', () {
    /// Every call a terminal of this group made, as it left: before the hub answered it, or kept it.
    final calls = <String>[];
    setUp(calls.clear);

    /// A terminal whose hub keeps its answer to some calls ([slow]) from `hold()` until `answer()`.
    /// Not [named]: a hub older than the names it gives its answers, so nothing it said is held by the
    /// transport and a screen has only what it read itself.
    Future<(Terminal, void Function() hold, void Function() answer)> terminalAt(
      WidgetTester tester,
      bool Function(Uri url) slow, {
      bool named = true,
    }) async {
      final (hub, _, settings) = await bench();
      Completer<void>? gate;
      final api = PosApi(
        settings,
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          if (slow(request.url)) await gate?.future;
          final answer = await hub.handle(request);
          if (named) return answer;
          return http.Response.bytes(answer.bodyBytes, answer.statusCode, headers: {...answer.headers}..remove('etag'));
        }),
      );
      final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
      final outbox = Outbox(api, settings, store: MemoryStore());
      final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(api.dispose);
      return (
        Terminal(hub, api, outbox, photos, session, settings),
        () => gate = Completer<void>(),
        () {
          gate?.complete();
          gate = null;
        },
      );
    }

    int asked(String call) => calls.where((r) => r == call).length;

    testWidgets('To go opens at the tap with the quote times read last, and the hub is asked for the next one', (
      tester,
    ) async {
      final (t, hold, answer) = await terminalAt(tester, (url) => url.path == '/settings/quotes');
      await tester.pumpWidget(
        MaterialApp(
          home: OrdersScreen(
            api: t.api,
            outbox: t.outbox,
            settings: t.settings,
            session: t.session,
            camera: NoCamera(),
            photos: t.photos,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(t.api.quotesHeld, isNotNull, reason: 'the home screen read them for the rush on its button');
      // one check opened and closed: the courses and the seats are held from here on, as a check opens with
      t.hub.orders.add(table('o1', {}));
      hold();
      calls.clear();
      await tester.tap(find.byKey(const ValueKey('to-go')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(OrderScreen), findsOneWidget, reason: 'it waited for the hub to say the quote times again');
      answer();
      await tester.pumpAndSettle();
      expect(asked('GET /settings/quotes'), 1, reason: 'by the order as it opens, for what a big order adds: once');
      await stop(tester);
    });

    testWidgets('To go opens at the tap on a hub that names no answers: the home screen holds what it read', (
      tester,
    ) async {
      final (t, hold, answer) = await terminalAt(tester, (url) => url.path == '/settings/quotes', named: false);
      await pumpOrdersOn(tester, t);
      expect(t.api.quotesHeld, isNull, reason: 'nothing this hub said has a name to be held under');
      hold();
      await tester.tap(find.byKey(const ValueKey('to-go')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(OrderScreen), findsOneWidget);
      answer();
      await tester.pumpAndSettle();
      await stop(tester);
    });

    testWidgets('Pay & send opens at the tap with the quote times the check read as it opened', (tester) async {
      final (t, hold, answer) = await terminalAt(tester, (url) => url.path == '/settings/quotes');
      t.hub.orders.add(takeout('o1'));
      t.hub.check = owing;
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', staffName: 'Amy'),
        ),
      );
      await tester.pumpAndSettle();
      expect(t.api.quotesHeld, isNotNull, reason: 'a to-go check reads them as it opens');
      hold();
      calls.clear();
      await tester.tap(find.widgetWithText(TextButton, 'Pay & send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('pay-send')), findsOneWidget, reason: 'the hub was asked first, every time');
      expect(find.byKey(const ValueKey('pay:later')), findsNothing, reason: 'a counter order is paid now');
      expect(asked('GET /settings/quotes'), 1, reason: 'asked meanwhile, for the next one');
      answer();
      await tester.pumpAndSettle();
      await stop(tester);
    });

    for (final named in [true, false]) {
      testWidgets(
        'Pay & send offers what the quote times ${named ? 'held' : 'the check read'} allow: a phone order may pay at pickup',
        (tester) async {
          final (t, hold, answer) = await terminalAt(tester, (url) => url.path == '/settings/quotes', named: named);
          t.hub.orders.add(takeout('o1', channel: 'phone'));
          t.hub.check = owing;
          await tester.pumpWidget(
            MaterialApp(
              home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', staffName: 'Amy'),
            ),
          );
          await tester.pumpAndSettle();
          expect(t.api.quotesHeld, named ? isNotNull : isNull);
          hold();
          await tester.tap(find.widgetWithText(TextButton, 'Pay & send'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.byKey(const ValueKey('pay-send')), findsOneWidget);
          expect(find.byKey(const ValueKey('pay:later')), findsOneWidget);
          answer();
          await tester.pumpAndSettle();
          await stop(tester);
        },
      );
    }

    testWidgets('Pay & send with nothing read yet asks the hub first, as before', (tester) async {
      final (t, hold, answer) = await terminalAt(tester, (url) => url.path == '/settings/quotes');
      t.hub.orders.add(takeout('o1'));
      t.hub.check = owing;
      hold(); // from the start: the check never got its quote times
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', staffName: 'Amy'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(t.api.quotesHeld, isNull);
      await tester.tap(find.widgetWithText(TextButton, 'Pay & send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('pay-send')), findsNothing);
      answer();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pay-send')), findsOneWidget);
      await stop(tester);
    });

    test(
      'the discount rules a hub says are unchanged are the ones already read: nothing is read through again',
      () async {
        final (hub, api, _) = await bench();
        final first = await api.pricingRules();
        expect(identical(await api.pricingRules(), first), isTrue);
        expect(hub.unchanged, 1);
        api.dispose();
      },
    );

    testWidgets('Discount asks for its rules and the guest\'s points together, not one after the other', (
      tester,
    ) async {
      final (t, hold, answer) = await terminalAt(
        tester,
        (url) => url.path == '/pricing/rules' || url.path.endsWith('/points'),
      );
      t.hub.orders.add(table('o1', {'L1': line('Egg Roll')}));
      await tester.pumpWidget(
        MaterialApp(
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      hold();
      calls.clear();
      await tester.tap(find.widgetWithText(TextButton, 'Discount'));
      await tester.pump();
      await tester.pump();
      expect(
        (asked('GET /pricing/rules'), asked('GET /orders/o1/points')),
        (1, 1),
        reason: 'the second was asked only once the first had answered',
      );
      answer();
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget, reason: 'the sheet, with both answers');
      await stop(tester);
    });
  });

  group('a picture in a small tile is decoded small', () {
    testWidgets('at twice the tile\'s width, in the dots of the screen it is on', (tester) async {
      addTearDown(tester.view.reset);
      Future<int> at(double dots, double side) async {
        tester.view.devicePixelRatio = dots;
        late int width;
        await tester.pumpWidget(
          Builder(
            builder: (context) {
              width = tileDecodeWidth(context, side);
              return const SizedBox();
            },
          ),
        );
        return width;
      }

      expect(await at(1, 132), 264);
      expect(await at(2, 132), 528);
      expect(await at(3, 44), 264);
      expect(await at(1.5, 44.5), 134, reason: 'a part of a dot is a whole one');
    });
  });

  group('a big answer is read off the thread the screen is drawn on', () {
    /// The hub's guest list with [count] guests, as it comes.
    String guests(int count) => jsonEncode({
      'guests': [
        for (var i = 0; i < count; i++)
          {
            'phone': '781555${i.toString().padLeft(4, '0')}',
            'name': 'Guest $i',
            'visits': 1 + i % 7,
            'spent': '${20 + i % 90}.00',
            'last': '2026-12-0${1 + i % 9}',
          },
      ],
      'totals': {'guests': count},
      'days': 365,
    });

    Future<PosApi> answering(String body) async {
      final (_, _, settings) = await bench();
      final api = PosApi(
        settings,
        client: MockClient(
          (_) async => http.Response(body, 200, headers: {'content-type': 'application/json; charset=utf-8'}),
        ),
      );
      addTearDown(api.dispose);
      return api;
    }

    test('a year of guests is read by a worker, and comes back whole', () async {
      final body = guests(6000);
      expect(body.length, greaterThan(PosTransport.bigAnswer));
      final report = await (await answering(body)).guestsReport('token');
      expect(report.guests, hasLength(6000));
      expect(
        (report.guests.last.name, report.guests.last.phone, report.guests.last.spent),
        ('Guest 5999', '7815555999', '${20 + 5999 % 90}.00'),
      );
    });

    test('a worker is started for a big answer only: a small one is read at once', () async {
      var workers = 0;
      Future<R> counted<M, R>(FutureOr<R> Function(M message) callback, M message, {String? debugLabel}) async {
        workers++;
        return callback(message);
      }

      final small = await answering(guests(12))
        ..offThread = counted;
      expect((await small.guestsReport('token')).guests, hasLength(12));
      expect(workers, 0, reason: 'starting a worker costs more than a small answer does');
      final big = await answering(guests(6000))
        ..offThread = counted;
      expect((await big.guestsReport('token')).guests, hasLength(6000));
      expect(workers, 1);
    });

    test('a big answer that is not the guest list is a failed call, not an error of the program', () async {
      final junk = '[${'1,' * PosTransport.bigAnswer}1]';
      await expectLater(
        (await answering(junk)).guestsReport('token'),
        throwsA(isA<ApiException>().having((e) => e.message, 'what is said', hubUnreadable)),
      );
      final cut = guests(6000).substring(0, PosTransport.bigAnswer + 10);
      await expectLater(
        (await answering(cut)).guestsReport('token'),
        throwsA(isA<ApiException>().having((e) => e.message, 'what is said', hubUnreadable)),
      );
      await expectLater(
        (await answering('{"guests": 7')).guestsReport('token'),
        throwsA(isA<ApiException>().having((e) => e.message, 'what is said', hubUnreadable)),
        reason: 'a small one just the same',
      );
    });
  });
}
