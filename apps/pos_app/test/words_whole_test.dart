import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/phone.dart';
import 'package:pos_app/screens/bar_note.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/one_line.dart';
import 'package:pos_app/screens/order_screen.dart';
import 'package:pos_app/screens/phone_bar.dart';
import 'package:pos_app/screens/theme.dart';

import 'every_box.dart';
import 'every_look.dart';
import 'hub.dart';
import 'look_leftovers_test.dart' show device, key, phoneLarge, smallSide, smallUsual, tallWhole;
import 'phone_test.dart' show FakeStack, active;
import 'pin_no_hub_test.dart' show deviceLetters;
import 'print_layouts_look_test.dart' show reach, showLayouts;
import 'reading_nothing_failed_test.dart' show slowTerminal;
import 'why_not_read_test.dart' show Hubs, answer;

/// Words are whole on a phone whose type is set large, the common phone of somebody over forty: on every screen
/// and box none ends in "…", none is broken in the middle, and no number stands half under its unit
/// (docs/how-much-fits.md, "Words are whole"). The check's total on its tab, the number of who is calling and the
/// minutes of the quote times ("1!min") were not, on 28 December 2026.
///
/// Measured in the letters a device draws them in: a test's own are squares, twice as wide.
void main() {
  setUpAll(deviceLetters);

  for (final (look, also) in const <(Look, Map<String, String>)>[(phoneLarge, {}), (smallUsual, onTheSmallest)]) {
    testWidgets('every word of every screen and box is whole: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      final may = {...mayBeCut, ...also};
      final used = <String>{};
      final reports = <String>{};
      for (final scene in [...scenes, ...boxes]) {
        late Hub hub;
        final reported = await draw(
          tester,
          scene.filled((it) => hub = it),
          PosTheme.light(),
          look,
          drawn: () async {
            for (final (kind, words) in notWhole(tester)) {
              final known = may.keys.where((start) => words.startsWith(start)).firstOrNull;
              known == null ? (found[scene.name] ??= []).add('$kind: $words') : used.add(known);
            }
            if (_atTheEdge(tester) case final name?) (found[scene.name] ??= []).add('at the edge: $name');
          },
        );
        if (reported.isNotEmpty) (found[scene.name] ??= []).addAll(reported);
        if (!hub.requests.any((asked) => asked.startsWith('GET /reports/'))) continue;
        reports.add(scene.name);
        final sums = await _ofAMillion(tester, scene, look);
        if (sums.isNotEmpty) found['${scene.name}, with sums of a million'] = sums;
      }
      expect(found, isEmpty, reason: listed(found));
      expect(may.keys.toSet().difference(used), isEmpty, reason: 'what is whole now has no place in the table');
      expect(reports, containsAll(['Today', 'Sales', 'the day report', 'voids and comps', 'Guests']));
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  // A list builds only what it shows: the pages are measured down to their ends too, in a window as tall as they are.
  // On the smallest phone with large type words may end in dots, but none is broken in the middle there either, and
  // none is hidden where nothing says so. (On the printers' page they may not end in dots: a station's name is as long
  // as the restaurant types it.) A kitchen screen there has 130 beside a ticket's sign for the guest's name: a word of
  // eleven letters is wider.
  for (final (look, dots) in const <(Look, bool)>[
    ((name: 'phone with large type', size: Size(390, 6000), type: 1.3), false),
    ((name: 'the smallest phone with large type', size: Size(320, 6000), type: 1.3), true),
  ]) {
    testWidgets('every word further down a page is whole: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      for (final scene in scenes) {
        final reported = await draw(
          tester,
          scene,
          PosTheme.light(),
          look,
          drawn: () async {
            for (final (kind, words) in notWhole(tester)) {
              if (mayBeCut.keys.any(words.startsWith)) continue;
              if (dots && kind == 'cut' && scene.name != 'Printers') continue;
              if (dots && words == 'Maximiliana') continue;
              (found[scene.name] ??= []).add('$kind: $words');
            }
          },
        );
        if (reported.isNotEmpty) (found[scene.name] ??= []).addAll(reported);
      }
      expect(found, isEmpty, reason: listed(found));
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  // The questions and the small boxes, where a box has the least room there is: upright, and on its side, where a
  // question of three lines lost the last of them under its buttons without a word.
  for (final look in const <Look>[smallPhone, smallSide]) {
    testWidgets('every word of every question is whole: ${look.name}', (tester) async {
      final found = <String, List<String>>{};
      for (final scene in questions) {
        final reported = await draw(
          tester,
          scene,
          PosTheme.light(),
          look,
          drawn: () async {
            for (final (kind, words) in notWhole(tester, inside: find.byType(Dialog))) {
              if (mayBeCut.keys.any(words.startsWith)) continue;
              (found[scene.name] ??= []).add('$kind: $words');
            }
          },
        );
        if (reported.isNotEmpty) (found[scene.name] ??= []).addAll(reported);
      }
      expect(found, isEmpty, reason: listed(found));
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  // The rail has one width, however large the device's type is.
  for (final look in const <Look>[
    (name: 'tablet on its side with large type', size: Size(1180, 820), type: 1.3),
    (name: 'phone on its side with large type', size: Size(844, 390), type: 1.3),
  ]) {
    testWidgets('the name of every section is whole in the rail beside the settings: ${look.name}', (tester) async {
      final found = <String, List<(String, String)>>{};
      for (final name in ['Location', 'Settings', 'the list of reports']) {
        final reported = await draw(
          tester,
          scenes.singleWhere((it) => it.name == name),
          PosTheme.light(),
          look,
          drawn: () async {
            final sections = find.byWidgetPredicate(
              (it) => switch (it.key) {
                ValueKey<String>(:final value) => value.startsWith('settings-nav:'),
                _ => false,
              },
            );
            expect(sections, findsAtLeastNWidgets(4));
            found[name] = notWhole(tester, inside: sections);
          },
        );
        expect(reported, isEmpty);
      }
      expect(found, {'Location': isEmpty, 'Settings': isEmpty, 'the list of reports': isEmpty});
    });
  }

  // Where the menu is typed, on a tablet whose type is set large, and a dish's own page on the smallest phone, down to
  // its end: a dish whose price is typed when it is rung said "price typed w…", and the two names a dish has for the
  // kitchen were both "On the kitchen ticket, …".
  const picked = {
    "Category's station (Wok 1)": 'the line under the box says where it prints',
    "Dinner › Chef's specials": 'the list says it whole as it opens',
  };
  for (final (box, look) in const <(String, Look)>[
    ('every price', (name: 'tablet on its side', size: Size(1180, 820), type: 1.3)),
    ('every price', (name: 'tablet', size: Size(820, 1180), type: 1.3)),
    ('every cost', (name: 'tablet on its side', size: Size(1180, 820), type: 1.3)),
    ('every cost', (name: 'tablet', size: Size(820, 1180), type: 1.3)),
    ('a dish in the editor', (name: 'tablet on its side', size: Size(1180, 6000), type: 1.3)),
    ('a dish in the editor', (name: 'the smallest phone', size: Size(320, 6000), type: 1.3)),
  ]) {
    testWidgets('$box is whole with large type: ${look.name}', (tester) async {
      final found = <String>[];
      final reported = await draw(
        tester,
        boxes.singleWhere((it) => it.name == box),
        PosTheme.light(),
        look,
        drawn: () async {
          for (final (kind, words) in notWhole(tester)) {
            if (!picked.containsKey(words)) found.add('$kind: $words');
          }
        },
      );
      expect(reported, isEmpty);
      expect(found, isEmpty, reason: found.join('\n'));
    });
  }

  testWidgets('the button to the rules of a layout says all of it, open and shut', (tester) async {
    await showLayouts(tester, size: smallPhone.size, scale: smallPhone.type);
    final own = find.byWidgetPredicate(
      (it) => switch (it.key) {
        ValueKey<String>(:final value) => value.startsWith('profile:') && value != 'profile:ticket-default',
        _ => false,
      },
    );
    await reach(tester, own.first);
    await tester.tap(own.first);
    await tester.pumpAndSettle();
    final button = key('toggle-match-rules');
    for (final says in ['Edit when used', 'Hide when used']) {
      await reach(tester, button);
      expect(find.descendant(of: button, matching: find.text(says)), findsOneWidget);
      expect(notWhole(tester, inside: button), isEmpty);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
  });

  test('the name of a page is drawn smaller in its bar before it is cut', () {
    // (a plain Text in a bar is cut with dots as soon as the buttons beside it leave it too little room)
    final plain = RegExp(r'\bAppBar\([^()]*?\btitle:\s*(const\s+)?Text\(');
    expect([
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && plain.hasMatch(file.readAsStringSync())) file.path,
    ], isEmpty);
  });

  // The arrow back and four buttons leave the name 72 of 320; one with no button beside it ends before the edge.
  for (final scene in ['the menu editor', 'the floor editor', 'Ticket and bill layouts', 'food cost by category']) {
    testWidgets('the name in a bar is whole on the smallest phone with large type: $scene', (tester) async {
      final faults = <(String, String)>[];
      String? atTheEdge;
      final reported = await draw(
        tester,
        scenes.singleWhere((it) => it.name == scene),
        PosTheme.light(),
        smallPhone,
        drawn: () async {
          faults.addAll(notWhole(tester, inside: find.byType(AppBar)));
          atTheEdge = _atTheEdge(tester);
        },
      );
      expect(reported, isEmpty);
      expect(faults, isEmpty);
      expect(atTheEdge, isNull);
    });
  }

  // The line under a page's name that says why what it shows may be behind. The arrow back and four buttons leave it
  // the room of eight letters: the menu editor's said "The hu…", a check's "As read…".
  for (final hub in const [Hubs.away, Hubs.failing, Hubs.hourOver]) {
    testWidgets('what a bar says in trouble is whole on the smallest phone with large type: ${hub.name}', (
      tester,
    ) async {
      final found = <String, List<String>>{}, said = <String>{};
      device(tester, smallPhone);
      for (final scene in scenes) {
        if (scene.chinese) continue;
        final (t, slow) = await slowTerminal(tester, (_) => false);
        scene.fill?.call(t.hub);
        device(tester, smallPhone);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(scene.name),
            theme: PosTheme.light(),
            builder: (context, child) => HubLink(api: t.api, child: child!),
            onGenerateRoute: (_) => null,
            onGenerateInitialRoutes: (_) => [
              PosPageRoute<void>(builder: (_) => const SizedBox()),
              PosPageRoute<void>(builder: (_) => scene.screen(t)),
            ],
          ),
        );
        await rest(tester);
        await scene.then?.call(tester);
        slow
          ..away = ((_) => hub == Hubs.away)
          ..refuse = ((url) => answer(hub, url));
        final again = find.byIcon(Icons.refresh).hitTestable();
        if (again.evaluate().isNotEmpty) await tester.tap(again.first);
        for (var moment = 0; moment < 10; moment++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        for (final (kind, words) in notWhole(tester, inside: find.byType(BarTitle))) {
          if (!mayBeCut.keys.any(words.startsWith)) (found[scene.name] ??= []).add('$kind: $words');
        }
        for (final bar in tester.widgetList<BarTitle>(find.byType(BarTitle))) {
          if (bar.note != null && bar.noteColor == null) said.add(scene.name);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull, reason: scene.name);
      }
      expect(found, isEmpty, reason: listed(found));
      // (the menu editor asks for a new PIN itself)
      expect(said, containsAll(['Today', 'the day report', 'Sales', if (hub != Hubs.hourOver) 'the menu editor']));
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  // A number too wide for its box is not cut with dots, as words are: the box shows the end of it, and 15 minutes
  // read "5 min", or nothing of it beside its unit.
  group('A number of three digits is seen whole in the small box it is typed in', () {
    const typed = {
      'the to-go times': ['quote:counter', 'quote:delivery', 'quote:catering', 'big-minutes', 'preset:0', 'preset:3'],
      'the tables\' timers': ['timer-warn:sat', 'timer-late:sat', 'timer-late:fired'],
      'the kitchen screens': ['kitchen-warn', 'kitchen-late'],
    };
    for (final look in const <Look>[phone, phoneLarge, smallUsual, smallPhone, tabletUp]) {
      for (final MapEntry(key: scene, value: fields) in typed.entries) {
        testWidgets('$scene: ${look.name}', (tester) async {
          final faults = <(String, String)>[];
          final reported = await draw(
            tester,
            [...scenes, ...boxes].singleWhere((it) => it.name == scene),
            PosTheme.light(),
            look,
            drawn: () async {
              for (final field in fields) {
                await tester.ensureVisible(key(field));
                await tester.enterText(key(field), '120');
              }
              await tester.pump();
              faults.addAll(notWhole(tester).where((it) => it.$1 != 'cut'));
            },
          );
          expect(reported, isEmpty);
          expect(faults, isEmpty);
        });
      }
    }
  });

  group('The sum on a phone\'s Check tab', () {
    /// A check of three egg rolls that come to [total], on the tabs of a phone; where the tab says the sum and
    /// where the count stands beside it.
    Future<({String words, bool cut, Rect said, Rect count, Rect tab})> tabOf(
      WidgetTester tester,
      Look look,
      String total,
    ) async {
      final t = await terminal(tester);
      device(tester, look);
      t.hub.orders.add(table('o1', {'L1': line('Egg Roll')..['qty'] = 3}));
      t.hub.check = {
        'lines': [
          {'line_id': 'L1', 'item': 'Egg Roll', 'name': 'Egg Roll', 'qty': 3, 'total': total, 'discount': '0.00'},
        ],
        'subtotal': total,
        'tax_lines': const <dynamic>[],
        'tax': '0.00',
        'total': total,
        'due': total,
      };
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(total),
          theme: PosTheme.light(),
          home: OrderScreen(api: t.api, outbox: t.outbox, photos: t.photos, orderId: 'o1', session: t.session),
        ),
      );
      await tester.pumpAndSettle();
      final tab = find.byType(Tab).first;
      final sum = find.descendant(
        of: tab,
        matching: find.byWidgetPredicate((it) => it is RichText && it.text.toPlainText().contains(r'$')),
      );
      final drawn = tester.renderObject<RenderParagraph>(sum);
      final at = (
        words: drawn.text.toPlainText(),
        cut: drawn.didExceedMaxLines,
        said: tester.getRect(sum),
        count: tester.getRect(key('check-tab-count')),
        tab: tester.getRect(find.ancestor(of: tab, matching: find.byType(InkWell)).first),
      );
      await stop(tester);
      return at;
    }

    for (final look in const <Look>[phone, phoneLarge, smallUsual, smallPhone]) {
      testWidgets('is whole, however much it is: ${look.name}', (tester) async {
        for (final total in ['8.00', '348.00', '1383.67', '21383.67']) {
          final at = await tabOf(tester, look, total);
          expect(at.cut, isFalse, reason: total);
          expect(at.said.right, lessThanOrEqualTo(at.count.left), reason: total);
          expect(at.said.left, greaterThanOrEqualTo(at.tab.left), reason: total);
          expect(at.count.right, lessThanOrEqualTo(at.tab.right), reason: total);
        }
        expect((await tabOf(tester, look, '1383.67')).words, r'Check $1,383.67');
      });
    }

    testWidgets('it stands alone where it would be too small to read beside its word', (tester) async {
      expect((await tabOf(tester, phone, '21383.67')).words, r'Check $21,383.67');
      expect((await tabOf(tester, smallPhone, '21383.67')).words, r'$21,383.67');
    });

    for (final look in const <Look>[phone, phoneLarge, smallUsual, smallPhone]) {
      testWidgets('the count beside it stays where it is as dishes are rung: ${look.name}', (tester) async {
        final first = (await tabOf(tester, look, '8.00')).count;
        for (final total in ['48.50', '348.00', '999.99']) {
          expect((await tabOf(tester, look, total)).count, first, reason: total);
        }
      });
    }
  });

  group('The bar of a call', () {
    /// A call that was picked up, on [look], with every button the bar has.
    Future<(PhoneClient, void Function(Duration))> call(WidgetTester tester, Look look) async {
      var now = DateTime(2026, 11, 16, 18);
      final stack = FakeStack();
      final client = PhoneClient(stack, clock: () => now);
      addTearDown(client.dispose);
      device(tester, look);
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          builder: (context, child) => PhoneBar(client: client, onOrder: () {}, child: child!),
          home: const Scaffold(),
        ),
      );
      await client.apply(active);
      stack.events!
        ..registered()
        ..incomingCall('c1', number: '7815551234')
        ..callAccepted('c1');
      await tester.pump();
      return (client, (Duration by) => now = now.add(by));
    }

    const buttons = [Icons.shopping_bag_outlined, Icons.pause, Icons.call_end, Icons.more_horiz];

    for (final look in const <Look>[phone, phoneLarge, smallUsual, smallPhone, tabletUp]) {
      testWidgets('says who calls and for how long, whole and beside its four buttons: ${look.name}', (tester) async {
        await call(tester, look);
        expect(notWhole(tester), isEmpty);
        final number = tester.getRect(find.text('781 555 1234')), time = tester.getRect(find.text('0:00'));
        expect(number.height, greaterThanOrEqualTo(14 * look.type), reason: 'hardly smaller than it is with room');
        expect(number.overlaps(time), isFalse);
        final window = Offset.zero & look.size;
        for (final icon in buttons) {
          final button = tester.getRect(find.widgetWithIcon(IconButton, icon));
          expect(button.width, greaterThanOrEqualTo(44), reason: 'room for a finger');
          expect(button.overlaps(number) || button.overlaps(time), isFalse);
          expect(window.expandToInclude(button), window, reason: 'on the screen');
        }
      });

      testWidgets('a call put on hold, and one of an hour, move none of its buttons: ${look.name}', (tester) async {
        final (client, wait) = await call(tester, look);
        List<Rect> stand() => [for (final icon in buttons.skip(2)) tester.getRect(find.byIcon(icon))];
        final before = stand();
        client.toggleHold();
        await tester.pump();
        expect(find.text('On hold'), findsOneWidget);
        expect(notWhole(tester), isEmpty);
        expect(stand(), before);
        client.toggleHold();
        wait(const Duration(hours: 1, minutes: 2, seconds: 3));
        await tester.pump();
        expect(find.text('1:02:03'), findsOneWidget);
        expect(notWhole(tester), isEmpty);
        expect(stand(), before);
      });

      testWidgets('what is typed on its keypad is whole, and what stands there before: ${look.name}', (tester) async {
        final (client, _) = await call(tester, look);
        await tester.tap(find.byIcon(Icons.more_horiz));
        await tester.pump();
        expect(notWhole(tester), isEmpty);
        '17815551234'.split('').forEach(client.type);
        await tester.pump();
        expect(find.text('17815551234'), findsOneWidget);
        expect(notWhole(tester), isEmpty);
      });
    }
  });

  group('A line with no shorter words is drawn smaller before it is cut', () {
    const words = 'Food cost for each category';
    const style = TextStyle(fontFamily: 'Roboto', fontSize: 20, height: 1.4);

    /// The line in [room], or as wide as its words where that is null: its box, how much smaller its words are drawn,
    /// and whether they are cut.
    Future<({Size box, double drawn, bool cut})> lineIn(WidgetTester tester, double? room) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: room,
              child: const Row(
                children: [Flexible(child: OneLine(words, style: style))],
              ),
            ),
          ),
        ),
      );
      final text = find.text(words);
      return (
        box: tester.getSize(find.byType(OneLine)),
        drawn: tester.getRect(text).width / tester.getSize(text).width,
        cut: tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
      );
    }

    testWidgets('it is as any words are where there is room', (tester) async {
      final line = await lineIn(tester, null);
      await tester.pumpWidget(
        const MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: Text(words, style: style),
          ),
        ),
      );
      expect((line.box, line.drawn, line.cut), (tester.getSize(find.text(words)), 1.0, false));
    });

    testWidgets('smaller and whole where there is less, and as tall as before', (tester) async {
      final roomy = await lineIn(tester, null);
      final line = await lineIn(tester, roomy.box.width * 0.8);
      expect(line.cut, isFalse);
      expect(line.drawn, closeTo(0.8, 0.001));
      expect(line.box, Size(roomy.box.width * 0.8, roomy.box.height), reason: 'nothing under it moves');
    });

    testWidgets('its shorter form is said only where it would be cut', (tester) async {
      String said(double room) {
        final text = tester.widget<Text>(find.descendant(of: find.byType(OneLine), matching: find.bySubtype<Text>()));
        return text.data!;
      }

      final whole = (await lineIn(tester, null)).box.width;
      for (final (room, words) in [(whole * 0.75, words), (whole * 0.6, 'Food cost')]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: room,
                child: const OneLine('Food cost for each category', shorter: 'Food cost', style: style),
              ),
            ),
          ),
        );
        expect(said(room), words);
      }
    });

    testWidgets('no smaller than can be read: then it is cut', (tester) async {
      final roomy = await lineIn(tester, null);
      final line = await lineIn(tester, roomy.box.width * 0.4);
      expect(line.cut, isTrue);
      expect(line.drawn, closeTo(OneLine.least, 0.001));
      expect(line.box, Size(roomy.box.width * 0.4, roomy.box.height));
    });
  });

  testWidgets('What a chip is called is drawn smaller where the chip is too narrow for it, and never fades out', (
    tester,
  ) async {
    Future<Size> chip(double wide, Widget label) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PosTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: wide,
                child: ChoiceChip(label: label, selected: false),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester.getSize(find.byType(ChoiceChip));
    }

    const station = 'Cold dishes and sushi';
    final roomy = await chip(300, const OnAChip(station));
    expect(notWhole(tester), isEmpty);
    // (what a chip does with plain words)
    await chip(120, const Text(station));
    expect([for (final (kind, _) in notWhole(tester)) kind], ['hidden']);
    expect((await chip(120, const OnAChip(station))).height, roomy.height);
    expect(notWhole(tester), isEmpty);
    expect(tester.getRect(find.text(station)).width, lessThan(120));
  });

  group('What a small tile is called has two lines, and is drawn smaller before it is cut', () {
    const style = TextStyle(fontFamily: 'Roboto', fontSize: 14, height: 1.15);

    /// [words] on up to two lines, or [most] of them, in [room], in a tile that is [high] or as high as they ask: how
    /// large their letters are, how many lines they take, and whether they are cut or a word of them goes on in the
    /// next line.
    Future<({double size, int lines, bool cut, String? broken})> tile(
      WidgetTester tester,
      String words,
      double room, {
      double? high,
      int most = 2,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: room,
              height: high,
              child: FewLines(words, lines: most, style: style),
            ),
          ),
        ),
      );
      final drawn = tester.renderObject<RenderParagraph>(find.text(words));
      final all = drawn.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: words.length));
      return (
        size: drawn.text.style!.fontSize!,
        lines: {for (final box in all) box.top.round()}.length,
        cut: drawn.didExceedMaxLines,
        broken: _broken(drawn, words),
      );
    }

    testWidgets('it is as any words are where there is room', (tester) async {
      expect(await tile(tester, 'Guest changed their mind', 120), (size: 14.0, lines: 2, cut: false, broken: null));
      expect(await tile(tester, 'Quality', 120), (size: 14.0, lines: 1, cut: false, broken: null));
    });

    testWidgets('smaller where it would be cut, or a word broken', (tester) async {
      for (final (words, room) in const [('Guest changed their mind', 93.0), ('Complimentary', 80.0)]) {
        final it = await tile(tester, words, room);
        expect((it.cut, it.broken), (false, null), reason: words);
        expect(it.size, allOf(lessThan(14), greaterThan(14 * 0.7)), reason: words);
      }
    });

    testWidgets('at the end of its room where that is asked for, as a price stands', (tester) async {
      Future<double> right(TextAlign? align) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 84,
                child: FewLines('2.35', style: style, textAlign: align),
              ),
            ),
          ),
        );
        final drawn = tester.renderObject<RenderParagraph>(find.text('2.35'));
        return drawn.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 4)).last.right;
      }

      expect(await right(TextAlign.end), moreOrLessEquals(84, epsilon: 0.5));
      expect(await right(null), lessThan(60));
    });

    // (a line is 16 high here: two take 32, and at nine tenths of their size 29)
    testWidgets('smaller where the tile is too low for both lines', (tester) async {
      expect((await tile(tester, 'Guest changed their mind', 120, high: 32)).size, 14);
      final it = await tile(tester, 'Guest changed their mind', 120, high: 30);
      expect((it.cut, it.lines), (false, 2));
      expect(it.size, allOf(lessThan(14), greaterThan(14 * 0.7)));
    });

    testWidgets('no smaller than can be read: then it is cut', (tester) async {
      const words = 'Guest changed their mind about the dish and the soup';
      final it = await tile(tester, words, 80);
      expect((it.cut, it.lines), (true, 2));
      expect(it.size, closeTo(14 * OneLine.least, 0.001));
      // (and after as many lines as the tile has room for, not in the middle of one: a line is 11 high then)
      final low = await tile(tester, words, 80, high: 20);
      expect((low.cut, low.lines), (true, 1));
      expect(low.size, closeTo(14 * OneLine.least, 0.001));
    });

    testWidgets('a third line where it may have one, before its letters are smaller', (tester) async {
      const words = 'Bean Curd with Vegetable Soup (for two)';
      expect(await tile(tester, words, 104, most: 3), (size: 14.0, lines: 3, cut: false, broken: null));
      final two = await tile(tester, words, 104);
      expect((two.lines, two.size < 14), (2, true));
      // in a tile too low for three of them, smaller on three where two would have to be smaller still
      final low = await tile(tester, words, 104, high: 40, most: 3);
      expect((low.lines, low.cut), (3, false));
      expect(low.size, greaterThan(two.size));
    });
  });
}

