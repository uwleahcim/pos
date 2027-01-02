import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Size;
import 'package:pos_app/api.dart';
import 'package:pos_app/cache.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';

/// What a device keeps of the hub's answers ([ReadCache]), in memory: a real one keeps files, and what waits for a
/// file hangs in a widget test.
class Copies implements ReadCache {
  final _texts = <String, String>{};
  final _at = <String, DateTime>{};
  final _dishes = <String, int>{};

  /// The names of the copies that were handed out, since a test last emptied it.
  final given = <String>{};

  Map<String, dynamic>? _read(String name) => switch (_texts[name]) {
    final text? => jsonDecode(text) as Map<String, dynamic>,
    null => null,
  };

  @override
  Map<String, dynamic>? peek(String name) => ReadCache.inMemory.contains(name) ? _read(name) : null;

  @override
  Future<Map<String, dynamic>?> get(String name) async {
    if (has(name)) given.add(name);
    return _read(name);
  }

  @override
  Future<void> put(String name, Map<String, dynamic> json) async => keepText(name, jsonEncode(json));

  @override
  Future<void> putText(String name, String text) async => keepText(name, text);

  @override
  void keepText(String name, String text) {
    _texts[name] = text;
    _at[name] = DateTime.now();
  }

  @override
  Future<void> touch(String name) async => _at[name] = DateTime.now();

  @override
  bool has(String name) => _texts.containsKey(name);

  @override
  DateTime? readAt(String name) => _at[name];

  @override
  Iterable<String> names(String prefix) => _texts.keys.where((name) => name.startsWith(prefix));

  @override
  bool get hasMenu => names('menu:').isNotEmpty;

  @override
  DateTime? get menuAt => hasMenu ? _at[names('menu:').first] : null;

  @override
  int? itemsRevision({String channel = 'pos', String locale = 'en'}) => _dishes['$channel:$locale'];

  @override
  Future<bool> saveItems(
    Map<String, String> encoded, {
    required int revision,
    String channel = 'pos',
    String locale = 'en',
  }) async {
    encoded.forEach(keepText);
    _dishes['$channel:$locale'] = revision;
    return true;
  }

  @override
  String? get trouble => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A device as it stands in the restaurant: it has its copies of what it read earlier, and the hub's feed is open. In
/// other tests a terminal has neither ([terminal]).
class AtWork {
  AtWork._(this.t, this.live, this.copies);

  final Terminal t;
  final LiveHub live;
  final Copies copies;
  int _greeted = 0;

  /// One that has read all it keeps a copy of from a hub filled by [fill]. With [ready], what it was told before its
  /// first call (the key of its own that a hub of enrolled screens asks for).
  static Future<AtWork> of(
    WidgetTester tester, {
    void Function(Hub hub)? fill,
    void Function(Terminal t)? ready,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final settings = Settings(
      device: 't1',
      endpoints: const ['http://hub:8000'],
      prefs: await SharedPreferences.getInstance(),
    );
    final hub = Hub(), live = LiveHub(hub), copies = Copies(), client = live.client;
    fill?.call(hub);
    final api = PosApi(settings, client: client, encrypted: (_) => client, cache: copies)..offThread = atOnce;
    final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
    final t = Terminal(
      hub,
      api,
      Outbox(api, settings, store: MemoryStore()),
      PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore()),
      session,
      settings,
    );
    ready?.call(t);
    await api.health();
    for (final read in _everyCopy) {
      try {
        await read(api);
      } on ApiException {
        // (a hub that has none of it)
      }
    }
    tester.view
      ..physicalSize = const Size(1180, 820)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api.live.start();
    final device = AtWork._(t, live, copies);
    await device.goBy(tester, const Duration(seconds: 1));
    return device;
  }

  /// Every reading a device keeps a copy of, but for the dishes one by one.
  static const _everyCopy = <Future<Object?> Function(PosApi api)>[
    _allergens, _bag, _book, _clock, _contests, _coursing, _fees, _floor, _menu, _notes, _pins, _quotes, _seats, //
    _staff, _voids, _waiting,
  ];

  /// Time goes by, and the hub's feed with it: its hello to a feed that was opened, and its heartbeats.
  Future<void> goBy(WidgetTester tester, Duration time) async {
    for (var spent = Duration.zero; spent < time; spent += const Duration(milliseconds: 500)) {
      await tester.pump(const Duration(milliseconds: 500));
      if (live.down) continue;
      if (live.opened != _greeted) {
        _greeted = live.opened;
        live.hello();
      } else {
        live.beat();
      }
      await tester.pump();
    }
  }

  /// The hub is gone, and the device knows it.
  Future<void> lose(WidgetTester tester) async {
    live
      ..down = true
      ..drop();
    await goBy(tester, const Duration(seconds: 3));
    expect(t.api.connection.value.isOnline, isFalse);
  }

  /// The hub is back, and the device has found it. What it was asked since is handed back.
  Future<List<String>> find(WidgetTester tester, {Duration after = const Duration(seconds: 18)}) async {
    final asked = t.hub.requests.length;
    live.down = false;
    await goBy(tester, after);
    expect(t.api.connection.value.isOnline, isTrue);
    return t.hub.requests.sublist(asked);
  }

  /// The test is over: nothing of the device is left that waits for a time.
  Future<void> off(WidgetTester tester) async {
    await stop(tester);
    t.api.dispose();
    live.close();
    await tester.pump(const Duration(seconds: 20));
  }
}

Future<Object?> _allergens(PosApi api) => api.allergens();
Future<Object?> _bag(PosApi api) => api.bagQuestion();
Future<Object?> _clock(PosApi api) => api.clockSetting();
Future<Object?> _contests(PosApi api) => api.contestList();
Future<Object?> _coursing(PosApi api) => api.coursing();
Future<Object?> _fees(PosApi api) => api.deliveryFees();
Future<Object?> _floor(PosApi api) => api.floor();
Future<Object?> _menu(PosApi api) => api.menus();
Future<Object?> _notes(PosApi api) => api.kitchenNotes();
Future<Object?> _pins(PosApi api) => api.pinAutoSetting();
Future<Object?> _quotes(PosApi api) => api.quotes();
Future<Object?> _book(PosApi api) => api.reservations();
Future<Object?> _seats(PosApi api) => api.seatsSetting();
Future<Object?> _staff(PosApi api) => api.staff();
Future<Object?> _voids(PosApi api) => api.voidRules();
Future<Object?> _waiting(PosApi api) => api.waitlist();
