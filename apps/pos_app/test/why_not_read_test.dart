import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart';
import 'package:pos_app/screens/bar_note.dart' show awayWords;
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/theme.dart';
import 'package:pos_app/words.dart' show sentence;

import 'every_look.dart';
import 'reading_nothing_failed_test.dart' show slowTerminal;

/// What a screen says when its hub did not give it (docs/one-look.md, "A place the hub could not fill"): what is
/// not there, and why, in one sentence each, the same on every screen.
///
/// Looked at on all of them on 2026-12-27: "The hub is not answering" was said in seven ways and mostly without
/// what was missing; a hub that failed on one report was said to be away on every screen; ten showed the program's
/// own word for a refusal ("sign_in"); and three lists called every refusal an outage.

/// What a hub gives instead of an answer. Its health is good in all of them.
enum Hubs { away, failing, refusing, old, hourOver }

http.Response? answer(Hubs hub, Uri url) => url.path == '/health'
    ? null
    : switch (hub) {
        Hubs.failing => http.Response('Internal Server Error', 500),
        Hubs.refusing => http.Response('{"detail": {"error": "busy", "message": "The database is busy."}}', 409),
        Hubs.old => http.Response('{"detail": "Not Found"}', 404),
        Hubs.hourOver => http.Response(
          '{"detail": {"error": "sign_in", "message": "sign in with a manager PIN"}}',
          401,
        ),
        Hubs.away => null,
      };

/// Opens [scene] on a hub that does what [now] says at every call: null while it answers.
Future<void> open(WidgetTester tester, Scene scene, Hubs? Function() now) async {
  final (t, slow) = await slowTerminal(tester, (_) => false);
  slow
    ..away = ((_) => now() == Hubs.away)
    ..refuse = ((url) => switch (now()) {
      null => null,
      final hub => answer(hub, url),
    });
  scene.fill?.call(t.hub);
  tester.view.physicalSize = tabletSide.size;
  await tester.pumpWidget(MaterialApp(key: ValueKey(scene.name), theme: PosTheme.light(), home: scene.screen(t)));
  await wait(tester, 4);
}

Future<void> wait(WidgetTester tester, int moments) async {
  for (var moment = 0; moment < moments; moment++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The screen is left, and nothing it had to do later is still to come.
Future<void> leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
}

/// Everything that is written on the screen.
List<String> written(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.bySubtype<Text>())) ?text.data ?? text.textSpan?.toPlainText(),
];

/// Every place of a screen that was not filled, and everything else written on it.
typedef Said = ({List<NotRead> places, List<String> rest});

/// Opens every screen of the app on such a hub, and hands over what each says.
Future<Map<String, Said>> everyScreen(WidgetTester tester, Hubs hub) async {
  final all = <String, Said>{};
  for (final scene in scenes) {
    if (scene.chinese) continue;
    await open(tester, scene, () => hub);
    final places = tester.widgetList<NotRead>(find.byType(NotRead)).toList();
    final words = {for (final place in places) place.words};
    all[scene.name] = (places: places, rest: [...written(tester).where((said) => !words.contains(said))]);
    await leave(tester);
  }
  return all;
}

ApiException failed({int? status, Map<String, dynamic>? detail, String message = hubAway}) =>
    ApiException(message, status: status, detail: detail);

/// A call the hub read and failed on, and one that is sent once and got no answer back, itself or by the door in
/// front of the hub.
final wentWrong = ApiException(hubFailed, faulted: true);
final tooLong = [ApiException(hubTookTooLong, unsure: true), ApiException(hubTookTooLong, status: 504, unsure: true)];

/// A save that the hub may have and gave no answer to. Sent again, it is done once.
final maybeSaved = ApiException(hubTookTooLong, unsure: true, again: true);