/// What may be cut short on the smallest phone besides, whose type is the usual one.
const onTheSmallest = <String, String>{'Choice of rice': 'what heads each choice of a group: whole over all of them'};

/// What may be cut short, by how its words begin, and why.
const mayBeCut = {
  // the longest names there are, on a row, a tile, a tab or a ticket that has one line for them
  'Maximiliana Konstantinopolous-Featherstone': 'a guest of 42 letters, on a row of a list',
  'Text Maximiliana Konstantinopolous-Featherstone': 'the same guest, in the empty box a text is typed in',
  'Konstantinopolous': 'a word wider than a ticket is on a phone in the kitchen',
  'Loyalty reward on Crispy Aromatic Szechuan Peppercorn Chicken': 'a dish of 80 letters, on a row of a list',
  '1 × Crispy Aromatic Szechuan Peppercorn Chicken': 'the same dish',
  'Delivery · 1284 Massachusetts Avenue, Apartment 14B': 'an address of 80 letters with what to do at the door',
  'Dine-in · 38 dishes · Crispy Aromatic Szechuan Peppercorn Chicken': 'the same dish and another: which ticket it is',
  // the beginning of something that stands whole elsewhere
  'Running ten minutes late, please hold our table.': 'the last text of a guest: whole in their conversation',
  'New text: Could you hold it for ten more minutes please?': 'the same on an opened party, whose line opens it',
  'To Garcia: Hi Garcia, your table at China Sky is ready.': 'what a guest was texted just now: whole there too',
  '12 Main Street, Winchester, MA 01890': 'what an empty box goes by: whole in the line under it',
  'Add shrimp, Extra sauce, No MSG, Add scallops': 'the options of a group: whole on its own page',
  'Large · Bold · Inverted · center': 'how a piece of a layout is set: whole in its own box',
};

