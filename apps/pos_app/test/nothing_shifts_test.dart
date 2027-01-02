import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/clock.dart' show clockTime;
import 'package:pos_app/face_signin.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/home_bar.dart';
import 'package:pos_app/online_orders.dart';
import 'package:pos_app/outbox.dart';
import 'package:pos_app/photos.dart';
import 'package:pos_app/queue_store.dart';
import 'package:pos_app/screens/order_details.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_ahead_screen.dart';
import 'package:pos_app/screens/orders_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/screens/time_clock_card.dart';
import 'package:pos_app/session.dart';
import 'package:pos_app/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calls_test.dart' show first, today;
import 'catering_test.dart' show week;
import 'counter_test.dart' show takeout;
import 'hub.dart';
import 'kitchen_screen_test.dart' as kitchen;
import 'kitchen_word_test.dart' show dish, word;
import 'online_status_test.dart' show ago, lost, silent;
import 'pin_auto_test.dart' show Pad, pumpBox, pumpPad, tapKeys, terminalFor, type;
import 'quote_times_test.dart' show quotesNow;
import 'time_clock_test.dart' show clockOn;
import 'time_sent_test.dart' show at, pumpOrder;

/// Nothing comes onto a screen by itself, or goes from it, in a way that moves the rest of the screen. The
/// owner, 2026-11-30: "Don't have elements in the UI that pop out of no where or disappear that causes whole
/// parts of the UI to shift. In the login screen, "enter your pin" disappears after inputing the first pin,
/// which causes elements of the UI to shift. When the pos app cannot connect to the server/hub, a red banner
/// pops up across the screen and shifts everything below it down."
///
/// - The sign-in pad: the words over the dots stay while a PIN is tapped in; a dot grows inside a box that
///   does not; the line under the camera's picture has its room whatever it says. No key of the pad moves
///   for a digit, for a wrong PIN, or for what the camera says.
/// - A box that asks for a PIN has the line for "Wrong PIN" under it from the start: the box is as tall
///   before, with and after those words.
/// - While the hub is not answering, a screen says so in its top bar (its colour, and a line under its
///   title), and whatever is under the bar is where it was: the home screen, a check, a list that may be
///   behind, a kitchen screen.
/// - What the home screen has to say besides stands on the button it belongs to: that the kitchen is busy,
///   on a tag over the corner of To go; the online orders a manager has to look at, on their own button
///   in the bar (under the manager's name on a phone, which has no room for the button). Nothing on the
///   screen moves as either comes or goes, and the bar's buttons are where they will stay from the first
///   frame after somebody signs in.
/// - A check: food the kitchen has made is said in its top bar, which turns green for it, with the button
///   that says it went out at the end of the title's own room; the one line for a to-go customer's texts
///   and recorded calls has a place for each from the start; what a check reads as it opens comes up with
///   it in one step; and a delivery's line is as tall whatever it comes to say. The check and the menu
///   under them stay where they are.

Rect where(WidgetTester tester, Finder what) => tester.getRect(what);

Finder byKey(String name) => find.byKey(ValueKey(name));

/// Where the pad's parts are: the words, the dots, the line under the picture, and its keys.
Map<String, Rect> padPlaces(WidgetTester tester) => {
  'words': where(tester, byKey('pin-prompt')),
  for (var i = 0; i < 4; i++) 'dot $i': where(tester, byKey('pin-dot:$i')),
  'hint': where(tester, byKey('sign-in-hint-room')),
  for (final key in ['1', '5', '9', '0']) 'key $key': where(tester, find.widgetWithText(FilledButton, key)),
  'key C': where(tester, find.widgetWithText(OutlinedButton, 'C')),
};

/// Where the home screen's parts are: its bar and every button in it, the row over the list, the list and
/// its first check, and the two buttons at the bottom.
Map<String, Rect> homePlaces(WidgetTester tester) => {
  'the bar': where(tester, find.byType(HomeBar)),
  'the switch': where(tester, find.byType(ViewSwitch)),
  'find': where(tester, byKey('find-open')),
  'the list': where(tester, byKey('orders-list')),
  'the check': where(tester, find.text('Table A1')),
  'Tab': where(tester, byKey('new-tab')),
  'To go': where(tester, byKey('to-go')),
  'More': where(tester, byKey('home-more')),
  'the connection': where(tester, byKey('status')),
  ...barButtons(tester),
};

/// Where the buttons of a tablet's or a Mac's bar are, each by its key.
Map<String, Rect> barButtons(WidgetTester tester) => {
  for (final quick in find.byType(HomePill).evaluate())
    '${quick.widget.key}': where(tester, find.byWidget(quick.widget)),
};

/// The hub has something else to say: the screen hears of it at its next asking, half a minute on at most.
Future<void> later(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 31));
  await tester.pumpAndSettle();
}

