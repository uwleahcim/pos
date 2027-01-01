import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/clock.dart' show clockTime;
import 'package:pos_app/online_orders.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/home_bar.dart';
import 'package:pos_app/screens/location_settings_screen.dart';
import 'package:pos_app/screens/online_orders_screen.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'location_rows.dart';

/// How the online orders are doing, on the screens (docs/online-orders.md, "Under Location"): a manager's
/// screen is alerted when there is one to look at or when none is reaching the POS, the screen Online orders
/// says how they arrive, today's by what became of them and the ones to look at, and opening it is the
/// looking, for every screen.

final _now = DateTime.now();

/// A time today that is surely past: [minutes] before the test started, kept within today.
int ago(int minutes) {
  final at = _now.subtract(Duration(minutes: minutes));
  final midnight = DateTime(_now.year, _now.month, _now.day);
  return (at.isBefore(midnight) ? midnight : at).millisecondsSinceEpoch;
}

/// An order that could not be put on the POS, and nobody has looked yet.
Map<String, dynamic> lost({bool isNew = true}) =>
    Hub.onlineLook('7781', atMs: ago(4), said: 'it could not be put on the POS (KeyError)', isNew: isNew);

/// One that is a check on the POS with something to say of it.
Map<String, dynamic> short({bool isNew = true}) => Hub.onlineLook(
  '7790',
  atMs: ago(2),
  state: 'placed',
  orderId: 'o1',
  said: 'the website charged \$1.00 more than the POS: it is a row on the check',
  isNew: isNew,
);

/// The website does not answer the hub, and nothing else brings the orders.
Map<String, dynamic> silent({bool urgent = true}) => {
  'code': 'not_answering',
  'since_ms': ago(9),
  'reason': 'GloriaFood did not answer',
  'urgent': urgent,
};

Finder key(String name) => find.byKey(ValueKey(name));

/// How many widgets with this key are on the screen.
int shown(String name) => key(name).evaluate().length;

Future<void> tapKey(WidgetTester tester, String name) async {
  await tester.tap(key(name));
  await tester.pumpAndSettle();
}

/// What the online orders' button in a manager's bar says of them when pointed at; null with nothing to say.
/// The mark itself is a number on the button's corner or its colour (docs/nothing-shifts.md).
String? alertWords(WidgetTester tester) => tester.widget<HomePill>(key('home-quick:online')).tooltip;

/// Whether that button is in the colour of trouble: no online order is reaching the POS.
bool inTrouble(WidgetTester tester) => tester.widget<HomePill>(key('home-quick:online')).trouble;

String rowWords(WidgetTester tester, String name) {
  final row = tester.widget<ListTile>(key(name));
  final subtitle = row.subtitle! as Text;
  return subtitle.data ?? subtitle.textSpan!.toPlainText();
}