/// What is not whole of [scene], a report, where every sum the hub says is a million more: a year's. The sums at the
/// end of its rows stand under each other, in a column that was as wide as a day's sums are: a year's went on in the
/// next line in the middle of a number ("$1,234,56" and "7.89" under it). In a window as tall as the whole page: a
/// list builds only what it shows.
Future<List<String>> _ofAMillion(WidgetTester tester, Scene scene, Look look) async {
  final sum = RegExp(r'"(-?)(\d+\.\d\d)"');
  final found = <String>[];
  final reported = await draw(
    tester,
    scene.filled(
      (hub) => hub.retold = (path, body) => !path.startsWith('/reports/')
          ? body
          : body.replaceAllMapped(sum, (it) => '"${it[1]}${1000000 + double.parse(it[2]!)}"'),
    ),
    PosTheme.light(),
    (name: look.name, size: Size(look.size.width, 5000), type: look.type),
    drawn: () async {
      for (final (kind, words) in notWhole(tester)) {
        if (words.contains('1,00')) found.add('$kind: $words');
      }
    },
  );
  // (what the page says by its usual sums it does not say by these)
  return [...found, ...reported.where((it) => !it.startsWith('does not show'))];
}

/// The words on the screen that are not whole, and what is wrong with them: cut with dots, a word broken in the middle,
/// a number out of sight in its box, or words hidden under the edge of the place they have (nothing reports those: a
/// question in a box that is too low, a button's words that fade).
List<(String, String)> notWhole(WidgetTester tester, {Finder? inside}) {
  final faults = <(String, String)>[];
  void look(RenderObject object) {
    if (object is RenderParagraph && object.hasSize && object.text.style?.color?.a != 0 && _seen(object)) {
      final words = object.text.toPlainText();
      if (object.didExceedMaxLines) {
        faults.add(('cut', words));
      } else if (_broken(object, words) case final word?) {
        faults.add(('broken', word));
      } else if (!_aSign.hasMatch(words) && tallWhole(object) > object.size.height + 0.5) {
        faults.add(('hidden', words));
      }
    }
    if (object is RenderEditable && object.hasSize && object.maxLines == 1 && object.maxScrollExtent > 0) {
      final words = object.plainText;
      if (RegExp(r'^[\d.,:$%]+$').hasMatch(words)) faults.add(('out of sight', words));
    }
    object.visitChildren(look);
  }

  (inside == null ? tester.binding.renderViews : tester.renderObjectList(inside)).forEach(look);
  return faults;
}

