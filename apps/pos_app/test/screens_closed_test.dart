// Screens and sheets closed while the hub's answer is on its way (audit of 2026-11-29, 3.2): the answer
// changes nothing on a screen that is gone, and a text box's controller goes with its dialog.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart' show GestureRecognizer;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/menu_editor.dart';
import 'package:pos_app/screens/menu_panel.dart' show EightySixDialog;
import 'package:pos_app/screens/settings_screen.dart';
import 'package:pos_app/settings.dart';
import 'package:pos_app/screens/theme.dart';

import 'counts_test.dart' show dish, size;
import 'every_look.dart' show scenes;
import 'floor_editor_test.dart' show key, pumpEditor, tapIn;
import 'hub.dart' show Near, Terminal, stop, terminal;
import 'leaks.dart';
import 'menu_editor_test.dart' show catalogJson;

void main() {
  final settings = Settings(device: 't1', endpoints: ['http://hub:8000']);

  /// A hub whose answers to POST wait for the gate.
  (PosApi, Completer<void>) slowHub({http.Response Function(http.Request request)? answers}) {
    final gate = Completer<void>();
    final api = PosApi(
      settings,
      client: MockClient((request) async {
        if (request.method == 'POST') await gate.future;
        return answers?.call(request) ?? http.Response('{}', 200);
      }),
    );
    return (api, gate);
  }

  group('the 86 sheet closed while the hub is asked', () {
    Future<Completer<void>> open(WidgetTester tester, {required String tap, String? typed}) async {
      final (api, gate) = slowHub();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EightySixDialog(api: api, entry: dish('DUCK', [size('DUCK:whole', left: 4)])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (typed != null) await tester.enterText(find.byKey(const ValueKey('left:DUCK:whole')), typed);
      await tester.tap(find.byKey(ValueKey(tap)));
      await tester.pump();
      await tester.pumpWidget(const MaterialApp(home: Scaffold())); // closed before the hub answered
      return gate;
    }

    testWidgets('after Stays out was tapped: the answer finds nothing to change', (tester) async {
      final gate = await open(tester, tap: 'stays:DUCK:whole');
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('after a number was set: the answer finds nothing to change', (tester) async {
      final gate = await open(tester, tap: 'left-set:DUCK:whole', typed: '9');
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  // An answer takes 300 ms here. The screen goes before its first ones, and with those on their way that the first ones
  // led it to ask for.
  group('a screen that is left', () {
    /// Those that were: the device each stood on, which goes on, and what the screen was made of.
    final gone = <(String, Terminal, List<WeakReference<State>>)>[];

    for (final scene in scenes.where((scene) => !scene.chinese)) {
      for (final after in const [100, 450]) {
        testWidgets('after $after ms changes nothing and leaves nothing behind: ${scene.name}', (tester) async {
          nobodyAtThePlugins(tester);
          final near = Near()..took = (_) => const Duration(milliseconds: 300);
          scene.fill?.call(near.hub);
          final t = await terminal(tester, near: near);
          final screen = scene.screen(t);
          final made = <WeakReference<State>>[];
          final left = await notDisposed<Object>(() async {
            made.addAll(
              await statesMade(() async {
                await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), home: screen));
                for (var at = 0; at < after; at += 50) {
                  await tester.pump(const Duration(milliseconds: 50));
                }
              }),
            );
            await stop(tester);
            for (var i = 0; i < 12; i++) {
              await tester.pump(const Duration(milliseconds: 250));
            }
          });
          gone.add(('${scene.name}, after $after ms', t, made));
          expect(tester.takeException(), isNull);
          expect([
            for (final it in left)
              if (it is TextEditingController ||
                  it is TextPainter ||
                  it is FocusNode ||
                  it is ScrollController ||
                  it is AnimationController ||
                  it is GestureRecognizer)
                it.runtimeType,
          ], isEmpty);
        });
      }
    }

    // A tablet runs for weeks. A listener that a screen left on the queue, the sign-in or the hub's feed holds all of
    // that screen, once for every time it was open, and is called at every tap.
    testWidgets('is held by nothing that goes on', (tester) async {
      // (Flutter itself holds the box that was typed in last)
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: TextField(autofocus: true))));
      await tester.pump();
      await stop(tester);
      collectGarbage();
      expect({
        for (final (name, _, made) in gone)
          if (heldStill(made) case final held when held.isNotEmpty) name: held,
      }, isEmpty);
      for (final (_, t, _) in gone) {
        t.api.dispose();
      }
    });
  });

  testWidgets('Settings left while a test print is on its way: the answer finds nothing to change', (tester) async {
    final (api, gate) = slowHub(
      answers: (request) => request.url.path == '/print/printers'
          ? http.Response(
              jsonEncode({
                'printers': [
                  {'name': 'kitchen', 'address': '10.27.1.50:9100', 'dialect': 'escpos'},
                ],
                'direct': true,
              }),
              200,
            )
          : http.Response('{}', request.method == 'POST' ? 200 : 404),
    );
    tester.view
      ..physicalSize = const Size(900, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(settings: settings, api: api),
      ),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Test print on every printer'));
    await tester.tap(find.text('Test print on every printer'));
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: Scaffold())); // left before the hub answered
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('the menu editor taken away while one of its dialogs is open', () {
    Future<void> openEditor(WidgetTester tester, {required bool shown}) async {
      final api = PosApi(
        settings,
        client: MockClient(
          (request) async => http.Response.bytes(
            utf8.encode(jsonEncode(catalogJson())),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: shown
              ? MenuEditorScreen(key: const ValueKey('editor'), api: api, settings: settings, token: 'tok')
              : const Scaffold(),
        ),
      );
    }

    testWidgets('New option group: a name given afterwards is given to nobody', (tester) async {
      await openEditor(tester, shown: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Option groups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New option group'));
      await tester.pumpAndSettle();
      // the screen behind the dialog goes (somebody else signed in, the screen went back to the pad)
      await openEditor(tester, shown: false);
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, 'Choice of rice');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    /// The editor on a hub that asks for a sign-in where [signedOut] says so.
    Future<void> openOn(WidgetTester tester, {String? token = 'tok', bool Function(http.Request)? signedOut}) async {
      final api = PosApi(
        settings,
        client: MockClient((request) async {
          if (signedOut?.call(request) ?? false) return http.Response('{"detail":{"error":"signed_out"}}', 401);
          final body = request.url.path == '/admin/menu' ? catalogJson() : <String, dynamic>{};
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
        }),
      );
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: MenuEditorScreen(key: const ValueKey('editor'), api: api, settings: settings, token: token),
        ),
      );
      // (not until all is still: the editor turns its wheel behind the PIN box while it waits for a sign-in)
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// The screen behind the PIN box goes, and then the PIN typed there turns out right.
    Future<void> goneThenSignedIn(WidgetTester tester) async {
      expect(find.byType(ManagerPinDialog), findsOneWidget);
      await openEditor(tester, shown: false);
      await tester.pump();
      tester.state<NavigatorState>(find.byType(Navigator)).pop('tok2');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'the screen that is gone was drawn again');
    }

    testWidgets('the PIN box it opens with: a sign-in afterwards reads the menu for nobody', (tester) async {
      await openOn(tester, token: null);
      await goneThenSignedIn(tester);
    });

    testWidgets('the PIN box after the hub asked for a sign-in again while the menu was read', (tester) async {
      await openOn(tester, signedOut: (request) => request.headers['authorization'] == 'Bearer tok');
      await goneThenSignedIn(tester);
    });

    testWidgets('the PIN box after the hub asked for a sign-in again at Save', (tester) async {
      await openOn(tester, signedOut: (request) => request.method != 'GET');
      await tester.tap(find.text("General Tso's Chicken"));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('GTC:quart/price')), '25.95');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save 1'));
      await tester.pumpAndSettle();
      await goneThenSignedIn(tester);
    });

    testWidgets('New dish: a dish made afterwards is made for nobody', (tester) async {
      await openEditor(tester, shown: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('New dish'));
      await tester.pumpAndSettle();
      await openEditor(tester, shown: false);
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'English name'), 'Scallion pancake');
      await tester.enterText(find.widgetWithText(TextField, 'Price'), '7.95');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Add')).onPressed, isNotNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  for (final renamed in [false, true]) {
    testWidgets('the floor editor taken away while a room is ${renamed ? 'renamed' : 'added'}: '
        'the name is given to nobody', (tester) async {
      final (_, state) = await pumpEditor(tester);
      await tapIn(tester, renamed ? 'room-name:${state.editor!.rooms.first.key}' : 'add-room');
      await tester.pumpAndSettle();
      // the screen behind the dialog goes (somebody else signed in, the screen went back to the pad)
      await tester.pumpWidget(MaterialApp(theme: PosTheme.light(), home: const Scaffold()));
      await tester.pump();
      await tester.enterText(key('room-name-field'), 'Patio');
      await tester.tap(key('room-name-ok'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'a plan that was let go of with its screen was drawn on');
      await stop(tester);
    });
  }

  testWidgets('the floor editor\'s room name box is let go of with its dialog, added or cancelled', (tester) async {
    final (_, _) = await pumpEditor(tester);
    final left = await notDisposed<TextEditingController>(() async {
      await tapIn(tester, 'add-room');
      await tester.pumpAndSettle();
      await tester.enterText(key('room-name-field'), 'Patio');
      await tester.tap(key('room-name-ok'));
      await tester.pumpAndSettle();
      await tapIn(tester, 'add-room');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
    expect(tester.takeException(), isNull);
    expect(find.text('Patio'), findsOneWidget);
    expect(left, isEmpty, reason: 'one controller left behind for every room named');
    await stop(tester);
  });
}
