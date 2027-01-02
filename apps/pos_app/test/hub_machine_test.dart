import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/hub_machine.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/status_bar.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';

/// How the hub itself is, for a manager (docs/hub-operations.md, "What a manager sees of it in the app"): a dot
/// on the cloud while something wants doing, and what it is in the card behind it.
void main() {
  final now = DateTime(2026, 12, 27, 11, 30);
  int at(int day, int hour, int minute) => DateTime(2026, 12, day, hour, minute).millisecondsSinceEpoch;

  Map<String, dynamic> start(int ms, {int away = 4, String why = 'stopped'}) => {
    'at_ms': ms,
    'away_min': away,
    'why': why,
  };

  List<(String, String, String, bool)> rows(Map<String, dynamic> json) => [
    for (final row in machineRows(HubMachine.fromJson(json), now)) (row.of, row.title, row.words, row.wrong),
  ];

  group('what is said', () {
    test('of a hub that is well: one row, with the last backup and the disk', () {
      final machine = Hub.aMachine(backupMs: at(27, 3, 41));
      expect(rows(machine), [('machine', 'The hub itself', 'Last backup today 3:41 AM, disk 34% full', false)]);
      expect(HubMachine.fromJson(machine).wantsALook, isFalse);
    });

    test('of its copies on another computer: when the last one got there, and that there is none', () {
      String said({int? copies, int? copyMs}) =>
          rows(Hub.aMachine(backupMs: at(27, 3, 41), copies: copies, copyMs: copyMs)).single.$3;
      expect(
        said(copies: 1, copyMs: at(27, 11, 17)),
        'Last backup today 3:41 AM, copied to another computer today 11:17 AM, disk 34% full',
      );
      expect(said(copies: 2, copyMs: at(26, 18, 15)), contains(', copied to another computer yesterday 6:15 PM, '));
      const well = 'Last backup today 3:41 AM, disk 34% full';
      expect(said(copies: 1), well, reason: 'the first one is on its way');
      expect(said(), well, reason: 'a hub older than its copies cannot say');
      // nobody asked for any: that is said, once and quietly, for a disk that dies takes the backups with it
      final none = Hub.aMachine(backupMs: at(27, 3, 41), copies: 0);
      expect(rows(none), [
        (
          'machine',
          'The hub itself',
          '$well\nNo copy is kept on another computer: on the hub, sudo hubctl copies.',
          false,
        ),
      ]);
      expect(HubMachine.fromJson(none).wantsALook, isFalse);
    });

    test('of copies that get nowhere: since when, and what to look at', () {
      final old = Hub.aMachine(trouble: ['copy_old'], backupMs: at(27, 3, 41), copyMs: at(24, 11, 17));
      expect(rows(old), [
        (
          'copy_old',
          'No copy of the hub since Thu, Dec 24, 11:17 AM',
          'One is to go to another computer every hour. Is that computer on and awake? On the hub, sudo hubctl '
              'copies says what is wrong.',
          true,
        ),
        ('machine', 'The hub itself', 'Last backup today 3:41 AM, disk 34% full', false),
      ]);
      expect(HubMachine.fromJson(old).wantsALook, isTrue);
      final never = rows(Hub.aMachine(trouble: ['copy_old'], backupMs: at(27, 3, 41)));
      expect(never.first.$2, 'No copy of the hub has got to another computer');
    });

    test('of one that was started again: when, for how long and why', () {
      String said(Map<String, dynamic> last) =>
          rows(Hub.aMachine(backupMs: at(27, 3, 41), again: [last, start(at(24, 9, 0))])).single.$3.split('\n').last;
      expect(
        said(start(at(26, 21, 14))),
        'Started again by itself yesterday 9:14 PM, after 4 minutes: the hub had stopped.',
      );
      expect(
        said(start(at(27, 6, 5), away: 95, why: 'machine')),
        'Started again by itself today 6:05 AM, after 95 minutes: its machine was started again.',
      );
      expect(said(start(at(27, 6, 5), away: 300, why: 'machine')), contains('after 5 hours:'));
      expect(
        said(start(at(27, 6, 5), away: 1, why: 'mute')),
        endsWith('after 1 minute: the hub ran and did not answer.'),
      );
      expect(said(start(at(27, 6, 5), why: 'trouble')), endsWith('the hub could not reach its database.'));
      expect(said(start(at(27, 6, 5), why: 'of a newer hub')), endsWith('the hub did not answer.'));
    });

    test('of each trouble: what it is, and what to do on the hub', () {
      final machine = Hub.aMachine(
        trouble: ['backup_old', 'backup_unreadable', 'disk_full', 'often'],
        backupMs: at(25, 3, 41),
        disk: 91,
        again: [for (var day = 26; day > 22; day--) start(at(day, 9, 0))],
      );
      final said = rows(machine);
      expect(
        [for (final row in said) (row.$2, row.$4)],
        [
          ('No backup since Fri, Dec 25, 3:41 AM', true),
          ('The last backup tried could not be read back', true),
          ("The hub's disk is 91% full", true),
          ('The hub was started again 4 times in a week', true),
          ('The hub itself', false),
        ],
      );
      for (final row in said.where((row) => row.$4)) {
        expect(row.$3, contains('sudo hubctl '), reason: row.$2);
      }
      expect(HubMachine.fromJson(machine).wantsALook, isTrue);
      final none = rows(Hub.aMachine(trouble: ['no_backup']));
      expect(none.first.$2, 'The hub has no backup');
      expect(none.last.$3, 'Disk 34% full');
      final both = rows(Hub.aMachine(trouble: ['backup_old', 'disk_full'], backupMs: at(25, 3, 41), disk: 91));
      expect([for (final row in both) row.$1], ['backup_old', 'disk_full'], reason: 'it has nothing left to say');
    });

    test('of a computer that sleeps under the hub: once is enough, and one setting ends it', () {
      final night = start(at(27, 6, 5), away: 300, why: 'asleep');
      final wrong = rows(Hub.aMachine(trouble: ['asleep'], backupMs: at(26, 3, 41), again: [night]));
      expect(wrong, [
        (
          'asleep',
          'The computer the hub runs on was asleep',
          'The hub was away with it for 5 hours, until today 6:05 AM. That computer must never sleep. On a Mac, turn '
              'this on in System Settings, Energy: "Prevent automatic sleeping when the display is off". The mark '
              'goes after two days awake.',
          true,
        ),
        ('machine', 'The hub itself', 'Last backup yesterday 3:41 AM, disk 34% full', false),
      ], reason: 'the last row does not say it again');
      // two days on it is no trouble any more, and still what happened last
      final since = rows(
        Hub.aMachine(
          backupMs: at(27, 3, 41),
          again: [start(at(24, 6, 5), away: 300, why: 'asleep')],
        ),
      );
      expect(
        since.single.$3.split('\n').last,
        'Away for 5 hours until Thu, Dec 24, 6:05 AM: the computer it runs on was asleep.',
      );
    });

    test('of starts and of sleeps in one week: each counted by itself', () {
      final both = rows(
        Hub.aMachine(
          trouble: ['often', 'asleep'],
          backupMs: at(27, 3, 41),
          again: [
            for (final day in [27, 26]) start(at(day, 6, 5), away: 300, why: 'asleep'),
            for (final day in [25, 24, 23]) start(at(day, 9, 0)),
          ],
        ),
      );
      expect(
        [for (final row in both) row.$2],
        ['The hub was started again 3 times in a week', 'The computer the hub runs on was asleep', 'The hub itself'],
      );
      expect(
        both[1].$3,
        startsWith('The hub was away with it 2 times this week, the last time for 5 hours, until today '),
      );
      expect(
        both.last.$3,
        contains('Started again by itself Fri, Dec 25, 9:00 AM, after 4 minutes: the hub had stopped.'),
      );
    });

    test('of a hub that makes no backup by itself', () {
      expect(rows(Hub.aMachine(nightly: false)).single.$3, contains('sudo hubctl backup nightly on'));
    });

    test('of a hub nobody watches: that, and nothing it does not know', () {
      final machine = Hub.aMachine(watched: false, disk: null, trouble: ['disk_full']);
      expect(rows(machine), [
        (
          'unwatched',
          'Nothing starts the hub again if it stops',
          'Its watch is off. On the hub, sudo hubctl watch on turns it on.',
          false,
        ),
      ]);
      expect(HubMachine.fromJson(machine).wantsALook, isFalse);
    });

    test('nothing, where there is nothing to say: no hub under it, an older hub, an answer with odd things', () {
      expect(machineRows(null, now), isEmpty);
      expect(rows({'known': false, 'watched': false, 'trouble': <Object>[]}), isEmpty);
      final odd = HubMachine.fromJson({
        'known': true,
        'watched': true,
        'disk_used': 'full',
        'again': [7, null],
        'trouble': [3, 'of a newer hub'],
        'backup_ms': double.nan,
        'copies': 'two',
        'copy_ms': [],
      });
      expect(odd.wantsALook, isFalse, reason: 'a mark whose card says nothing helps nobody');
      expect(machineRows(odd, now).single.words, startsWith('No backup'));
    });
  });

  final cloud = find.byKey(const ValueKey('status'));
  Finder row(String of) => find.byKey(ValueKey('hub-machine:$of'));

  /// The mark on the cloud: whether it is there, and what is written in it (null: a dot).
  (bool, String?) mark(WidgetTester tester) {
    final badge = tester.widget<Badge>(find.descendant(of: cloud, matching: find.byType(Badge)));
    return (badge.isLabelVisible, (badge.label as Text?)?.data);
  }

  Map<String, dynamic> signIn(String name, String role) => {
    'staff_id': 'id-$name',
    'name': name,
    'role': role,
    'token': 'signed-$name',
  };

  /// The home screen with somebody of [role] signed in as the hub signs people in.
  Future<Terminal> home(WidgetTester tester, Map<String, dynamic>? machine, {String role = 'manager'}) async {
    final t = await terminal(tester);
    t.hub.machine = machine;
    t.session.applySignIn(SignedIn.fromJson(signIn('Mike', role)));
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
    return t;
  }

  testWidgets('a manager gets a dot on the cloud, and the card says what it is', (tester) async {
    final machine = Hub.aMachine(trouble: ['disk_full'], disk: 91, backupMs: at(27, 3, 41));
    final t = await home(tester, machine);
    expect(t.hub.machineAsks, ['Bearer signed-Mike']);
    expect(mark(tester), (true, null));
    expect(tester.widget<IconButton>(cloud).tooltip, 'Connected. The hub wants a look');
    final box = tester.getRect(cloud);

    // the card asks again: what it says is as it is now
    t.hub.machine = Hub.aMachine(trouble: ['disk_full'], disk: 93, backupMs: at(27, 3, 41));
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(t.hub.machineAsks, hasLength(2));
    expect(find.descendant(of: row('disk_full'), matching: find.text("The hub's disk is 93% full")), findsOneWidget);
    expect(row('machine'), findsOneWidget);
    expect(find.text('Everything works'), findsNothing);
    expect(find.text('The screens work, and the hub wants a look'), findsOneWidget);

    // somebody made room: the row goes, and the dot with it
    t.hub.machine = Hub.aMachine(disk: 40, backupMs: at(27, 3, 41));
    await t.api.readHubMachine();
    await tester.pumpAndSettle();
    expect(row('disk_full'), findsNothing);
    expect(find.text('Everything works'), findsOneWidget);
    Navigator.of(tester.element(row('machine'))).pop();
    await tester.pumpAndSettle();
    expect(mark(tester), (false, null));
    expect(tester.widget<IconButton>(cloud).tooltip, 'Connected');
    expect(tester.getRect(cloud), box, reason: 'nothing in the bar moved for it');
  });

  testWidgets('nobody else is asked for, and is told nothing', (tester) async {
    final t = await home(tester, Hub.aMachine(trouble: ['disk_full']), role: 'server');
    expect(t.hub.machineAsks, isEmpty);
    expect(mark(tester).$1, isFalse);
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(row('disk_full'), findsNothing);
    expect(row('machine'), findsNothing);
    expect(t.hub.machineAsks, isEmpty);
  });

  testWidgets('the mark goes with the manager, and comes with the next one', (tester) async {
    final t = await home(tester, Hub.aMachine(trouble: ['disk_full']));
    expect(mark(tester).$1, isTrue);
    t.session.applySignIn(
      SignedIn.fromJson(signIn('Amy', 'server')),
    ); // a switch without hands, straight from one to the other
    await tester.pumpAndSettle();
    expect(mark(tester).$1, isFalse);
    t.session.lock();
    t.session.applySignIn(SignedIn.fromJson(signIn('Mike', 'owner')));
    await tester.pumpAndSettle();
    expect(mark(tester).$1, isTrue);
    t.session.lock();
    expect(t.api.hubMachine.value, isNull);
    t.session.applySignIn(SignedIn.fromJson(signIn('Mike', 'owner')));
    await tester.pumpAndSettle();
    expect(t.api.hubMachine.value, isNotNull);
    t.session.signOut();
    expect(t.api.hubMachine.value, isNull);
  });

  testWidgets('it is read again every five minutes, not with every round of the home screen', (tester) async {
    final t = await home(tester, Hub.aMachine());
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(t.hub.machineAsks, hasLength(1));
  });

  testWidgets('a hub older than this shows what it always did', (tester) async {
    final t = await home(tester, null);
    expect(t.hub.machineAsks, hasLength(1));
    expect(mark(tester).$1, isFalse);
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(row('machine'), findsNothing);
    expect(t.hub.machineAsks, hasLength(1), reason: 'it was asked and has no answer');
  });

  testWidgets('what this screen holds goes before it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs);
    final sent = Completer<void>(); // the hub takes its time with what is rung in
    final api = PosApi(
      settings,
      client: MockClient((request) async {
        if (request.url.path == '/hub/machine') {
          return http.Response(jsonEncode(Hub.aMachine(trouble: ['disk_full'])), 200);
        }
        await sent.future;
        final ops = [for (final op in jsonDecode(request.body) as List) (op as Map)['op_id']];
        return http.Response(jsonEncode({'accepted': ops, 'cursor': 1}), 202);
      }),
    )..signedInToken = 'mike';
    final outbox = Outbox(api, settings, store: MemoryStore());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [StatusIcon(api: api, outbox: outbox)],
          ),
        ),
      ),
    );
    await api.readHubMachine();
    await tester.pump();
    expect(mark(tester), (true, null));
    await outbox.add('o1', 'set_note', {'note': 'By the window'});
    await tester.pump(); // on its way: the hub has not answered
    expect(outbox.pending, 1);
    expect(mark(tester), (true, '1'), reason: 'the count, not the dot');
    sent.complete();
    await outbox.flush();
    await tester.pumpAndSettle();
    expect(outbox.pending, 0);
    expect(mark(tester), (true, null), reason: 'and the dot is back when it is sent');
    await tester.pumpWidget(const SizedBox());
    outbox.dispose();
    api.dispose();
  });

  testWidgets('with no hub answering nothing is said of it: how it was is no news of how it is', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs);
    var up = true;
    final api = PosApi(
      settings,
      client: MockClient((request) async {
        if (!up) throw http.ClientException('connection refused', request.url);
        return http.Response(jsonEncode(Hub.aMachine(trouble: ['disk_full'])), 200);
      }),
    )..signedInToken = 'mike';
    final outbox = Outbox(api, settings, store: MemoryStore());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [StatusIcon(api: api, outbox: outbox)],
          ),
        ),
      ),
    );
    await api.readHubMachine();
    await tester.pump();
    expect(mark(tester), (true, null));
    await tester.tap(cloud);
    await tester.pumpAndSettle();
    expect(row('disk_full'), findsOneWidget);
    up = false;
    while (api.connection.value.isOnline) {
      await expectLater(api.health(), throwsA(isA<ApiException>()));
    }
    await tester.pumpAndSettle();
    expect(row('disk_full'), findsNothing);
    expect(row('machine'), findsNothing);
    expect(find.text('The screens work, and the hub wants a look'), findsNothing);
    expect(mark(tester).$1, isFalse);
    up = true;
    await api.health();
    await tester.pumpAndSettle();
    expect(row('disk_full'), findsOneWidget, reason: 'and it is there again with the hub');
    await tester.pumpWidget(const SizedBox());
    outbox.dispose();
    api.dispose();
  });

  testWidgets('on a small phone in large type the rows are whole', (tester) async {
    final t = await home(
      tester,
      Hub.aMachine(
        trouble: ['no_backup', 'backup_unreadable', 'copy_old', 'disk_full', 'often'],
        disk: 91,
        again: [for (var day = 26; day > 23; day--) start(at(day, 9, 0))],
      ),
    );
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    unawaited(showStatusDetails(tester.element(cloud), api: t.api, outbox: t.outbox));
    await tester.pumpAndSettle();
    for (final of in ['no_backup', 'backup_unreadable', 'copy_old', 'disk_full', 'often', 'machine']) {
      await tester.ensureVisible(row(of));
      await tester.pumpAndSettle();
      expect(row(of).hitTestable(), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  group('the reading', () {
    late Completer<http.Response> answer;
    late PosApi api;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      answer = Completer();
      api = PosApi(
        Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: prefs),
        client: MockClient((_) => answer.future),
      );
    });
    tearDown(() => api.dispose());

    http.Response said(int status, [Object? body]) => http.Response(
      jsonEncode(
        body ??
            {
              'detail': {'error': 'not_allowed'},
            },
      ),
      status,
    );

    test('an answer that comes when its manager is gone is dropped', () async {
      api.signedInToken = 'mike';
      final reading = api.readHubMachine();
      api.signedInToken = 'amy';
      answer.complete(said(200, Hub.aMachine(trouble: ['disk_full'])));
      await reading;
      expect(api.hubMachine.value, isNull);
    });

    test('nobody signed in: nothing is asked, so nothing was lost', () async {
      expect(await api.readHubMachine(), isTrue);
      expect(answer.isCompleted, isFalse);
      expect(api.hubMachine.value, isNull);
    });

    test('says whether its answer was lost on the way: it is worth asking for once more', () async {
      api.signedInToken = 'mike';
      final reading = api.readHubMachine();
      answer.future.ignore(); // (it is lost before the stand-in was asked for it)
      answer.completeError(http.ClientException('Connection closed before full header was received'));
      expect(await reading, isFalse);
      for (final status in [403, 404, 409]) {
        answer = Completer()..complete(said(status));
        expect(await api.readHubMachine(), isTrue, reason: 'a hub that said $status would say it again');
      }
    });

    test('a manager who is none any more is told nothing; a hub in trouble leaves it as it was', () async {
      api
        ..signedInToken = 'mike'
        ..hubMachine.value = const HubMachine(known: true, watched: true);
      answer.complete(
        said(503, {
          'detail': {'error': 'no_database'},
        }),
      );
      await api.readHubMachine();
      expect(api.hubMachine.value, isNotNull);
      answer = Completer()..complete(said(403));
      await api.readHubMachine();
      expect(api.hubMachine.value, isNull);
    });
  });
}