/// The home screen of [role] on a screen of [size], under the hub's change feed: what a manager or a host
/// does on another screen is told here ([LiveHub.changed]), as it is in the restaurant. [hub] sets the hub
/// up before the screen opens.
Future<(Terminal, LiveHub)> pumpLiveHome(
  WidgetTester tester, {
  required Size size,
  String role = 'manager',
  void Function(Hub hub)? hub,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
  final pretend = Hub()..orders.add(table('o1', {'L1': line('Egg roll')}));
  hub?.call(pretend);
  final live = LiveHub(pretend);
  final api = PosApi(settings, client: live.client);
  final session = Session(api)..staff = Staff(staffId: 's3', name: 'Mike', role: role, method: 'pin');
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.live.start();
  final t = Terminal(pretend, api, outbox, photos, session, settings);
  await pumpOrdersOn(tester, t);
  live.hello();
  live.beats();
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  return (t, live);
}

/// The hub says [topic] changed, and the screen has read it: at once where it reads when told, at its next
/// own asking otherwise.
Future<void> told(WidgetTester tester, LiveHub live, String topic) async {
  live.changed(topics: [topic]);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
  await later(tester);
}

/// Ends a test under the feed: the screen's timers, the pretend hub's heartbeat, the feed's own.
Future<void> finish(WidgetTester tester, Terminal t, LiveHub live) async {
  await stop(tester);
  live.close();
  t.api.dispose();
  await tester.pump();
}

Color? barColor(WidgetTester tester) => tester.widget<AppBar>(find.byType(AppBar).last).backgroundColor;

Color trouble(WidgetTester tester) => Theme.of(tester.element(find.byType(Scaffold).last)).colorScheme.errorContainer;

/// No backend answers and orders are only taken down, or the hub answers again.
Future<void> capture(WidgetTester tester, PosApi api, {required bool on}) async {
  api.connection.value = on ? const Connection(capturing: true) : const Connection(endpoint: 'http://hub:8000');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// A check's top bar: its buttons (the connection, Fire, Discount, Close and their like) in their order.
/// None of them may move for what the bar comes to say.
List<Rect> checkButtons(WidgetTester tester) => [
  for (final button
      in find
          .descendant(
            of: find.byType(AppBar),
            matching: find.byWidgetPredicate(
              (widget) => const {'StatusIcon', '_FireMenu', '_Action'}.contains('${widget.runtimeType}'),
            ),
          )
          .evaluate())
    where(tester, find.byWidget(button.widget)),
];

/// Where the check and the menu stand, under whatever lines the check has over them: the last thing in
/// the screen under the bar.
Rect underLines(WidgetTester tester) {
  final body = tester.renderObject<RenderFlex>(
    find.descendant(of: find.byType(Scaffold), matching: find.byType(Column)).first,
  );
  final last = body.lastChild!;
  return MatrixUtils.transformRect(last.getTransformTo(null), Offset.zero & last.size);
}

/// Pat's to-go order, taken on the phone: a number the restaurant can text and has calls with.
const pat = '+17815550142';
Map<String, dynamic> patsOrder({Map<String, dynamic> more = const {}}) {
  final order = takeout('o1', name: 'Pat', channel: 'phone');
  return {
    ...order,
    'fields': {...order['fields'] as Map<String, dynamic>, 'phone': '(781) 555-0142', ...more},
    'lines': <String, dynamic>{...order['lines'] as Map}, // (the pretend hub adds what a screen rings in)
  };
}

/// Mike at Pat's order on a screen of [size], on a hub set up by [hub]. [client] is how the terminal
/// reaches that hub: the hub's change feed, or a hub that takes its time.
Future<Terminal> pumpPats(
  WidgetTester tester, {
  required Size size,
  required void Function(Hub hub) hub,
  required http.Client Function(Hub hub) client,
  Map<String, dynamic>? order,
  Future<void> Function(Terminal t)? before,
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000'], prefs: await SharedPreferences.getInstance());
  final pretend = Hub()..orders.add(order ?? patsOrder());
  hub(pretend);
  final api = PosApi(settings, client: client(pretend));
  final session = Session(api)..staff = const Staff(staffId: 's3', name: 'Mike', role: 'manager', method: 'pin');
  final outbox = Outbox(api, settings, store: MemoryStore());
  final photos = PhotoQueue(api, settings, NoCamera(), session, store: MemoryStore());
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await api.readPowers();
  final t = Terminal(pretend, api, outbox, photos, session, settings);
  await before?.call(t);
  await tester.pumpWidget(
    MaterialApp(
      home: OrderScreen(api: api, outbox: outbox, photos: photos, orderId: 'o1', session: session),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return t;
}

/// A hub that takes [each] to say what it knows of a check's customer, their calls and their texts.
http.Client slowWith(Hub hub, Duration each) => MockClient((request) async {
  final path = request.url.path;
  if (path.endsWith('/calls') || path.startsWith('/customers') || path.startsWith('/texts')) {
    await Future<void>.delayed(each);
  }
  return hub.handle(request);
});

void main() {
  group('the sign-in pad', () {
    for (final (name, size) in [('a tablet', const Size(900, 760)), ('a phone', const Size(390, 844))]) {
      testWidgets('on $name the words stay and nothing moves as a PIN is tapped in, wrong or not', (tester) async {
        final pad = Pad();
        await pumpPad(tester, pad, size: size);
        final before = padPlaces(tester);
        expect(find.text('Enter your PIN'), findsOneWidget);

        for (final soFar in ['1', '12', '123']) {
          await tapKeys(tester, soFar[soFar.length - 1]);
          expect(find.text('Enter your PIN'), findsOneWidget, reason: 'after $soFar');
          expect(padPlaces(tester), before, reason: 'after $soFar');
        }
        await tapKeys(tester, '4'); // nobody's PIN
        expect(find.text('Wrong PIN'), findsOneWidget);
        expect(padPlaces(tester), before, reason: 'with "Wrong PIN" under the dots');
        await tapKeys(tester, '1');
        expect(find.text('Wrong PIN'), findsNothing);
        expect(padPlaces(tester), before, reason: 'the words went at the next digit');
        await tapKeys(tester, 'C');
        expect(padPlaces(tester), before);
      });
    }

    testWidgets('what the camera says under its picture, short or long, moves nothing under it', (tester) async {
      // A hub that can refuse a tag in a sentence of its own: whatever a hub says of one is what is shown.
      // (Until 2026-12-24 the many words here were the system's own for a pulled cable; a pulled cable is
      // said in five words now, "The hub is not answering".)
      String? says;
      final hub = Hub();
      final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);
      final api = PosApi(
        settings,
        client: MockClient(
          (request) async => says != null && request.url.path == '/signin'
              ? http.Response(jsonEncode({'detail': says}), 409)
              : hub.handle(request),
        ),
      );
      final pad = (api: api, settings: settings, session: Session(api));
      final faces = FaceSignIn(pad.api, pad.settings, NoCamera(), pad.session);
      addTearDown(faces.dispose);
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: SignInScreen(session: pad.session, settings: pad.settings, camera: NoCamera(), faces: faces),
        ),
      );
      await tester.pumpAndSettle();
      final before = padPlaces(tester);
      String hint() => tester.widget<Text>(byKey('sign-in-hint')).data!;
      final usual = hint();

      // a tag nobody enrolled: a few words, for four seconds
      await faces.tag('04:AA:BB');
      await tester.pump();
      expect(hint(), 'Unknown tag');
      expect(padPlaces(tester), before);
      await tester.pump(const Duration(seconds: 5));
      expect(hint(), usual);
      expect(padPlaces(tester), before);

      // the hub's cable pulled: a few words too
      hub.down = true;
      await faces.tag('04:AA:BB');
      await tester.pump();
      expect(hint(), 'The hub is not answering');
      expect(padPlaces(tester), before);
      await tester.pump(const Duration(seconds: 5));
      hub.down = false;

      // a hub that says a sentence: many words, which wrap on a phone
      says = 'Tags are switched off for this terminal: sign in with a PIN, or ask a manager to switch them on';
      await faces.tag('04:AA:BB');
      await tester.pump();
      expect(hint(), says);
      expect(tester.getSize(byKey('sign-in-hint')).height, greaterThan(20), reason: 'two lines of it');
      expect(padPlaces(tester), before);
      await tester.pump(const Duration(seconds: 5));
      expect(padPlaces(tester), before);
    });
  });

  group('a box that asks for a PIN', () {
    testWidgets('is as tall before, with and after "Wrong PIN": its box and its button stay put', (tester) async {
      final (hub, api) = terminalFor();
      hub.timeClock = clockOn();
      await pumpBox(tester, TimeClockDialog(api: api, device: 't1'));
      const box = ValueKey('clock-pin');
      // (the card of the dialog, which is as tall as what is in it)
      final card = find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first;
      Map<String, Rect> places() => {
        'the dialog': where(tester, card),
        'the box': where(tester, find.byKey(box)),
        'Cancel': where(tester, find.text('Cancel')),
      };
      final before = places();
      expect(before['the dialog']!.height < 400, isTrue, reason: '${before['the dialog']}');

      await type(tester, '7777', box: box); // nobody's PIN
      expect(find.text('Wrong PIN'), findsOneWidget);
      expect(places(), before, reason: 'the words took the line that was there');
      await type(tester, '9', box: box);
      expect(find.text('Wrong PIN'), findsNothing);
      expect(places(), before, reason: 'and left it there');
    });
  });

  group('what the home screen has to say stands on a button', () {
    const mac = Size(1600, 900), upright = Size(768, 1024), phone = Size(390, 844);

    for (final (name, size) in [('a Mac', mac), ('a tablet held upright', upright), ('a phone', phone)]) {
      testWidgets('on $name To go says the kitchen is busy on its own corner, and nothing moves', (tester) async {
        final (t, live) = await pumpLiveHome(
          tester,
          size: size,
          role: 'server',
          hub: (hub) => hub.quotes = quotesNow(),
        );
        final before = homePlaces(tester);
        expect(byKey('rush-tag'), findsNothing);

        // a manager sets the rush on another screen
        t.hub.quotes = quotesNow(rush: 15);
        await told(tester, live, 'settings');
        expect(find.descendant(of: byKey('rush-tag'), matching: find.text('+15 min')), findsOneWidget);
        expect(homePlaces(tester), before);
        // the tag is over the top edge of To go, within its width: it covers no other button and no row
        final tag = where(tester, byKey('rush-tag'));
        final toGo = before['To go']!;
        expect(tag.left >= toGo.left && tag.right <= toGo.right, isTrue, reason: '$tag on $toGo');
        expect(tag.top < toGo.top && tag.bottom > toGo.top && tag.bottom < toGo.center.dy, isTrue, reason: '$tag');
        for (final MapEntry(key: what, value: at) in before.entries) {
          if (!const {'To go', 'the list'}.contains(what)) expect(tag.overlaps(at), isFalse, reason: what);
        }
        expect(find.byTooltip('Kitchen is busy: new quotes +15 min'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // it is changed to more, and then it is over: the same holds
        t.hub.quotes = quotesNow(rush: 45);
        await told(tester, live, 'settings');
        expect(find.descendant(of: byKey('rush-tag'), matching: find.text('+45 min')), findsOneWidget);
        expect(homePlaces(tester), before);
        t.hub.quotes = quotesNow();
        await told(tester, live, 'settings');
        expect(byKey('rush-tag'), findsNothing);
        expect(homePlaces(tester), before);
        await finish(tester, t, live);
      });
    }

    testWidgets('a tap on the tag is a tap on To go, with a caller\'s number on the button or not', (tester) async {
      final t = await terminal(tester, role: 'server');
      t.hub.quotes = quotesNow(rush: 20);
      await pumpOrdersOn(tester, t);
      final tag = where(tester, byKey('rush-tag'));
      await tester.tapAt(Offset(tag.center.dx, tag.bottom - 2));
      await tester.pumpAndSettle();
      expect(find.byType(OrderScreen), findsOneWidget);
      await stop(tester);
    });

    for (final (name, size) in [('a Mac', mac), ('a tablet held upright', upright)]) {
      testWidgets('on $name the online orders to look at are counted on their button in a manager\'s bar', (
        tester,
      ) async {
        final t = await terminal(tester);
        tester.view.physicalSize = size;
        t.hub
          ..online = Hub.onlineStatus(came: 3, byPush: 3, placed: 3, answeredMs: ago(1))
          ..orders.add(table('o1', {'L1': line('Egg roll')}));
        await pumpOrdersOn(tester, t);
        // the button is there with nothing to look at: it does not come with the first order that wants a look
        expect(byKey('home-quick:online'), findsOneWidget);
        expect(byKey('home-quick-mark:online'), findsNothing);
        final before = homePlaces(tester);
        HomePill button() => tester.widget<HomePill>(byKey('home-quick:online'));
        // it has its word where every button has one, and is the first to be its icon alone
        expect(button().labeled, size == mac);
        expect(tester.widget<HomePill>(byKey('home-quick:reservations')).labeled, size == mac);

        t.hub.online = Hub.onlineStatus(came: 5, byPush: 5, placed: 3, failed: 2, look: [lost(), lost()]);
        await later(tester);
        expect(find.descendant(of: byKey('home-quick-mark:online'), matching: find.text('2')), findsOneWidget);
        expect(homePlaces(tester), before);
        expect(button().trouble, isFalse);
        expect(find.byTooltip('Online orders: 2 to look at'), findsOneWidget);
        // the button says it: More has no dot for it, and no line stands anywhere
        expect(
          tester.widget<Badge>(find.descendant(of: byKey('home-more'), matching: find.byType(Badge))).isLabelVisible,
          isFalse,
        );
        expect(byKey('home-notice'), findsNothing);

        // no online order is reaching the POS: the same button, in the colour of trouble, as wide as it was
        t.hub.online = Hub.onlineStatus(came: 5, placed: 5, pushes: false, trouble: [silent()]);
        await later(tester);
        expect(button().trouble, isTrue);
        expect(homePlaces(tester), before);
        expect(find.byTooltip('Online orders: Not arriving since ${clockTime(ago(9))}'), findsOneWidget);

        // GloriaFood answers again
        t.hub.online = Hub.onlineStatus(came: 5, placed: 5, pushes: false, answeredMs: ago(0));
        await later(tester);
        expect(button().trouble, isFalse);
        expect(byKey('home-quick-mark:online'), findsNothing);
        expect(homePlaces(tester), before);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    testWidgets('where the bar is short the online orders\' button is its icon and the others keep their words', (
      tester,
    ) async {
      final t = await terminal(tester);
      tester.view.physicalSize = const Size(2400, 820);
      t.hub
        ..online = Hub.onlineStatus()
        ..parties = [];
      await pumpOrdersOn(tester, t);
      bool worded(String key) => tester.widget<HomePill>(byKey(key)).labeled;
      // The test's letters are far wider than a device's, so the width at which a word is given up is not an
      // iPad's here. What holds at every width: the others have their words together or not at all, the
      // online orders' button never has its word while they have none, and it is the first to give it up.
      var alone = 0;
      for (var width = 2400.0; width >= 900; width -= 20) {
        tester.view.physicalSize = Size(width, 820);
        await tester.pump();
        final others = [worded('home-quick:reservations'), worded('home-quick:ahead'), worded('waitlist-open')];
        expect(others.toSet().length, 1, reason: '$width: $others');
        if (worded('home-quick:online')) expect(others.first, isTrue, reason: '$width');
        if (!worded('home-quick:online') && others.first) alone += 1;
        expect(tester.takeException(), isNull, reason: '$width');
      }
      expect(alone, greaterThan(0));
      await stop(tester);
    });

    testWidgets('a phone says it under the manager\'s name, in the room the bar has there', (tester) async {
      for (final (width, fits) in [(430.0, true), (390.0, true), (320.0, false)]) {
        final t = await terminal(tester);
        tester.view.physicalSize = Size(width, 844);
        t.hub
          ..online = Hub.onlineStatus(came: 3, byPush: 3, placed: 3, answeredMs: ago(1))
          ..orders.add(table('o1', {'L1': line('Egg roll')}));
        await pumpOrdersOn(tester, t);
        Map<String, Rect> places() => {
          'the name': where(tester, byKey('home-name')),
          'the switch': where(tester, find.byType(ViewSwitch)),
          'find': where(tester, byKey('find-open')),
          'the check': where(tester, find.text('Table A1')),
          'To go': where(tester, byKey('to-go')),
          'More': where(tester, byKey('home-more')),
          'the connection': where(tester, byKey('status')),
        };
        final before = places();
        expect(byKey('home-notice'), findsNothing);
        expect(byKey('home-quick:online'), findsNothing); // a phone's bar has no room for the button

        final look = Hub.onlineStatus(came: 4, byPush: 4, placed: 3, failed: 1, look: [lost()]);
        t.hub.online = look;
        await later(tester);
        expect(places(), before, reason: '$width');
        expect(byKey('home-notice'), fits ? findsOneWidget : findsNothing, reason: '$width');
        if (fits) {
          final note = where(tester, byKey('home-notice'));
          final said = tester.widget<Text>(byKey('home-notice'));
          expect(said.data, isIn(OnlineStatus.fromJson(look).briefs));
          expect(said.style?.color, markedInk(tester.element(byKey('home-notice'))));
          expect(note.top >= before['the name']!.bottom - 0.5 && note.bottom <= 56, isTrue, reason: '$note');
          expect(note.right <= before['the switch']!.left, isTrue, reason: '$note');
        }
        // More carries the dot on every phone, words or none
        expect(
          tester.widget<Badge>(find.descendant(of: byKey('home-more'), matching: find.byType(Badge))).isLabelVisible,
          isTrue,
        );

        final stopped = Hub.onlineStatus(came: 4, placed: 4, pushes: false, trouble: [silent()]);
        t.hub.online = stopped;
        await later(tester);
        expect(places(), before, reason: '$width');
        if (fits) {
          final said = tester.widget<Text>(byKey('home-notice'));
          expect(said.data, isIn(OnlineStatus.fromJson(stopped).briefs));
          expect(said.style?.color, Theme.of(tester.element(byKey('home-notice'))).colorScheme.error);
        }
        expect(tester.takeException(), isNull, reason: '$width');
        await stop(tester);
      }
    });

    testWidgets('a server is told of no online order, on any size of screen', (tester) async {
      for (final size in [mac, phone]) {
        final t = await terminal(tester, role: 'server');
        tester.view.physicalSize = size;
        t.hub.online = Hub.onlineStatus(look: [lost()], trouble: [silent()]);
        await pumpOrdersOn(tester, t);
        await later(tester);
        expect(byKey('home-quick:online'), findsNothing);
        expect(byKey('home-notice'), findsNothing);
        expect(t.hub.onlineAsks, 0);
        await stop(tester);
      }
    });

    testWidgets('whoever signs in next finds the bar\'s buttons and marks where they will stay', (tester) async {
      final t = await terminal(tester);
      tester.view.physicalSize = mac;
      t.hub
        ..parties = [Hub.waitParty('p1', 'Chen', 4, atMs: ago(5), quoted: 20)]
        ..shipday = Hub.shipdayStands()
        ..quotes = quotesNow(rush: 15)
        ..online = Hub.onlineStatus(came: 4, byPush: 4, placed: 3, failed: 1, look: [lost()]);
      Future<void> signIn() => tester.pumpWidget(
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
      await signIn();
      await tester.pumpAndSettle();
      final settled = barButtons(tester);
      expect(
        settled.keys,
        containsAll([
          for (final id in ['reservations', 'ahead', 'deliveries', 'online']) "[<'home-quick:$id'>]",
          "[<'waitlist-open'>]",
        ]),
      );
      final more = where(tester, byKey('home-more'));
      await stop(tester);

      // The next person signs in. In the very first frame, before the hub has answered anything, every
      // button is where it will be: none pops in beside the one a finger is on its way to.
      await signIn();
      expect(barButtons(tester), settled);
      expect(where(tester, byKey('home-more')), more);
      expect(find.descendant(of: byKey('home-quick-mark:online'), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: byKey('waitlist-open'), matching: find.text('1')), findsOneWidget);
      expect(byKey('rush-tag'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(barButtons(tester), settled);
      await stop(tester);

      // A server signs in after the manager: nothing of the online orders is theirs to see, held or not.
      t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
      await signIn();
      expect(byKey('home-quick:online'), findsNothing);
      expect(byKey('home-quick:deliveries'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(byKey('home-quick:online'), findsNothing);
      await stop(tester);
    });

    testWidgets('a phone\'s waitlist button is there whether anybody waits or not, and the switch never moves', (
      tester,
    ) async {
      final (t, live) = await pumpLiveHome(tester, size: phone, role: 'server', hub: (hub) => hub.parties = []);
      Map<String, Rect> places() => {
        'the name': where(tester, byKey('home-name')),
        'the switch': where(tester, find.byType(ViewSwitch)),
        'the waitlist': where(tester, byKey('waitlist-open')),
        'More': where(tester, byKey('home-more')),
        'the connection': where(tester, byKey('status')),
        'the check': where(tester, find.text('Table A1')),
      };
      final before = places();
      expect(find.descendant(of: byKey('waitlist-open'), matching: find.bySubtype<Text>()), findsNothing);

      // a host adds a party on another screen
      t.hub.parties = [Hub.waitParty('p1', 'Chen', 4, atMs: ago(1), quoted: 20)];
      await told(tester, live, 'waitlist');
      expect(find.descendant(of: byKey('waitlist-open'), matching: find.text('1')), findsOneWidget);
      expect(places(), before);
      // and seats it
      t.hub.parties = [];
      await told(tester, live, 'waitlist');
      expect(find.descendant(of: byKey('waitlist-open'), matching: find.bySubtype<Text>()), findsNothing);
      expect(places(), before);
      expect(tester.takeException(), isNull);
      await finish(tester, t, live);
    });
  });

  group('a check says what comes by itself without moving', () {
    for (final (name, size) in [('a tablet', const Size(1100, 800)), ('a phone', const Size(390, 844))]) {
      testWidgets('on $name food the kitchen has made is said in the bar, and nothing under the bar moves', (
        tester,
      ) async {
        final t = await pumpOrder(
          tester,
          {'L1': dish('Peking duck', sent: at(18, 42)), 'L2': dish('Wonton soup', sent: at(18, 42))},
          now: () => at(18, 53),
          size: size,
        );
        final wentOut = byKey('went-out');
        Map<String, Object> places() => {
          'the title': tester.getTopLeft(byKey('order-title')),
          'the buttons': checkButtons(tester),
          'the check and the menu': underLines(tester),
          if (size.width < 600) 'the tabs': where(tester, find.byType(TabBar)),
        };
        final before = places();
        expect((before['the buttons']! as List).length, greaterThanOrEqualTo(3));
        expect(barColor(tester), isNull);
        expect(wentOut, findsNothing);

        // a cook ticks the duck: the check hears of it at its next asking
        ((t.hub.orders.single['lines'] as Map)['L1'] as Map)['kitchen'] = word(ready: at(18, 52));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        await tester.pump();
        expect(barColor(tester), PosColors.light.fired);
        expect(places(), before);
        expect(tester.takeException(), isNull);
        // the words and the button are in the bar: under the title, and before the bar's own buttons
        final bar = where(tester, find.byType(AppBar));
        final note = where(tester, byKey('ready-note'));
        final button = where(tester, wentOut);
        final buttons = before['the buttons']! as List<Rect>;
        expect(
          bar.contains(note.topLeft) && bar.contains(note.bottomRight - const Offset(1, 1)),
          isTrue,
          reason: '$note',
        );
        expect(bar.contains(button.topLeft) && bar.contains(button.bottomRight - const Offset(1, 1)), isTrue);
        expect(button.right <= buttons.first.left, isTrue, reason: '$button before ${buttons.first}');
        expect(button.left >= note.left, isTrue);
        expect(button.width, greaterThanOrEqualTo(40)); // a finger's worth

        // somebody carries it: the bar is as it was, and so is everything else
        await tester.tap(wentOut);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(barColor(tester), isNull);
        expect(wentOut, findsNothing);
        expect(byKey('ready-note'), findsNothing);
        expect(places(), before);
        await stop(tester);
      });

      testWidgets('on $name a to-go order has one line for texts and calls, and each fills its own place', (
        tester,
      ) async {
        late LiveHub live;
        final t = await pumpPats(
          tester,
          size: size,
          hub: (hub) => hub.textThreads = [], // a Twilio account, and nothing written yet
          client: (hub) => (live = LiveHub(hub)).client,
          settle: false,
        );
        t.api.live.start();
        live.hello();
        live.beats();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        Map<String, Rect> places() => {
          'Text': where(tester, byKey('text-strip')),
          'the calls': where(tester, byKey('calls-strip')),
          'the order under them': underLines(tester),
        };
        final before = places();
        // one line: the two stand side by side, the texts first
        expect(before['Text']!.top, before['the calls']!.top);
        expect(before['Text']!.bottom, before['the calls']!.bottom);
        expect(before['Text']!.right <= before['the calls']!.left, isTrue);
        expect(before['the calls']!.right, size.width);
        expect(find.text('Text Pat'), findsOneWidget);
        expect(byKey('calls-listen'), findsNothing); // its place is kept, with nothing in it yet

        // the call the order was taken on ends, and the phone server has its recording
        t.hub.calls!['o1'] = [Hub.recorded(first, today(18, 30), opened: true)];
        live.changed(topics: ['calls']);
        await tester.pumpAndSettle();
        expect(byKey('calls-listen'), findsOneWidget);
        expect(
          find.descendant(of: byKey('calls-listen'), matching: find.text(size.width < 600 ? '1' : '1 recorded call')),
          findsOneWidget,
        );
        expect(places(), before);

        // and Pat writes back
        t.hub.conversation(pat, name: 'Pat', unread: 1, [
          Hub.aText('t1', pat, 'Running 10 minutes late', atMs: at(18, 40)),
        ]);
        live.changed(topics: ['texts']);
        await tester.pumpAndSettle();
        expect(find.textContaining('New text: Running'), findsOneWidget);
        expect(places(), before);
        expect(tester.takeException(), isNull);

        // a tap on the calls' half opens the calls
        await tester.tap(byKey('calls-strip'));
        await tester.pumpAndSettle();
        expect(find.text('Recorded calls'), findsOneWidget);
        await stop(tester);
        live.close();
        t.api.dispose();
        await tester.pump();
      });
    }

    testWidgets('what a check reads as it opens comes up with it, in one step', (tester) async {
      // (the customer's note, their calls and their texts each used to drop in a moment after the check,
      // one after the other, and push the menu down each time)
      final t = await pumpPats(
        tester,
        size: const Size(390, 844),
        hub: (hub) => hub
          ..customers['7815550142'] = {
            'phone': '7815550142',
            'known': true,
            'name': 'Pat',
            'note': 'no MSG',
            'tags': ['Regular'],
            'orders': 3,
            'recent': <dynamic>[],
          }
          ..conversation(pat, name: 'Pat', [Hub.aText('t1', pat, 'On my way', atMs: at(18, 40))])
          ..calls!['o1'] = [Hub.recorded(first, today(18, 30), opened: true)],
        client: (hub) => slowWith(hub, const Duration(milliseconds: 120)),
        settle: false,
      );
      // frame by frame: the first one that has the order has its lines too
      Rect? drawn;
      for (var frame = 0; frame < 40 && drawn == null; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (find.byType(OrderDetails).evaluate().isNotEmpty) drawn = underLines(tester);
      }
      expect(drawn, isNotNull);
      expect(byKey('customer-note-strip'), findsOneWidget);
      expect(find.text('Customer note: no MSG'), findsOneWidget);
      expect(byKey('text-strip'), findsOneWidget);
      expect(byKey('calls-listen'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(underLines(tester), drawn); // and nothing came after it
      // each was asked for once
      for (final asked in ['GET /orders/o1/calls', 'GET /customers/lookup?phone=7815550142']) {
        expect(t.hub.requests.where((request) => request == asked).length, 1, reason: asked);
      }
      await stop(tester);
    });

    testWidgets('a hub that is slow to say what it knows of the customer is not waited for', (tester) async {
      final t = await pumpPats(
        tester,
        size: const Size(390, 844),
        hub: (hub) => hub.calls!['o1'] = [Hub.recorded(first, today(18, 30), opened: true)],
        client: (hub) => slowWith(hub, const Duration(milliseconds: 900)),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(OrderDetails), findsNothing); // the check waits a moment for its lines
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(find.byType(OrderDetails), findsOneWidget); // and no longer than that
      expect(byKey('calls-strip'), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('1 recorded call'), findsOneWidget); // its line comes when the hub says
      expect(t.hub.requests.where((request) => request == 'GET /orders/o1/calls').length, 1); // asked once
      await stop(tester);
    });

    testWidgets('what this screen sent stays on the check while its first read waits for its lines', (tester) async {
      // (a dish rung in a moment before the check is read is laid over the check by the outbox until a read
      // shows it: the wait for the lines may leave no gap between the two)
      await pumpPats(
        tester,
        size: const Size(1100, 800),
        hub: (hub) => hub.calls!['o1'] = [Hub.recorded(first, today(18, 30), opened: true)],
        client: (hub) => slowWith(hub, const Duration(milliseconds: 300)),
        before: (t) => t.outbox.add('o1', 'add_line', {'line_id': 'L9', 'item': 'Off-menu special', 'qty': 1}),
        settle: false,
      );
      for (var frame = 0; frame < 30; frame++) {
        expect(find.text('Off-menu special'), findsOneWidget, reason: 'frame $frame');
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(find.text('Off-menu special'), findsOneWidget);
      expect(find.text('1 recorded call'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a delivery\'s line is as tall with one line to say as with two', (tester) async {
      late LiveHub live;
      final t = await pumpPats(
        tester,
        size: const Size(390, 844),
        order: patsOrder(more: {'handover': 'delivery', 'address': '12 Elm St'}),
        hub: (_) {},
        client: (hub) => (live = LiveHub(hub)).client,
        settle: false,
      );
      t.api.live.start();
      live.hello();
      live.beats();
      await tester.pumpAndSettle();
      Map<String, Rect> places() => {
        'the line': where(tester, byKey('when-strip')),
        'the order under it': underLines(tester),
      };
      final before = places();
      expect(find.textContaining('12 Elm St'), findsOneWidget);
      // a driver takes it: the line says who and since when, which takes a second line on a phone
      (t.hub.orders.single['fields'] as Map<String, dynamic>).addAll({
        'stage': 'out',
        'driver': 'Wei',
        'driver_id': 's7',
        'out_at': at(18, 40),
      });
      live.changed(orders: ['o1']);
      await tester.pumpAndSettle();
      expect(find.textContaining('out with Wei since 6:40 PM'), findsOneWidget);
      expect(places(), before);
      expect(tester.takeException(), isNull);
      await stop(tester);
      live.close();
      t.api.dispose();
      await tester.pump();
    });
  });

  group('while the hub is not answering', () {
    for (final (name, size) in [('a Mac', const Size(1600, 900)), ('a tablet held upright', const Size(768, 1024))]) {
      testWidgets('the home screen on $name says so in its bar, and its list and buttons are where they were', (
        tester,
      ) async {
        final t = await terminal(tester);
        tester.view.physicalSize = size;
        t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
        await pumpOrdersOn(tester, t);
        Map<String, Rect> places() => {
          'the bar': where(tester, find.byType(HomeBar)),
          'the switch': where(tester, find.byType(ViewSwitch)),
          'find': where(tester, byKey('find-open')),
          'the list': where(tester, byKey('orders-list')),
          'the check': where(tester, find.text('Table A1')),
          'To go': where(tester, byKey('to-go')),
          'More': where(tester, byKey('home-more')),
          'the connection': where(tester, byKey('status')),
          'the name': where(tester, byKey('home-name')),
          'the device': where(tester, find.text('t1')),
          for (final quick in find.byType(HomePill).evaluate())
            '${quick.widget.key}': where(tester, find.byWidget(quick.widget)),
        };
        final before = places();
        expect(barColor(tester), isNull);
        expect(byKey('capture-note'), findsNothing);

        await capture(tester, t.api, on: true);
        expect(barColor(tester), trouble(tester));
        expect(places(), before);
        expect(find.byIcon(Icons.cloud_off), findsOneWidget);
        // The bar has room between the switch and its buttons on a wide screen: the words stand there, over
        // nothing. With no room for them the colour says it alone, and the red cloud opens the card.
        expect(byKey('capture-note'), size.width > 1200 ? findsOneWidget : findsNothing);
        if (size.width > 1200) {
          final note = where(tester, byKey('capture-note'));
          expect(
            tester.widget<Text>(byKey('capture-note')).data,
            isIn([captureWords, ...captureBriefer, captureShort]),
          );
          expect(note.left >= before['the switch']!.right, isTrue, reason: '$note');
          for (final MapEntry(key: name, value: at) in before.entries) {
            if (name != 'the bar') expect(note.overlaps(at), isFalse, reason: '$name at $at under $note');
          }
        }
        expect(tester.takeException(), isNull);

        await capture(tester, t.api, on: false);
        expect(barColor(tester), isNull);
        expect(byKey('capture-note'), findsNothing);
        expect(places(), before);
        await stop(tester);
      });
    }

    testWidgets('the floor map stays where it is too', (tester) async {
      final t = await pumpOrders(tester, []);
      await tester.tap(find.byTooltip('Floor map'));
      await tester.pumpAndSettle();
      Map<String, Rect> places() => {
        'Whole floor': where(tester, find.text('Whole floor')),
        'To go': where(tester, byKey('to-go')),
        'More': where(tester, byKey('home-more')),
      };
      final before = places();
      await capture(tester, t.api, on: true);
      expect(barColor(tester), trouble(tester));
      expect(places(), before);
      await capture(tester, t.api, on: false);
      expect(places(), before);
      await stop(tester);
    });

    testWidgets("a phone's home bar says it under the name, where the words fit, and nothing moves", (tester) async {
      for (final (width, fits) in [(430.0, true), (320.0, false)]) {
        final t = await terminal(tester);
        tester.view.physicalSize = Size(width, 844);
        t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
        t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
        await pumpOrdersOn(tester, t);
        Map<String, Rect> places() => {
          'the name': where(tester, byKey('home-name')),
          'find': where(tester, byKey('find-open')),
          'the check': where(tester, find.text('Table A1')),
          'To go': where(tester, byKey('to-go')),
          'More': where(tester, byKey('home-more')),
          'the connection': where(tester, byKey('status')),
        };
        final before = places();
        await capture(tester, t.api, on: true);
        expect(barColor(tester), trouble(tester), reason: '$width');
        expect(places(), before, reason: '$width');
        expect(byKey('capture-note'), fits ? findsOneWidget : findsNothing, reason: '$width');
        if (fits) {
          final note = where(tester, byKey('capture-note'));
          expect(tester.widget<Text>(byKey('capture-note')).data, captureShort);
          expect(note.top >= before['the name']!.bottom - 0.5 && note.bottom <= 56, isTrue, reason: '$note');
        }
        expect(tester.takeException(), isNull, reason: '$width');
        await capture(tester, t.api, on: false);
        expect(places(), before, reason: '$width');
        await stop(tester);
      }
    });

    for (final (name, size) in [('a tablet', const Size(1100, 800)), ('a phone', const Size(390, 844))]) {
      testWidgets('on $name a check says so under its title, and the check and the menu stay put', (tester) async {
        final t = await terminal(tester);
        tester.view.physicalSize = size;
        t.session.staff = const Staff(staffId: 's1', name: 'Amy', role: 'server', method: 'pin');
        t.hub.orders.add(table('o1', {'L1': line('Egg roll')}));
        await tester.pumpWidget(
          MaterialApp(
            home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
          ),
        );
        await tester.pumpAndSettle();
        final title = byKey('order-title');
        final body = find.descendant(of: find.byType(Scaffold), matching: find.byType(Column)).first;
        Map<String, Rect> places() => {
          'the title': where(tester, title),
          'the connection': where(tester, byKey('status')),
          'the screen under the bar': where(tester, body),
          if (size.width < 600) 'the tabs': where(tester, find.byType(TabBar)),
        };
        final before = places();
        expect(barColor(tester), isNull);
        expect(byKey('capture-note'), findsNothing);

        await capture(tester, t.api, on: true);
        expect(barColor(tester), trouble(tester));
        // (in full where the bar has the room, in fewer words beside a phone's four buttons)
        final said = tester.widget<Text>(byKey('capture-note')).data;
        expect(said, size.width < 600 ? isIn(captureBriefer) : isIn([captureWords, ...captureBriefer]));
        expect(places(), before);
        // the line is in the bar's own room, under the title
        final note = where(tester, byKey('capture-note'));
        expect(note.top >= before['the title']!.bottom - 0.5, isTrue, reason: '$note under ${before['the title']}');
        expect(note.bottom <= before['the screen under the bar']!.top, isTrue, reason: '$note in the bar');
        expect(tester.takeException(), isNull);

        await capture(tester, t.api, on: false);
        expect(barColor(tester), isNull);
        expect(byKey('capture-note'), findsNothing);
        expect(places(), before);
        await stop(tester);
      });
    }

    testWidgets('a list that may be behind says so in its bar, and its rows stay where they are', (tester) async {
      final t = await terminal(tester);
      t.hub.ahead = week();
      await tester.pumpWidget(
        MaterialApp(
          home: OrdersAheadScreen(api: t.api, onOpen: (_) async {}),
        ),
      );
      await tester.pumpAndSettle();
      Map<String, Rect> places() => {
        'the title': where(tester, find.text('Orders ahead')),
        'the list': where(tester, byKey('ahead-list')),
        'the first order': where(tester, byKey('ahead:c1')),
      };
      final before = places();
      expect(barColor(tester), isNull);

      t.hub.down = true;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(byKey('ahead-away')).data, awayWords);
      expect(barColor(tester), trouble(tester));
      expect(places(), before);

      t.hub.down = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(byKey('ahead-away'), findsNothing);
      expect(barColor(tester), isNull);
      expect(places(), before);
      await stop(tester);
    });

    for (final (name, size) in [('wide', const Size(1100, 800)), ('narrow', const Size(390, 844))]) {
      testWidgets('a $name kitchen screen says so beside its name, and no ticket moves', (tester) async {
        final t = await kitchen.pumpScreen(tester, size: size);
        final tickets = find.byWidgetPredicate((w) => '${w.key}'.contains('kitchen-ticket:'));
        List<Rect> places() => [
          where(tester, byKey('kitchen-title')),
          for (final ticket in tickets.evaluate()) where(tester, find.byWidget(ticket.widget)),
        ];
        final before = places();
        expect(before.length, greaterThan(2));
        expect(byKey('kitchen-count'), findsOneWidget);

        t.hub.down = true;
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(byKey('kitchen-away'), findsOneWidget);
        expect(byKey('kitchen-count'), findsNothing, reason: 'the words stand where the count stood');
        expect(places(), before);
        expect(tester.takeException(), isNull);

        t.hub.down = false;
        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(byKey('kitchen-away'), findsNothing);
        expect(places(), before);
        await kitchen.away(tester);
      });
    }
  });

  group('the bar that says it', () {
    testWidgets('keeps its title where it is, and fits the line into its own height at any text size', (tester) async {
      for (final scale in [1.0, 1.3, 1.6]) {
        for (final width in [320.0, 1100.0]) {
          tester.view
            ..physicalSize = Size(width, 600)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          Future<void> pump({required bool away}) => tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                appBar: AppBar(
                  title: BarTitle(
                    title: const Text('Deliveries', key: ValueKey('title')),
                    note: away ? awayWords : null,
                    noteKey: const ValueKey('note'),
                  ),
                  actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.refresh))],
                ),
                body: const Align(
                  alignment: Alignment.topLeft,
                  child: Text('First', key: ValueKey('first')),
                ),
              ),
            ),
          );
          await pump(away: false);
          final (title, first) = (where(tester, byKey('title')), where(tester, byKey('first')));
          await pump(away: true);
          final note = where(tester, byKey('note'));
          final why = 'at $scale on $width: $note under $title';
          expect((where(tester, byKey('title')), where(tester, byKey('first'))), (title, first), reason: why);
          expect(note.top >= title.bottom - 0.5 && note.bottom <= first.top + 0.5, isTrue, reason: why);
          expect(note.right <= width, isTrue, reason: why);
          expect(tester.takeException(), isNull, reason: why);
        }
      }
    });
  });
}