/// An icon: one sign of the private use area, drawn in a square of its own that hides nothing of it.
final _aSign = RegExp('^[\u{E000}-\u{F8FF}\u{F0000}-\u{10FFFF}]\$', unicode: true);

/// The name in a bar that ends at the edge of the screen, or hardly before it; null while each stands clear of it.
String? _atTheEdge(WidgetTester tester) {
  final edge = tester.view.physicalSize.width / tester.view.devicePixelRatio - 12;
  final names = find.descendant(of: find.byType(AppBar), matching: find.byType(OneLine));
  for (final words in tester.renderObjectList<RenderParagraph>(
    find.descendant(of: names, matching: find.byType(RichText)),
  )) {
    if (words.localToGlobal(words.size.topRight(Offset.zero)).dx > edge) return words.text.toPlainText();
  }
  return null;
}

/// What stands together: anything with no space, no dash and no slash in it. (Chinese may go on after every sign.)
final _aWord = RegExp(r'[^\s\u200B\-–—/‑\u2E80-\u9FFF\uF900-\uFAFF\uFF00-\uFFEF\uFFFC]+');

/// A phone number as people read it: "781 555 1234", "(781) 555-0100". It is read, and dialled, in one go.
final _aNumber = RegExp(r'\(?\d{3}\)?[ -]\d{3}[ -]\d{4}');