void main() {
  group('what the hub says of the online orders', () {
    test('how they arrive, today\'s by what became of them, and the ones to look at', () {
      final status = OnlineStatus.fromJson(
        Hub.onlineStatus(
          answeredMs: ago(1),
          pushedMs: ago(3),
          came: 12,
          byPush: 11,
          placed: 10,
          kept: 1,
          failed: 1,
          unread: 1,
          waiting: 2,
          look: [short(), lost(isNew: false)],
        ),
      );
      expect(
        (status.isOn, status.asks, status.takesPushes, status.running, status.writable),
        (true, true, true, true, true),
      );
      expect((status.answeredMs, status.pushedMs), (ago(1), ago(3)));
      expect(
        (status.came, status.byPush, status.byPoll, status.placed, status.kept, status.failed),
        (12, 11, 1, 10, 1, 1),
      );
      expect((status.unread, status.waiting, status.news, status.trouble.length), (1, 2, 1, 0));

      final [onPos, gone] = status.look;
      expect(
        (onPos.name, onPos.stateWords, onPos.onThePos, onPos.orderId, onPos.isNew),
        ('Order 7790', 'On the POS', true, 'o1', true),
      );
      expect(
        (gone.name, gone.stateWords, gone.onThePos, gone.isNew, gone.atMs),
        ('Order 7781', 'NOT ON THE POS', false, false, ago(4)),
      );
      expect(status.alert, 'Online orders: 1 to look at');
      expect(status.summary, '1 to look at · today 12 came, 10 on the POS');
    });

    test('a restaurant with several accounts reads each by itself', () {
      final status = OnlineStatus.fromJson(
        Hub.onlineStatus(
          answeredMs: ago(1),
          came: 4,
          placed: 4,
          accounts: [
            Hub.onlineAccount('main', name: 'China Sky', answeredMs: ago(1), came: 3),
            Hub.onlineAccount('su01', name: 'Sushi site', answeredMs: ago(9), reason: 'GloriaFood refused the key'),
            Hub.onlineAccount('te01', name: 'Testing', test: true, configured: false),
          ],
          look: [
            {...short(), 'store': 'Sushi site'},
            {...lost(), 'store': 'Testing', 'test': true},
            lost(isNew: false),
          ],
          trouble: [
            {...silent(urgent: false), 'account': 'su01', 'store': 'Sushi site', 'test': false},
          ],
        ),
      );
      expect([for (final account in status.severalAccounts) account.called], ['China Sky', 'Sushi site', 'Testing']);
      expect(
        [for (final account in status.accounts) account.words],
        ['answered ${clockTime(ago(1))}', 'GloriaFood refused the key', 'no key'],
      );
      expect([for (final account in status.accounts) account.came], [3, 0, 0]);
      expect([for (final row in status.look) row.from], ['Sushi site', 'Testing (test)', '']);
      final trouble = status.trouble.single;
      expect(trouble.headline, 'GloriaFood does not answer the hub for Sushi site');
      expect(trouble.words, startsWith('The hub\'s asking for Sushi site has had no answer since '));
      expect(trouble.words, endsWith('nothing catches one that gets lost on the way.'));

      // none of its orders reaching the POS: red, and the other accounts are said to be well
      final urgent = OnlineTrouble.fromJson({...silent(), 'account': 'main', 'store': '', 'test': false});
      expect(urgent.headline, 'Online orders of the first account are not reaching the POS');
      expect(urgent.words, endsWith('ring them in by hand. The other accounts are not affected.'));
      // the account for testing holds up no customer
      final trial = OnlineTrouble.fromJson({
        ...silent(urgent: false),
        'account': 'te01',
        'store': 'Testing',
        'test': true,
      });
      expect(trial.words, contains('Testing, the account for testing'));
      expect(trial.words, endsWith('No customer\'s order is held up by it.'));

      // one account: no line each, and the words are the old ones
      final one = OnlineStatus.fromJson(Hub.onlineStatus(accounts: [Hub.onlineAccount('main')], trouble: [silent()]));
      expect(one.severalAccounts, isEmpty);
      expect(one.trouble.single.headline, 'Online orders are not reaching the POS');
      expect(OnlineStatus.fromJson(Hub.onlineStatus()).accounts, isEmpty); // an older hub lists none
    });

    test('an asking out of turn says what each account answered', () {
      final asked = OnlineAsked.fromJson({
        'asked': true,
        'answered': false,
        'reason': 'Sushi site: GloriaFood refused the key',
        'came': 2,
        'accounts': [
          {'id': 'main', 'name': 'China Sky', 'answered': true, 'reason': null, 'came': 2},
          {'id': 'su01', 'name': 'Sushi site', 'answered': false, 'reason': 'GloriaFood refused the key', 'came': 0},
          {'id': 'te01', 'name': 'Testing', 'answered': true, 'reason': null, 'came': 1},
        ],
      });
      expect(asked.wordsFor('main'), 'GloriaFood answered: 2 orders came. The key works.');
      expect(asked.wordsFor('te01'), 'GloriaFood answered: 1 order came. The key works.');
      expect((asked.wordsFor('su01'), asked.answeredFor('su01')), ('GloriaFood refused the key.', false));
      expect((asked.wordsFor('gone'), asked.answeredFor('gone')), (null, null));
      // a hub that asks one account says nothing of each
      expect(OnlineAsked.fromJson(const {'asked': true, 'answered': true}).wordsFor('main'), isNull);
    });

    test('a row says what it is when it has no number of the website\'s', () {
      OnlineLook row(String kind, String state) =>
          OnlineLook.fromJson(Hub.onlineLook('x-1', atMs: 5, kind: kind, state: state));
      expect(
        (row('unreadable', 'failed').name, row('unreadable', 'failed').stateWords),
        ('Something the website sent', 'Could not be read'),
      );
      expect(
        (row('several', 'kept').name, row('several', 'kept').stateWords),
        ('Orders from earlier days', 'Not on the POS'),
      );
      // one that came a day late was kept off the POS on purpose: it does not shout
      expect((row('delivery', 'kept').name, row('delivery', 'kept').stateWords), ('Order x-1', 'Not on the POS'));
      // a check that is said to be on the POS and names none cannot be opened
      expect(row('pickup', 'placed').onThePos, isFalse);
      expect(const OnlineLook().name, 'An order');
      // a hub from before "since when" says when it came
      expect(OnlineLook.fromJson({'id': '9', 'fetched_ms': 77}).atMs, 77);
    });

    test('a table booked on the website is a reservation: in the book, or not in it', () {
      OnlineLook row(String kind, String state, {String said = ''}) =>
          OnlineLook.fromJson(Hub.onlineLook('401', atMs: 5, kind: kind, state: state, said: said));
      final ahead = row('order_ahead', 'booked', said: 'its dishes were ordered ahead and are not on the POS');
      expect((ahead.name, ahead.stateWords), ('Reservation 401', 'In the book'));
      expect((ahead.isTable, ahead.inTheBook, ahead.lost, ahead.onThePos), (true, true, false, false));
      // one the book could not take shouts, as an order that is not on the POS does
      final gone = row('table_reservation', 'failed');
      expect((gone.name, gone.stateWords, gone.lost), ('Reservation 401', 'NOT IN THE BOOK', true));
      // one for a day that is over was left out on purpose
      final over = row('table_reservation', 'kept');
      expect((over.stateWords, over.lost, over.inTheBook), ('Not in the book', false, false));
      expect(OnlineLook.fromJson(Hub.onlineLook('', atMs: 5, kind: 'table_reservation')).name, 'A reservation');
      // an order is as it was
      final order = row('pickup', 'failed');
      expect((order.name, order.stateWords, order.isTable, order.lost), ('Order 401', 'NOT ON THE POS', false, true));
      // and the day's count of them, which a hub from before reservations does not send
      expect(OnlineStatus.fromJson(Hub.onlineStatus(came: 3, placed: 1, booked: 2)).booked, 2);
      expect(
        OnlineStatus.fromJson({
          ...Hub.onlineStatus(),
          'today': {'came': 1, 'placed': 1},
        }).booked,
        0,
      );
    });

    test('the alert in the few words a button and a phone\'s bar have room for', () {
      OnlineStatus of(Map<String, dynamic> json) => OnlineStatus.fromJson(json);
      final quiet = of(Hub.onlineStatus(came: 2, placed: 2));
      expect((quiet.mark, quiet.briefs.length), (null, 0));
      // looked at already: nothing to mark
      expect(of(Hub.onlineStatus(look: [lost(isNew: false)])).mark, isNull);

      final two = of(Hub.onlineStatus(came: 3, placed: 1, look: [lost(), short()]));
      expect(two.mark, '2 to look at');
      expect(two.briefs, ['Online orders: 2 to look at', '2 online to look at', '2 online']);

      // none reaching the POS comes before the ones to look at, and each of its forms is shorter than the last
      final stopped = of(Hub.onlineStatus(look: [lost()], trouble: [silent()]));
      expect(stopped.mark, 'Not arriving since ${clockTime(ago(9))}');
      expect(stopped.briefs, [
        'Online orders are not arriving',
        'Online orders stopped',
        'Online stopped',
        'Online down',
      ]);
      for (final briefs in [two.briefs, stopped.briefs]) {
        final lengths = [for (final words in briefs) words.length];
        expect(lengths, [...lengths]..sort((a, b) => b - a));
      }
      expect(
        of(
          Hub.onlineStatus(
            trouble: [
              {...silent(), 'since_ms': 0},
            ],
          ),
        ).mark,
        'Not arriving',
      );
    });

    test('the one line of the row under Location', () {
      String summary(Map<String, dynamic> json) => OnlineStatus.fromJson(json).summary;
      expect(summary(Hub.onlineStatus(asks: false, pushes: false)), 'Off: the hub has no key from GloriaFood');
      expect(summary(Hub.onlineStatus()), 'None yet today');
      expect(summary(Hub.onlineStatus(came: 12, placed: 12)), 'Today 12 came, 12 on the POS');
      expect(
        summary(Hub.onlineStatus(came: 12, placed: 10, booked: 2)),
        'Today 12 came, 10 on the POS, 2 in the reservation book',
      );
      // looked at already: listed, and no alert
      expect(
        summary(Hub.onlineStatus(came: 12, placed: 11, failed: 1, look: [lost(isNew: false)])),
        'Today 12 came, 11 on the POS · 1 to look at',
      );
      // new ones come first, and the row does not say its own name over again
      expect(
        summary(Hub.onlineStatus(came: 3, placed: 1, look: [lost(), short()])),
        '2 to look at · today 3 came, 1 on the POS',
      );
      expect(summary(Hub.onlineStatus(look: [lost()])), '1 to look at');
      // none reaching the POS comes before everything else
      expect(
        summary(Hub.onlineStatus(came: 3, placed: 3, look: [lost()], trouble: [silent()])),
        'Not arriving since ${clockTime(ago(9))}',
      );
      // of one account of several: whose, since the others' orders still come
      final sushi = {...silent(), 'account': 'su01', 'store': 'Sushi site'};
      expect(
        summary(Hub.onlineStatus(came: 3, placed: 3, trouble: [sushi])),
        'Sushi site: not arriving since ${clockTime(ago(9))}',
      );
      expect(
        summary(
          Hub.onlineStatus(
            trouble: [
              {...sushi, 'store': '', 'since_ms': 0},
            ],
          ),
        ),
        'The first account: not arriving',
      );
      expect(
        summary(
          Hub.onlineStatus(
            came: 3,
            placed: 3,
            trouble: [
              {'code': 'pushes_refused', 'since_ms': ago(9), 'reason': 'wrong key', 'urgent': false, 'count': 1},
            ],
          ),
        ),
        'Arriving a minute late',
      );
      expect(
        summary(
          Hub.onlineStatus(
            trouble: [
              {'code': 'tunnel_down', 'since_ms': 0, 'reason': 'the tunnel is not connected', 'urgent': false},
            ],
          ),
        ),
        'Something is wrong',
      );
      // the net is gone while the orders still arrive: said, and nobody is alerted
      final late = OnlineStatus.fromJson(Hub.onlineStatus(came: 2, placed: 2, trouble: [silent(urgent: false)]));
      expect((late.summary, late.alert, late.urgent), ('GloriaFood does not answer the hub', null, null));
      expect((late.mark, late.briefs.length), (null, 0));
      expect(summary(Hub.onlineStatus(writable: false)), 'This hub is the standby: it takes no online orders now');
      expect(summary(Hub.onlineStatus(running: false)), 'The hub has stopped asking GloriaFood: sudo hubctl restart');
    });

    test('what is wrong is said with what to do about it', () {
      final at = clockTime(ago(9));
      final urgent = OnlineTrouble.fromJson(silent());
      expect(urgent.headline, 'Online orders are not reaching the POS');
      expect(
        urgent.words,
        'GloriaFood has not answered the hub since $at (GloriaFood did not answer). Until it does, look for new '
        'orders in GloriaFood\'s own app and ring them in by hand.',
      );
      final net = OnlineTrouble.fromJson(silent(urgent: false));
      expect(net.headline, 'GloriaFood does not answer the hub');
      expect(
        net.words,
        startsWith('The hub\'s asking has had no answer since $at (GloriaFood did not answer). Orders'),
      );
      OnlineTrouble refused(int count) => OnlineTrouble.fromJson({
        'code': 'pushes_refused',
        'since_ms': ago(9),
        'reason': 'the key is not the hub\'s',
        'urgent': false,
        'count': count,
      });
      expect(refused(1).headline, 'Online orders arrive a minute late');
      expect(refused(1).words, contains('1 sent by GloriaFood was turned away (the key is not the hub\'s)'));
      expect(refused(3).words, contains('3 sent by GloriaFood were turned away'));
      expect(refused(3).words, endsWith('The key in GloriaFood\'s admin is probably not the one on the hub.'));
      // something a newer hub says and this build does not know: the hub's own words
      final other = OnlineTrouble.fromJson({'code': 'tunnel_down', 'reason': 'the tunnel is not connected'});
      expect((other.headline, other.words), ('Online orders: something is wrong', 'the tunnel is not connected'));
      expect(const OnlineTrouble().words, 'The hub says something is wrong with the online orders.');
    });

    test('what came of asking now is said in a sentence or two', () {
      OnlineAsked asked(Map<String, dynamic> more) => OnlineAsked.fromJson({...Hub().onlineFetched, ...more});
      expect((asked({}).words, asked({}).bad), ('GloriaFood has no new order.', false));
      expect(asked({'came': 1, 'placed': 1}).words, '1 order came. 1 put on the POS.');
      expect(asked({'came': 1, 'known': 1}).words, '1 order came, and it was here already.');
      expect(asked({'came': 2, 'known': 2}).words, '2 orders came, all of them here already.');
      expect(asked({'came': 1, 'kept': 1}).words, '1 order came. 1 not for the POS.');
      // a table that was booked on the website
      expect(asked({'came': 1, 'booked': 1}).words, '1 order came. 1 put in the reservation book.');
      final both = asked({'came': 3, 'placed': 1, 'booked': 1, 'failed': 1});
      expect(
        both.words,
        '3 orders came. 1 put on the POS, 1 put in the reservation book, 1 could not be put on (see To look at).',
      );
      final mixed = asked({'came': 3, 'known': 1, 'placed': 1, 'failed': 1});
      expect(
        mixed.words,
        '3 orders came, 1 of them here already. 1 put on the POS, 1 could not be put on (see To look at).',
      );
      expect(mixed.bad, isTrue);
      // one that waited from an earlier round went on with this one
      expect(asked({'placed': 1}).words, 'GloriaFood has no new order. 1 put on the POS.');
      final silence = asked({'answered': false, 'reason': 'GloriaFood did not answer in time'});
      expect(
        (silence.words, silence.bad),
        ('GloriaFood did not answer in time. The hub asks again by itself within the minute.', true),
      );
      final soon = asked({'asked': false, 'answered': false, 'soon': true});
      expect((soon.words, soon.bad), ('GloriaFood was asked a few seconds ago. Wait a moment and ask again.', false));
      final standby = asked({'asked': false, 'answered': false});
      expect(standby.words, 'This hub cannot write orders down now, so it asked for none.');
      // a hub from before the button says only what the round did: whether the website answered is in its status
      const before = {'asked': true, 'came': 1, 'known': 0, 'placed': 1, 'kept': 0, 'failed': 0};
      final fine = OnlineAsked.fromJson({...before, 'status': Hub.onlineStatus(came: 1, placed: 1)});
      expect((fine.answered, fine.words, fine.status?.placed), (true, '1 order came. 1 put on the POS.', 1));
      final refused = OnlineAsked.fromJson({
        ...before,
        'came': 0,
        'placed': 0,
        'status': {
          ...Hub.onlineStatus(),
          'last_failure': {'at_ms': 1, 'reason': 'GloriaFood refused the key'},
        },
      });
      expect(
        (refused.answered, refused.words),
        (false, 'GloriaFood refused the key. The hub asks again by itself within the minute.'),
      );
    });

    test('one with nothing to say, and one from before the count of new ones, alert nobody wrongly', () {
      final nothing = OnlineStatus.fromJson({'today': <String, Object>{}, 'trouble': <Object>[]});
      expect((nothing.isOn, nothing.alert, nothing.look.length, nothing.trouble.length), (false, null, 0, 0));
      expect(
        OnlineStatus.fromJson({
          'configured': true,
          'look': ['x', lost(), short(isNew: false)],
          'trouble': ['none'],
          'today': {'came': 'five'},
          'push': null,
        }).news,
        1,
      );
    });
  });

  group('the calls', () {
    Future<Terminal> ready(WidgetTester tester) => terminal(tester);

    testWidgets('a hub older than online orders has no status; who looked is told by name, clipped', (tester) async {
      final t = await ready(tester);
      expect(await t.api.onlineStatus(), isNull);

      t.hub.online = Hub.onlineStatus(look: [lost()]);
      final first = await t.api.onlineStatus();
      expect((first!.news, t.hub.onlineAsks), (1, 1));
      // nothing changed: the very same object, so a screen redraws nothing
      expect(identical(await t.api.onlineStatus(), first), isTrue);

      final after = await t.api.onlineSeen('Mike');
      expect((after.news, after.look.single.isNew), (0, false));
      expect(t.hub.onlineSeenBy, ['Mike']);
      await t.api.onlineSeen('M' * 200);
      expect(t.hub.onlineSeenBy.last, 'M' * 80);
    });
  });

  group('a manager\'s list of checks', () {
    testWidgets('is alerted to an order to look at; opening Online orders is the looking, for every screen', (
      tester,
    ) async {
      final t = await terminal(tester);
      t.hub.online = Hub.onlineStatus(came: 3, byPush: 3, placed: 2, failed: 1, look: [lost()]);
      await pumpOrdersOn(tester, t);
      expect(alertWords(tester), 'Online orders: 1 to look at');
      expect(t.hub.onlineSeenBy, isEmpty); // the alert alone is nobody looking

      await tapKey(tester, 'home-quick:online');
      expect(find.byType(OnlineOrdersScreen), findsOneWidget);
      expect(t.hub.onlineSeenBy, ['Mike']);
      // it stays listed, and keeps its mark while this screen is open
      expect(rowWords(tester, 'online-look:7781'), 'NOT ON THE POS: it could not be put on the POS (KeyError)');
      expect(find.text('Order 7781 · ${clockTime(ago(4))}'), findsOneWidget);
      expect(key('online-new:7781'), findsOneWidget);
      expect(find.text('3 sent by GloriaFood, 0 asked for by the hub'), findsOneWidget);
      // one that should be on the POS and is not is no check to open
      expect(tester.widget<ListTile>(key('online-look:7781')).onTap, isNull);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(key('home-quick-mark:online'), findsNothing);
      // the way back to them is in the menu, for as long as the hub takes online orders
      expect(homeIds(tester), contains('online'));
      await openHome(tester, 'online');
      await tester.pumpAndSettle();
      expect(key('online-look:7781'), findsOneWidget);
      expect(key('online-new:7781'), findsNothing); // somebody looked: it is new on no screen
      expect(t.hub.onlineSeenBy, ['Mike']); // and nothing new is nothing to tell the hub
      await stop(tester);
    });

    testWidgets('a row that is a check on the POS opens that check', (tester) async {
      final t = await terminal(tester);
      t.hub.orders.add(table('o1', {'L1': line('Egg Roll', course: '1')}));
      t.hub.online = Hub.onlineStatus(came: 1, byPush: 1, placed: 1, look: [short()]);
      await pumpOrdersOn(tester, t);
      await tapKey(tester, 'home-quick:online');
      expect(
        rowWords(tester, 'online-look:7790'),
        'On the POS: the website charged \$1.00 more than the POS: it is a row on the check',
      );
      await tapKey(tester, 'online-look:7790');
      expect(find.byType(OnlineOrdersScreen), findsNothing);
      expect(find.byType(OrderScreen), findsOneWidget);
      expect(find.text('Egg Roll'), findsWidgets);
      await stop(tester);
    });

    testWidgets('is told in red while none is reaching the POS, and looking does not end that', (tester) async {
      final t = await terminal(tester);
      t.hub.online = Hub.onlineStatus(came: 4, byPush: 0, placed: 4, pushes: false, trouble: [silent()]);
      await pumpOrdersOn(tester, t);
      final words = 'Online orders: Not arriving since ${clockTime(ago(9))}';
      expect(alertWords(tester), words);
      expect(inTrouble(tester), isTrue);

      await tapKey(tester, 'home-quick:online');
      expect(key('online-trouble:not_answering'), findsOneWidget);
      expect(find.textContaining('look for new orders in GloriaFood\'s own app'), findsOneWidget);
      expect(rowWords(tester, 'online-pushes'), 'Off: the hub has no key for it. Orders come by the asking alone.');
      expect(t.hub.onlineSeenBy, isEmpty); // there was no order to look at
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(alertWords(tester), words); // it holds until it is mended

      // the website answers again: within the half minute the alert is over by itself
      t.hub.online = Hub.onlineStatus(came: 4, placed: 4, pushes: false, answeredMs: ago(0));
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect((inTrouble(tester), alertWords(tester)), (false, null));
      await stop(tester);
    });

    testWidgets('a server is alerted to nothing, and the hub is not asked for them', (tester) async {
      final t = await terminal(tester, role: 'server');
      t.hub.online = Hub.onlineStatus(look: [lost()], trouble: [silent()]);
      await pumpOrdersOn(tester, t);
      expect(key('home-quick:online'), findsNothing);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect((shown('home-quick:online'), t.hub.onlineAsks), (0, 0));

      // a manager signs in on the same screen: alerted at once
      t.session.applySignIn(SignedIn.fromJson({'staff_id': 's9', 'name': 'Holly', 'role': 'owner', 'method': 'pin'}));
      await tester.pumpAndSettle();
      expect(key('home-quick-mark:online'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub that takes no online orders, or is older than them, shows nothing of them', (tester) async {
      final t = await terminal(tester);
      await pumpOrdersOn(tester, t); // older: 404
      expect((shown('home-quick:online'), homeIds(tester).contains('online')), (0, false));
      await stop(tester);

      final off = await terminal(tester);
      off.hub.online = Hub.onlineStatus(asks: false, pushes: false);
      await pumpOrdersOn(tester, off);
      expect((shown('home-quick:online'), homeIds(tester).contains('online')), (0, false));
      await stop(tester);
    });

    testWidgets('a hub that cannot write down who looked goes on alerting', (tester) async {
      final t = await terminal(tester);
      t.hub.online = Hub.onlineStatus(came: 1, failed: 1, look: [lost()]);
      t.hub.onlineReadOnly = true;
      await pumpOrdersOn(tester, t);
      await tapKey(tester, 'home-quick:online');
      expect((shown('online-look:7781'), shown('online-new:7781')), (1, 1));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(alertWords(tester), 'Online orders: 1 to look at');
      await stop(tester);
    });
  });

  group('the feed', () {
    testWidgets('the hub says there is one to look at: a manager is alerted then, not at the next half minute', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final settings = Settings(
        device: 't1',
        endpoints: ['http://hub:8000'],
        prefs: await SharedPreferences.getInstance(),
      );
      final hub = Hub()..online = Hub.onlineStatus(came: 2, placed: 2);
      final live = LiveHub(hub);
      final api = PosApi(settings, client: live.client);
      final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
      final outbox = Outbox(api, settings, store: MemoryStore());
      final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
      tester.view
        ..physicalSize = const Size(1100, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      api.live.start();
      await pumpOrdersOn(tester, Terminal(hub, api, outbox, photos, session, settings));
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(key('home-quick-mark:online'), findsNothing);

      hub.online = Hub.onlineStatus(came: 3, placed: 2, failed: 1, look: [lost()]);
      live.changed(topics: ['online']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(alertWords(tester), 'Online orders: 1 to look at');

      // another manager looked, on another screen: the hub says so, and the alert is over here too
      hub.online = Hub.onlineStatus(came: 3, placed: 2, failed: 1, look: [lost(isNew: false)]);
      live.changed(topics: ['online']);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(key('home-quick-mark:online'), findsNothing);

      await stop(tester);
      live.close();
      api.dispose();
      await tester.pump();
    });
  });

  group('the screen Online orders', () {
    Future<Terminal> pumpScreen(WidgetTester tester, Map<String, dynamic>? status, {Size? size}) async {
      final t = await terminal(tester);
      t.hub.online = status;
      if (size != null) tester.view.physicalSize = size;
      await tester.pumpWidget(
        MaterialApp(
          home: OnlineOrdersScreen(api: t.api, by: 'Mike'),
        ),
      );
      await tester.pumpAndSettle();
      return t;
    }

    testWidgets('says how they arrive, today\'s by what became of them, and that there is nothing to look at', (
      tester,
    ) async {
      final t = await pumpScreen(
        tester,
        Hub.onlineStatus(answeredMs: ago(1), pushedMs: ago(3), came: 12, byPush: 11, placed: 12),
      );
      expect(rowWords(tester, 'online-pushes'), 'On · the last one came ${clockTime(ago(3))}');
      expect(rowWords(tester, 'online-asking'), 'On · GloriaFood last answered ${clockTime(ago(1))}');
      final today = find.descendant(of: key('online-today'), matching: find.bySubtype<Text>());
      expect(tester.widgetList<Text>(today).map((text) => text.data), [
        '12',
        'came',
        '12',
        'on the POS',
        '11 sent by GloriaFood, 1 asked for by the hub',
      ]);
      expect(key('online-nothing'), findsOneWidget);
      expect(t.hub.onlineSeenBy, isEmpty);
      await stop(tester);
    });

    testWidgets('several accounts: how the asking goes for each, and which one a row came from, on a phone', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        Hub.onlineStatus(
          answeredMs: ago(1),
          pushedMs: ago(3),
          came: 4,
          byPush: 1,
          placed: 3,
          failed: 1,
          accounts: [
            Hub.onlineAccount('main', name: 'China Sky', answeredMs: ago(1), came: 3),
            Hub.onlineAccount('su01', name: 'Sushi site', answeredMs: ago(9), reason: 'GloriaFood refused the key'),
            Hub.onlineAccount('te01', name: 'Testing', test: true, configured: false),
          ],
          look: [
            {...lost(), 'store': 'Sushi site'},
            {...short(), 'store': 'Testing', 'test': true},
          ],
          trouble: [
            {...silent(urgent: false), 'account': 'su01', 'store': 'Sushi site', 'test': false},
            {...silent(urgent: false), 'account': 'te01', 'store': 'Testing', 'test': true},
          ],
        ),
        size: const Size(360, 780),
      );
      expect(tester.takeException(), isNull); // nothing overflows, and no two boxes share a key
      String line(String id) => tester.widget<Text>(key('online-account:$id')).data!;
      expect(line('main'), 'China Sky · answered ${clockTime(ago(1))} · 3 today');
      expect(line('su01'), 'Sushi site · GloriaFood refused the key');
      expect(line('te01'), 'Testing (for testing) · no key');
      final scheme = Theme.of(tester.element(key('online-account:su01'))).colorScheme;
      expect(tester.widget<Text>(key('online-account:su01')).style?.color, scheme.error);
      expect(tester.widget<Text>(key('online-account:main')).style?.color, scheme.onSurfaceVariant);
      // each account that does not answer has its own box
      expect((shown('online-trouble:not_answering:su01'), shown('online-trouble:not_answering:te01')), (1, 1));
      expect(find.text('GloriaFood does not answer the hub for Sushi site'), findsOneWidget);
      await tester.scrollUntilVisible(key('online-look:7790'), 200, scrollable: find.byType(Scrollable).first);
      expect(rowWords(tester, 'online-look:7781'), startsWith('Sushi site · NOT ON THE POS: it could not be put on'));
      expect(rowWords(tester, 'online-look:7790'), startsWith('Testing (test) · On the POS: the website charged'));
      await stop(tester);
    });

    testWidgets('one account has no line of its own', (tester) async {
      await pumpScreen(
        tester,
        Hub.onlineStatus(
          answeredMs: ago(1),
          accounts: [Hub.onlineAccount('main', answeredMs: ago(1))],
          look: [lost()],
        ),
      );
      expect(shown('online-account:main'), 0);
      expect(rowWords(tester, 'online-look:7781'), startsWith('NOT ON THE POS'));
      await stop(tester);
    });

    testWidgets('lists what did not go on, what could not be read and what waits, on a phone', (tester) async {
      await pumpScreen(
        tester,
        Hub.onlineStatus(
          asks: false,
          pushedMs: ago(3),
          came: 5,
          byPush: 5,
          placed: 2,
          kept: 1,
          failed: 1,
          unread: 1,
          waiting: 1,
          look: [
            lost(),
            Hub.onlineLook(
              'unread-1',
              atMs: ago(6),
              kind: 'unreadable',
              said: 'GloriaFood sent something that is no list of orders: its orders are in GloriaFood\'s app',
            ),
            Hub.onlineLook(
              '7702',
              atMs: ago(30),
              kind: 'delivery',
              state: 'kept',
              said: 'it was for yesterday and reached the hub only now',
              isNew: false,
            ),
          ],
        ),
        size: const Size(360, 780),
      );
      expect(tester.takeException(), isNull); // nothing overflows on the narrowest phone
      expect(
        rowWords(tester, 'online-asking'),
        'Off: the hub has no key for it. Nothing brings an order that gets lost on the way.',
      );
      final today = find.descendant(of: key('online-today'), matching: find.bySubtype<Text>());
      expect(tester.widgetList<Text>(today).map((text) => text.data), [
        '5',
        'came',
        '2',
        'on the POS',
        '1',
        'not for the POS',
        '1',
        'could not be put on',
        '1',
        'waiting',
        '5 sent by GloriaFood, 0 asked for by the hub',
        '1 thing the website sent could not be read (below)',
      ]);
      await tester.scrollUntilVisible(key('online-look:7702'), 200, scrollable: find.byType(Scrollable).first);
      expect(rowWords(tester, 'online-look:unread-1'), startsWith('Could not be read: GloriaFood sent something'));
      expect(find.textContaining('Something the website sent · '), findsOneWidget);
      expect(rowWords(tester, 'online-look:7702'), 'Not on the POS: it was for yesterday and reached the hub only now');
      expect((shown('online-new:7781'), shown('online-new:unread-1'), shown('online-new:7702')), (1, 1, 0));
      // opened by itself (from Location), a row opens nothing
      expect(tester.widget<ListTile>(key('online-look:7781')).onTap, isNull);
      await stop(tester);
    });

    testWidgets('tables booked on the website are counted, and one to look at says what it is, on a phone', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        Hub.onlineStatus(
          answeredMs: ago(1),
          came: 5,
          placed: 2,
          booked: 2,
          failed: 1,
          look: [
            Hub.onlineLook(
              '401',
              atMs: ago(3),
              kind: 'order_ahead',
              state: 'booked',
              said:
                  'its dishes were ordered ahead and are not on the POS: they are in GloriaFood\'s app, to ring in '
                  'when the party sits',
            ),
            Hub.onlineLook(
              '402',
              atMs: ago(5),
              kind: 'table_reservation',
              said: 'it does not say how many they are',
              isNew: false,
            ),
          ],
        ),
        size: const Size(320, 780),
      );
      expect(tester.takeException(), isNull);
      final today = find.descendant(of: key('online-today'), matching: find.bySubtype<Text>());
      expect(tester.widgetList<Text>(today).map((text) => text.data), [
        '5',
        'came',
        '2',
        'on the POS',
        '2',
        'in the reservation book',
        '1',
        'could not be put on',
        '0 sent by GloriaFood, 5 asked for by the hub',
      ]);
      await tester.scrollUntilVisible(key('online-look:402'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Reservation 401 · '), findsOneWidget);
      expect(rowWords(tester, 'online-look:401'), startsWith('In the book: its dishes were ordered ahead'));
      expect(rowWords(tester, 'online-look:402'), 'NOT IN THE BOOK: it does not say how many they are');
      Icon mark(String id) =>
          tester.widget<Icon>(find.descendant(of: key('online-look:$id'), matching: find.byType(Icon)));
      final scheme = Theme.of(tester.element(key('online-look:401'))).colorScheme;
      // the one in the book is no failure; the one that is not shouts
      expect((mark('401').icon, mark('401').color), (Icons.event_available_outlined, scheme.onSurfaceVariant));
      expect((mark('402').icon, mark('402').color), (Icons.error_outline, scheme.error));
      expect((shown('online-new:401'), shown('online-new:402')), (1, 0));
      // a reservation is no check: the row opens nothing
      expect(tester.widget<ListTile>(key('online-look:401')).onTap, isNull);
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    String askedWords(WidgetTester tester) => tester.widget<Text>(key('online-asked')).data!;
    bool askedInRed(WidgetTester tester) {
      final text = tester.widget<Text>(key('online-asked'));
      return text.style?.color == Theme.of(tester.element(key('online-asked'))).colorScheme.error;
    }

    testWidgets('Ask now asks the website this moment and says what came of it', (tester) async {
      final t = await pumpScreen(tester, Hub.onlineStatus(answeredMs: ago(2), came: 1, placed: 1));
      expect((shown('online-ask'), shown('online-asked')), (1, 0));
      expect(find.descendant(of: key('online-ask'), matching: find.text('Ask now')), findsOneWidget);
      // the hub asks, an order comes and goes on the POS; while it asks, the button is a spinner
      t.hub.onlineFetched = {...t.hub.onlineFetched, 'came': 1, 'placed': 1};
      t.hub.onlineOnFetch = () => t.hub.online = Hub.onlineStatus(answeredMs: ago(0), came: 2, placed: 2);
      final held = t.hub.onlineFetchHeld = Completer<void>();
      final reads = t.hub.onlineAsks;
      await tester.tap(key('online-ask'));
      await tester.pump();
      expect((tester.widget<TextButton>(key('online-ask')).onPressed, shown('online-ask-busy')), (null, 1));
      expect(find.text('Asking GloriaFood'), findsOneWidget);
      await tester.tap(key('online-ask'), warnIfMissed: false); // a second press while it asks is no second asking
      await tester.pump();
      held.complete();
      t.hub.onlineFetchHeld = null;
      await tester.pumpAndSettle();
      expect((tester.widget<TextButton>(key('online-ask')).onPressed != null, shown('online-ask-busy')), (true, 0));
      expect(t.hub.onlineFetches, 1);
      expect((askedWords(tester), askedInRed(tester)), ('1 order came. 1 put on the POS.', false));
      // how they stand now came with the answer: the figures move with no second read
      final today = find.descendant(of: key('online-today'), matching: find.bySubtype<Text>());
      expect(tester.widgetList<Text>(today).map((text) => text.data).take(4), ['2', 'came', '2', 'on the POS']);
      expect(rowWords(tester, 'online-asking'), 'On · GloriaFood last answered ${clockTime(ago(0))}');
      expect(t.hub.onlineAsks, reads);
      // asked again: nothing new this time, and the words say that
      t.hub.onlineFetched = {...t.hub.onlineFetched, 'came': 0, 'placed': 0};
      await tapKey(tester, 'online-ask');
      expect((t.hub.onlineFetches, askedWords(tester)), (2, 'GloriaFood has no new order.'));
      await stop(tester);
    });

    testWidgets('Ask now says so when the website was just asked, did not answer, or no hub answers', (tester) async {
      final t = await pumpScreen(tester, Hub.onlineStatus(answeredMs: ago(1)));
      t.hub.onlineFetched = {...t.hub.onlineFetched, 'asked': false, 'answered': false, 'soon': true};
      await tapKey(tester, 'online-ask');
      expect(
        (askedWords(tester), askedInRed(tester)),
        ('GloriaFood was asked a few seconds ago. Wait a moment and ask again.', false),
      );
      t.hub.onlineFetched = {
        ...t.hub.onlineFetched,
        'asked': true,
        'soon': false,
        'reason': 'GloriaFood could not be reached (ConnectError)',
      };
      await tapKey(tester, 'online-ask');
      expect(
        (askedWords(tester), askedInRed(tester)),
        ('GloriaFood could not be reached (ConnectError). The hub asks again by itself within the minute.', true),
      );
      // an order that came and could not be put on the POS: in red, it is new, and looking is told the hub
      t.hub.onlineFetched = {...Hub().onlineFetched, 'came': 1, 'failed': 1};
      t.hub.onlineOnFetch = () => t.hub.online = Hub.onlineStatus(came: 1, failed: 1, look: [lost()]);
      await tapKey(tester, 'online-ask');
      expect((askedWords(tester), askedInRed(tester)), ('1 order came. 1 could not be put on (see To look at).', true));
      expect((shown('online-look:7781'), shown('online-new:7781')), (1, 1));
      expect(t.hub.onlineSeenBy, ['Mike']);
      // no hub answers: said, and what was read stays
      t.hub.onlineDown = true;
      final presses = t.hub.onlineFetches;
      await tapKey(tester, 'online-ask');
      expect(
        (askedWords(tester), askedInRed(tester), t.hub.onlineFetches),
        ('The hub is not answering: GloriaFood was not asked.', true, presses),
      );
      expect(shown('online-look:7781'), 1);
      await stop(tester);
    });

    testWidgets('what the bar says of a read that failed goes with the answer to a press', (tester) async {
      final t = await pumpScreen(tester, Hub.onlineStatus(answeredMs: ago(1)));
      t.hub.onlineDown = true;
      await tapKey(tester, 'online-refresh');
      expect(shown('online-away'), 1);
      t.hub.onlineDown = false;
      await tapKey(tester, 'online-ask');
      expect(shown('online-away'), 0, reason: 'the hub gave the whole page with it');
      await stop(tester);
    });

    testWidgets('only a hub that asks has the button, and it fits a small phone', (tester) async {
      // orders are sent by GloriaFood only: the hub has no key to ask with
      await pumpScreen(tester, Hub.onlineStatus(asks: false, pushedMs: ago(3)));
      expect((shown('online-asking'), shown('online-ask')), (1, 0));
      await stop(tester);
      await pumpScreen(tester, Hub.onlineStatus(asks: false, pushes: false)); // off altogether
      expect(shown('online-ask'), 0);
      await stop(tester);
      // the minute's round has stopped: asking by hand is what is left
      final t = await pumpScreen(tester, Hub.onlineStatus(running: false), size: const Size(320, 568));
      expect(rowWords(tester, 'online-asking'), 'NOT RUNNING. On the hub: sudo hubctl restart');
      t.hub.onlineFetched = {...t.hub.onlineFetched, 'came': 12, 'known': 3, 'placed': 8, 'kept': 1, 'failed': 1};
      await tapKey(tester, 'online-ask');
      expect(t.hub.onlineFetches, 1);
      expect(
        askedWords(tester),
        '12 orders came, 3 of them here already. 8 put on the POS, 1 not for the POS, 1 could not be put on (see To '
        'look at).',
      );
      expect(tester.takeException(), isNull);
      await stop(tester);
    });

    testWidgets('says so when online orders are off, when the hub is older, and when no hub answers', (tester) async {
      await pumpScreen(tester, Hub.onlineStatus(asks: false, pushes: false));
      expect(key('online-off'), findsOneWidget);
      expect((shown('online-pushes'), shown('online-today'), shown('online-nothing')), (0, 0, 0));
      await stop(tester);

      await pumpScreen(tester, null);
      expect(key('online-older'), findsOneWidget);
      await stop(tester);

      final t = await terminal(tester);
      t.hub.online = Hub.onlineStatus(came: 1, placed: 1);
      t.hub.onlineDown = true;
      await tester.pumpWidget(
        MaterialApp(
          home: OnlineOrdersScreen(api: t.api, by: 'Mike'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('The online orders could not be read. The hub is not answering.'), findsOneWidget);
      t.hub.onlineDown = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(key('online-today'), findsOneWidget);
      // it goes away again: what was read stays, and the screen says how old it is
      t.hub.onlineDown = true;
      await tapKey(tester, 'online-refresh');
      expect((shown('online-away'), shown('online-today')), (1, 1));
      await stop(tester);
    });

    testWidgets('one that comes while the screen is open is marked new, and the hub is told again', (tester) async {
      final t = await pumpScreen(tester, Hub.onlineStatus(came: 1, placed: 1));
      expect(key('online-nothing'), findsOneWidget);
      t.hub.online = Hub.onlineStatus(came: 2, placed: 1, failed: 1, look: [lost()]);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect((shown('online-look:7781'), shown('online-new:7781')), (1, 1));
      expect(t.hub.onlineSeenBy, ['Mike']);
      await stop(tester);
    });
  });

  group('under Location', () {
    Future<Terminal> pumpLocation(WidgetTester tester, Map<String, dynamic>? status) async {
      final t = await terminal(tester);
      t.hub.online = status;
      await tester.pumpWidget(
        MaterialApp(
          home: LocationSettingsScreen(api: t.api, token: 'tok-admin', device: 't1', by: 'Mike'),
        ),
      );
      await tester.pumpAndSettle();
      await bringUp(tester, 'online-orders');
      return t;
    }

    testWidgets('the row says how they stand and opens the screen; coming back, it says it again', (tester) async {
      final t = await pumpLocation(tester, Hub.onlineStatus(came: 3, placed: 2, failed: 1, look: [lost()]));
      expect(rowWords(tester, 'online-orders'), '1 to look at · today 3 came, 2 on the POS');
      await tapKey(tester, 'online-orders');
      expect(find.byType(OnlineOrdersScreen), findsOneWidget);
      expect(key('online-new:7781'), findsOneWidget); // new until this very look
      expect(t.hub.onlineSeenBy, ['Mike']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(rowWords(tester, 'online-orders'), 'Today 3 came, 2 on the POS · 1 to look at');
      await stop(tester);
    });

    testWidgets('a hub older than online orders says so, and the row opens nothing', (tester) async {
      await pumpLocation(tester, null);
      expect(
        rowWords(tester, 'online-orders'),
        'This hub is older than the online orders: update it (sudo hubctl update)',
      );
      expect(tester.widget<ListTile>(key('online-orders')).onTap, isNull);
      await stop(tester);
    });
  });
}