void main() {
  group('The words', () {
    test('what is not there, and why', () {
      expect(notRead(failed(), 'The menu'), 'The menu could not be read. The hub is not answering.');
      expect(notRead(failed(), 'The menu', said: true), 'The menu could not be read.', reason: 'the bar says the rest');
      expect(
        notRead(failed(message: clockLooksWrong), 'The menu'),
        "The menu could not be read. This device's date or time looks wrong.",
      );
      // a hub that is there and failed on this one thing: whoever read "not answering" went to look at the hub
      for (final said in [true, false]) {
        expect(
          notRead(wentWrong, 'The menu', said: said),
          'The menu could not be read. Something went wrong on the hub.',
        );
      }
      for (final err in tooLong) {
        expect(notRead(err, 'The menu'), 'The menu could not be read. The hub took too long to answer.');
      }
      const busy = {'error': 'busy', 'message': 'The database is busy.'};
      expect(
        notRead(failed(status: 409, message: 'busy', detail: busy), 'The menu'),
        'The menu could not be read. The hub said: The database is busy.',
      );
      expect(
        notRead(failed(status: 409, message: 'read_only', detail: {'error': 'read_only'}), 'The menu'),
        'The menu could not be read. The hub refused (read_only).',
      );
      // an answer the app cannot read, and a hub that knows no such thing
      for (final (status, message) in [(200, hubUnreadable), (404, 'Not Found'), (405, 'Method Not Allowed')]) {
        expect(
          notRead(failed(status: status, message: message), 'The menu'),
          'The menu could not be read. The hub and this app may be of different versions.',
        );
      }
      expect(
        notRead(failed(status: 404, message: 'gone', detail: {'error': 'gone'}), 'The menu'),
        'The menu could not be read. The hub refused (gone).',
      );
    });

    // A few of the hub's answers are a line of text and no more: "no such item" for a dish that was taken off the
    // menu since it was read. That hub is of no other version than the app.
    test('a line of text is what the hub said, and ends as a sentence does', () {
      ApiException line(int status, String words) => ApiException(words, status: status, said: words);
      expect(
        notRead(line(404, 'no such item'), 'This dish'),
        'This dish could not be read. The hub said: no such item.',
      );
      expect(whyNot(line(404, 'no such item')), 'no such item');
      expect(notRead(line(409, 'Not now.'), 'This dish'), 'This dish could not be read. The hub said: Not now.');
      expect(notRead(line(409, 'Now?'), 'This dish'), 'This dish could not be read. The hub said: Now?');
      // (the web framework's own lines, for a call the hub does not know)
      for (final (status, words) in [(404, 'Not Found'), (405, 'Method Not Allowed')]) {
        expect(whyNot(line(status, words)), 'The hub and this app may be of different versions.');
      }
      expect(unread(line(404, 'no such order'), 'The check', older: 'Update the hub.').older, isFalse);
      expect(unread(line(404, 'Not Found'), 'The check', older: 'Update the hub.').older, isTrue);
    });

    test('for a bar, why alone', () {
      expect(whyNot(failed()), 'The hub is not answering');
      expect(whyNot(wentWrong), 'Something went wrong on the hub');
      for (final err in tooLong) {
        expect(whyNot(err), 'The hub took too long to answer');
      }
      expect(whyNot(failed(status: 409, message: 'busy', detail: {'message': 'Not now.'})), 'Not now.');
      expect(whyNot(failed(status: 409, message: 'busy', detail: {'error': 'busy'})), 'The hub refused (busy).');
      // (nothing with it at all, and a call that the hub could not read: what is wrong with it, in the program's words)
      expect(whyNot(failed(status: 409, message: 'refused')), 'The hub refused.');
      final unread = ApiException('[{type: missing, loc: [body, seat]}]', status: 422, said: ['missing: body, seat']);
      expect(whyNot(unread), 'The hub and this app may be of different versions.');
    });

    test('a wall that asks every second is drawn again only for another reason than the one it says', () {
      expect(sameWhy(null, failed()), isFalse);
      expect(sameWhy(failed(), failed()), isTrue);
      expect(sameWhy(failed(), wentWrong), isFalse);
      expect(sameWhy(wentWrong, failed()), isFalse);
    });

    // Some 45 buttons said it each in words of its own, "The hub is not answering, so the list was not saved" and
    // "No hub answered, so it is not saved", and of a hub that was there and failed as well.
    test('the same words for what was lost and for what was refused are not the same: one is asked for again', () {
      const said = 'The texts could not be read. The hub is not answering.';
      expect(const Unread(said, lost: true), const Unread(said, lost: true));
      expect(const Unread(said, lost: true), isNot(const Unread(said)));
    });

    test('of a press that came to nothing: why, and what that leaves as it is', () {
      expect(notDone(failed(), 'nothing was saved'), 'The hub is not answering: nothing was saved.');
      expect(notDone(wentWrong, 'nothing was saved'), 'Something went wrong on the hub: nothing was saved.');
      expect(
        notDone(failed(message: clockLooksWrong), 'nothing was saved'),
        "This device's date or time looks wrong: nothing was saved.",
      );
      // what the hub refused, it says itself
      expect(
        notDone(failed(status: 409, message: 'taken', detail: {'message': 'That name is taken.'}), 'nothing was saved'),
        'That name is taken.',
      );
      expect(
        notDone(failed(status: 409, message: 'taken', detail: {'error': 'taken'}), 'nothing was saved'),
        'The hub refused (taken).',
      );
      // and one it may have done all the same is not said to have done nothing
      for (final err in tooLong) {
        expect(
          notDone(err, 'nothing was printed'),
          'The hub took too long to answer. It may be done all the same: look before trying again.',
        );
      }
      // Where pressing again does no harm, that is what to do: nobody has to look for a party on the list first.
      expect(
        notDone(maybeSaved, 'nothing was saved'),
        'The hub took too long to answer. It may be done all the same: try again to be sure.',
      );
      // (somebody added to the staff is refused the second time, for the first: there it is the list that says it)
      expect(
        notDone(maybeSaved, 'nothing was changed', look: true),
        'The hub took too long to answer. It may be done all the same: look before trying again.',
      );
      // and where one hub failed on it while another may have it
      expect(
        notDone(ApiException(hubFailed, faulted: true, unsure: true, again: true), 'nothing was saved'),
        'Something went wrong on the hub. It may be done all the same: try again to be sure.',
      );
    });

    test("the hub's words in a sentence of the app's: a capital first and a stop at the end", () {
      for (final (said, words) in [
        ('no such item', 'No such item.'),
        ('That name is taken.', 'That name is taken.'),
        ('Now?', 'Now?'),
        ('Look first!', 'Look first!'),
        ('and so on…', 'And so on…'),
        (' the card reader is busy ', 'The card reader is busy.'),
        ('', ''),
        (' ', ''),
      ]) {
        expect(sentence(said), words);
      }
    });

    test('of a page that stands on a PIN, or that a hub may be too old for', () {
      Unread page(ApiException err) => unread(err, 'The waste log', hour: 'Location', older: 'Update the hub.');
      for (final status in [401, 403]) {
        expect(
          page(failed(status: status, message: 'sign_in')).words,
          "The manager's hour here is over: go back and open Location again.",
        );
      }
      expect(
        unread(failed(status: 401, message: 'signed_out', detail: {'message': 'Sign in again.'}), 'The list').words,
        'The list could not be read. The hub said: Sign in again.',
      );
      final old = page(failed(status: 404, message: 'Not Found'));
      expect((old.words, old.older), ('Update the hub.', true));
      final gone = page(failed(status: 404, message: 'gone', detail: {'error': 'gone', 'message': 'It is gone.'}));
      expect((gone.words, gone.older), ('The waste log could not be read. The hub said: It is gone.', false));
      final away = page(failed());
      expect(
        (away.words, away.why),
        ('The waste log could not be read. The hub is not answering.', 'The hub is not answering'),
      );
    });
  });

  group('Every screen', () {
    /// What each screen says that is not [right]; [least] screens must have had something to say at all.
    void all(Map<String, Said> screens, {required bool Function(NotRead place) right, required int least}) {
      final odd = <String, List<String>>{};
      for (final MapEntry(key: name, value: said) in screens.entries) {
        final wrong = [
          for (final place in said.places)
            if (!right(place)) place.words,
        ];
        if (wrong.isNotEmpty) odd[name] = wrong;
      }
      expect(odd, isEmpty, reason: listed(odd));
      expect([
        for (final said in screens.values)
          if (said.places.isNotEmpty) said,
      ], hasLength(greaterThan(least)));
    }

    /// The screens that say in words that no hub answers, wherever on them, and how often.
    Map<String, int> away(Map<String, Said> screens) => {
      for (final MapEntry(key: name, value: said) in screens.entries)
        if (said.places.isNotEmpty)
          name: [
            ...said.rest,
            for (final place in said.places) place.words,
          ].where((words) => words.toLowerCase().contains('not answering')).length,
    };

    testWidgets('with no hub answering: what could not be read, and once that no hub answers', (tester) async {
      final screens = await everyScreen(tester, Hubs.away);
      final sentence = RegExp(r'^[A-Z].* could not be read\.( The hub is not answering\.| What you add is kept\.)?$');
      all(screens, right: (place) => !place.older && sentence.hasMatch(place.words), least: 30);
      final said = away(screens)..removeWhere((_, times) => times == 1);
      expect(said, isEmpty, reason: 'how often each says it, in its bar and its places together');
    });

    testWidgets('of a hub that failed on it: that something went wrong there, and not that it is away', (tester) async {
      final screens = await everyScreen(tester, Hubs.failing);
      all(
        screens,
        right: (place) => place.words.contains(' could not be read. Something went wrong on the hub.'),
        least: 30,
      );
      expect(away(screens)..removeWhere((_, times) => times == 0), isEmpty);
    });

    testWidgets('of a hub that would not: its own sentence, never the word of the program', (tester) async {
      final screens = await everyScreen(tester, Hubs.refusing);
      all(
        screens,
        right: (place) => place.words.endsWith(' could not be read. The hub said: The database is busy.'),
        least: 30,
      );
      expect(away(screens)..removeWhere((_, times) => times == 0), isEmpty);
    });

    testWidgets('of a hub from before it: the sign of an update wherever it says to update', (tester) async {
      final screens = await everyScreen(tester, Hubs.old);
      all(screens, right: (place) => place.older == place.words.contains(RegExp('[Uu]pdate (the hub|it)')), least: 30);
    });

    testWidgets("once the manager's hour is over: where to type the PIN again, or the hub's sentence", (tester) async {
      final screens = await everyScreen(tester, Hubs.hourOver);
      all(
        screens,
        right: (place) =>
            place.words.startsWith("The manager's hour here is over: go back and ") ||
            place.words.endsWith(' could not be read. The hub said: sign in with a manager PIN.'),
        least: 30,
      );
    });
  });

  // What was read stays on the screen while it cannot be read again, and the screen says why at its edge. The
  // kitchen's screens, the pickup board and the guest display said of a hub that failed that it was away.
  group('What stands on a screen already', () {
    // (what the edge says of each: a list's bar says of an outage alone what that means for the list)
    String bar(String why) => why == hubAway ? awayWords : why;
    final edges = <String, String Function(String why, String sentence)>{
      for (final list in [
        'the waitlist',
        'the reservations',
        'the deliveries',
        'the texts',
        'a conversation',
        'the print log',
        'orders ahead',
        'a prep list',
        'the runs',
      ])
        list: (why, _) => bar(why),
      'a kitchen screen': (why, _) => 'May be behind. $why',
      'the pickup board': (_, sentence) => 'This board may be behind. $sentence',
      'the guest display': (_, sentence) => sentence,
      'the guest display with an order': (_, sentence) => sentence,
    };

    for (final (hub, title, why, sentence) in [
      (Hubs.away, 'with no hub answering', hubAway, '$hubAway.'),
      (Hubs.failing, 'of a hub that failed on it', hubFailed, '$hubFailed.'),
      (Hubs.refusing, 'of a hub that would not', 'The database is busy.', 'The hub said: The database is busy.'),
    ]) {
      testWidgets('$title: why, at the edge of the screen', (tester) async {
        final said = <String, Object>{}, right = <String, Object>{};
        for (final MapEntry(key: name, value: words) in edges.entries) {
          Hubs? now;
          await open(tester, scenes.firstWhere((scene) => scene.name == name), () => now);
          final before = written(tester);
          now = hub;
          await wait(tester, 24);
          final fresh = [...written(tester)]..removeWhere(before.contains);
          final edge = words(why, sentence);
          right[name] = [edge];
          said[name] = [...fresh.where((said) => said == edge || said.contains(RegExp('hub|busy')))];
          await leave(tester);
        }
        expect(said, right);
      });
    }

    // (nothing that may be behind: nothing was read yet, and nobody is told that there is nothing to make)
    testWidgets('and a screen on the wall that was never filled says so as every place does', (tester) async {
      for (final (hub, why) in [(Hubs.away, '$hubAway.'), (Hubs.failing, '$hubFailed.')]) {
        await open(tester, scenes.firstWhere((scene) => scene.name == 'a kitchen screen'), () => hub);
        final edge = tester.widget<Text>(find.byKey(const ValueKey('kitchen-away'))).data;
        final middle = tester.widget<Text>(find.byKey(const ValueKey('kitchen-none'))).data;
        expect(
          (edge, middle),
          switch (hub) {
            Hubs.away => (hubAway, 'The tickets could not be read.'),
            _ => (hubFailed, 'The tickets could not be read. $why'),
          },
        );
        await leave(tester);

        await open(tester, scenes.firstWhere((scene) => scene.name == 'the pickup board'), () => hub);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('board-away'))).data,
          'The orders could not be read. $why',
        );
        await leave(tester);
      }
    });
  });

  // Written by hand on some 45 buttons, in five wordings, and none of them asked whether the hub was there.
  group('In the code of the app', () {
    /// The lines of the app's code, without what is remarked in it, as "file: line".
    Iterable<(String, String)> code(String folder) sync* {
      for (final file in Directory(folder).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        for (final line in file.readAsLinesSync()) {
          final words = line.trim();
          if (words.isNotEmpty && !words.startsWith('//')) yield (file.path, words);
        }
      }
    }

    test('why a hub did not do something is said by one function', () {
      final byHand = RegExp(
        r'hub is not answering|[Hh]ub did not answer|No hub answered|hub cannot be reached|nothing answered',
      );
      // the words themselves, and what a bar says of an outage for what stands under it
      const allowed = {
        'lib/api/transport.dart': 1,
        'lib/screens/bar_note.dart': 1,
        'lib/screens/waitlist_screen.dart': 1,
        'lib/screens/reservations_screen.dart': 1,
        // (of an hour that is over: why the hub's machine started it again)
        'lib/hub_machine.dart': 1,
      };
      final found = <String, List<String>>{};
      for (final (file, line) in code('lib')) {
        final literal = line.contains("'") || line.contains('"');
        if (literal && byHand.hasMatch(line.split(' // ').first)) (found[file] ??= []).add(line);
      }
      expect(
        {for (final MapEntry(key: file, value: lines) in found.entries) file: lines.length},
        allowed,
        reason: listed({...found}..removeWhere((file, lines) => lines.length == allowed[file])),
      );
    });

    // The cloud's card said "backend" nine times, to whoever stood at a table in an outage, and Settings asked for
    // "Backend addresses" while the bar said that no hub address was set.
    test('what answers is called the hub, as the staff calls it', () {
      final literal = RegExp(r'''(['"])(?:(?!\1).)*backend''', caseSensitive: false);
      final found = <String, List<String>>{};
      for (final (file, line) in code('lib')) {
        // (what a search in Settings also finds it by)
        if (literal.hasMatch(line.split(' // ').first) && !line.startsWith('also:')) (found[file] ??= []).add(line);
      }
      expect(found, isEmpty, reason: listed(found));
    });

    test('and no screen shows the word of the program in place of it', () {
      // (`whyNot` has the hub's sentence where there is one, and says of a bare word that it is the hub's)
      final word = RegExp(r'\berr(or)?\.message\b');
      final compared = RegExp(r'\berr(or)?\.message\b *[!=]=|clockRefusal\(err\.message|switch \(err\.message\)');
      final found = <String, List<String>>{};
      for (final (file, line) in code('lib')) {
        if (!file.startsWith('lib/screens/') && !const ['lib/session.dart', 'lib/face_signin.dart'].contains(file)) {
          continue;
        }
        if (word.hasMatch(line) && !compared.hasMatch(line)) (found[file] ??= []).add(line);
      }
      expect(found, isEmpty, reason: listed(found));
    });
  });
}
