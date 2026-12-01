import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/camera.dart';
import 'package:pos_app/face_signin.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/home_bar.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/orders_ahead_screen.dart';
import 'package:pos_app/screens/signin_screen.dart';
import 'package:pos_app/screens/time_clock_card.dart';
import 'package:pos_app/session.dart';

import 'catering_test.dart' show week;
import 'hub.dart';
import 'kitchen_screen_test.dart' as kitchen;
import 'pin_auto_test.dart' show Pad, pumpBox, pumpPad, tapKeys, terminalFor, type;
import 'time_clock_test.dart' show clockOn;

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

Color? barColor(WidgetTester tester) => tester.widget<AppBar>(find.byType(AppBar).last).backgroundColor;

Color trouble(WidgetTester tester) => Theme.of(tester.element(find.byType(Scaffold).last)).colorScheme.errorContainer;

/// No backend answers and orders are only taken down, or the hub answers again.
Future<void> capture(WidgetTester tester, PosApi api, {required bool on}) async {
  api.connection.value = on ? const Connection(capturing: true) : const Connection(endpoint: 'http://hub:8000');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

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
      final pad = Pad();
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

      // the hub's cable pulled: many words, which wrap on a phone
      pad.hub.down = true;
      await faces.tag('04:AA:BB');
      await tester.pump();
      expect(hint().length, greaterThan(40), reason: hint());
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