/// A time of day, a date, a length of time and a way: "7:34 PM", "Nov 3", "1 h 5 min", "4.5 mi".
final _aTime = RegExp(
  r'\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s\d{1,2}(?:,\s\d{4})?\b'
  r'|\b\d{1,2}(?::\d\d)?\s(?:AM|PM)\b|\b\d+\sh\s\d+\smin\b|\b\d+\s(?:h|min|mi)\b',
);

/// The first word, phone number or time of [paragraph] that goes on in the next line; null while none does. (A number
/// that is wider than its whole line has to: a guest without a name is called by one, beside three things that keep
/// theirs.) And of words that take more than a line the first time that could: it only happens to stand whole here, and
/// with another name before it a line ends in it (`UnbrokenText`).
String? _broken(RenderParagraph paragraph, String words) {
  for (final word in [..._aWord.allMatches(words), ..._aNumber.allMatches(words), ..._aTime.allMatches(words)]) {
    final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end));
    if ({for (final box in boxes) box.top.round()}.length < 2) continue;
    final wide = boxes.fold(0.0, (sum, box) => sum + box.right - box.left);
    if (_aNumber.hasMatch(word[0]!) && wide > paragraph.constraints.maxWidth) continue;
    return word[0];
  }
  for (final time in _aTime.allMatches(words).where((it) => it[0]!.contains(' '))) {
    final its = paragraph.getBoxesForSelection(TextSelection(baseOffset: time.start, extentOffset: time.end)).first;
    if (paragraph.size.height > 1.6 * (its.bottom - its.top)) return '${time[0]}, which a line may break, in "$words"';
  }
  return null;
}

/// Whether [object] is drawn at all: what is kept laid out under another page, or for its room, says nothing.
bool _seen(RenderObject object) {
  for (RenderObject? at = object; at != null; at = at.parent) {
    if (at is RenderOffstage && at.offstage) return false;
    if (at is RenderOpacity && at.opacity == 0) return false;
    if (at.parent case final RenderIndexedStack stack) {
      var n = 0;
      for (var child = stack.firstChild; child != null && child != at; child = stack.childAfter(child)) {
        n++;
      }
      if (n != stack.index) return false;
    }
  }
  return true;
}
