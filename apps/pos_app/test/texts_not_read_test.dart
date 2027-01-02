import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/api.dart' show ApiException;
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/screens/not_read.dart';
import 'package:pos_app/screens/one_line.dart';
import 'package:pos_app/screens/texts_screen.dart';
import 'package:pos_app/screens/theme.dart';

import 'hub.dart';
import 'reading_nothing_failed_test.dart' show Slow, slowTerminal;
import 'text_files_test.dart' show carrying, contact, video;
import 'texts_test.dart' show at, dot, key, lee, listed, pat, twoConversations;

/// Texts that a hub does not give (docs/text-inbox.md, docs/one-look.md, "A place the hub could not fill"): a
/// conversation that was opened during an outage turned its reading mark for ever and nothing said why, and on an
/// order's own texts one answer that went wrong took the conversation and the words being typed off the screen.

const phone = Size(390, 844), desk = Size(1100, 800);

final reading = find.byType(ExpressiveLoadingIndicator);

Future<void> answered(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

/// The Texts screen of a hub with two conversations; with [only], Pat's alone, as an order opens it.
Future<(Terminal, Slow)> pumpTexts(WidgetTester tester, {Size size = phone, bool only = false, Uri? away}) async {
  final (t, slow) = await slowTerminal(tester, (url) => url.path.startsWith('/texts'));
  tester.view.physicalSize = size;
  twoConversations(t.hub);
  return (t, slow);
}

Future<void> open(WidgetTester tester, Terminal t, {bool only = false, String? number}) => tester.pumpWidget(
  MaterialApp(
    theme: PosTheme.light(),
    home: TextsScreen(
      api: t.api,
      staffId: 's1',
      device: 't1',
      open: only ? pat : number,
      openName: only ? 'Pat' : '',
      only: only,
      nowMs: () => t.hub.clockNow,
    ),
  ),
);

/// What a place that could not be filled says; empty where none stands on the screen.
List<String> notReadWords(WidgetTester tester) => [
  for (final place in tester.widgetList<NotRead>(find.byType(NotRead))) place.words,
];

/// A hub that is there and will not give what [path] asks for.
http.Response? Function(Uri) refusing(String path, {int status = 409, String words = 'Not now. Ask again later.'}) =>
    (url) => Uri.decodeComponent(url.path) == path
    ? http.Response('{"detail": {"error": "x", "message": "$words"}}', status)
    : null;

void main() {
  group('a conversation', () {
    for (final (name, size) in [('on a phone', phone), ('beside the list on a wide screen', desk)]) {
      testWidgets('opened while no hub answers says that it could not be read, $name, and comes by itself', (
        tester,
      ) async {
        final (t, slow) = await pumpTexts(tester, size: size);
        await open(tester, t);
        await answered(tester);
        expect(listed(tester), [lee, pat]);

        slow.away = (_) => true;
        await tester.tap(key('text-thread:$pat'));
        await answered(tester);
        expect(notReadWords(tester), ['This conversation could not be read.']);
        expect(reading, findsNothing);
        expect(tester.widget<Text>(key('texts-away')).data, startsWith('The hub is not answering'));
        expect(find.text('Try again'), findsOneWidget);

        // a press shows that it is asking, and the words are back when there is still no answer
        slow.hold();
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(notReadWords(tester), isEmpty);
        expect(reading, findsOneWidget);
        expect(key('texts-away'), findsOneWidget, reason: 'the bar stays as it is until the answer');
        slow.answer();
        await answered(tester);
        expect(notReadWords(tester), ['This conversation could not be read.']);

        slow.away = (_) => false;
        await tester.pump(const Duration(seconds: 3));
        await answered(tester);
        expect(notReadWords(tester), isEmpty);
        expect(find.text('Can I get two egg rolls for pickup?'), findsOneWidget);
        expect(key('texts-away'), findsNothing);
        await stop(tester);
      });
    }

    testWidgets('that was read before is there from the first frame, as it was read, with the hub away too', (
      tester,
    ) async {
      final (t, slow) = await pumpTexts(tester, size: desk);
      await open(tester, t);
      await answered(tester);
      await tester.tap(key('text-thread:$pat'));
      await answered(tester);
      await tester.tap(key('text-thread:$lee'));
      await answered(tester);
      expect(find.text('Can I get two egg rolls for pickup?'), findsNothing);

      slow.away = (_) => true;
      slow.hold();
      await tester.tap(key('text-thread:$pat'));
      await tester.pump();
      expect(find.text('Can I get two egg rolls for pickup?'), findsOneWidget);
      expect(reading, findsNothing);
      slow.answer();
      await answered(tester);
      expect(find.text('Can I get two egg rolls for pickup?'), findsOneWidget);
      expect(notReadWords(tester), isEmpty);
      expect(key('texts-away'), findsOneWidget);

      // and what came to it meanwhile is there once a hub answers
      t.hub.conversation(pat, name: 'Pat', [
        Hub.aText('t1', pat, 'Can I get two egg rolls for pickup?', atMs: at(15, 40)),
        Hub.aText('t9', pat, 'On my way', atMs: at(16, 2)),
      ]);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 3));
      await answered(tester);
      expect(find.descendant(of: key('text-thread'), matching: find.text('On my way')), findsOneWidget);
      await stop(tester);
    });

    testWidgets('that a hub will not give is said in its own words, and the list beside it goes on', (tester) async {
      final (t, slow) = await pumpTexts(tester, size: desk);
      await open(tester, t);
      await answered(tester);
      slow.refuse = refusing('/texts/with/$pat');
      await tester.tap(key('text-thread:$pat'));
      await answered(tester);
      expect(notReadWords(tester), ['This conversation could not be read. The hub said: Not now. Ask again later.']);
      expect(key('texts-away'), findsNothing, reason: 'a hub answers');

      // a third customer writes: the list is not held up by the one conversation
      t.hub.conversation('+17815550199', name: 'Sam', [
        Hub.aText('t7', '+17815550199', 'Are you open?', atMs: at(16, 2)),
      ]);
      await tester.pump(const Duration(seconds: 3));
      await answered(tester);
      expect(listed(tester), ['+17815550199', lee, pat]);
      await stop(tester);
    });

    testWidgets('of an order stays, and so does what is typed, when an answer goes wrong', (tester) async {
      final (t, slow) = await pumpTexts(tester);
      await open(tester, t, only: true);
      await answered(tester);
      await tester.enterText(key('text-box'), 'Your order is');
      await tester.pump();
      slow.refuse = refusing('/texts/with/$pat');
      await tester.pump(const Duration(seconds: 3));
      await answered(tester);
      expect(find.text('Can I get two egg rolls for pickup?'), findsOneWidget);
      expect(find.text('Your order is'), findsOneWidget);
      expect(tester.widget<Text>(key('texts-away')).data, 'Not now. Ask again later.');
      slow.refuse = (_) => null;
      await tester.pump(const Duration(seconds: 3));
      await answered(tester);
      expect(key('texts-away'), findsNothing);
      await stop(tester);
    });

    testWidgets("its title stays where it is when the hub goes away, with a name and without", (tester) async {
      for (final (number, title) in [(pat, 'Pat'), (lee, '781 555 0177')]) {
        final (t, slow) = await pumpTexts(tester);
        await open(tester, t);
        await answered(tester);
        await tester.tap(key('text-thread:$number'));
        await answered(tester);
        expect(tester.widget<OneLine>(key('text-thread-title')).words, title);
        final before = tester.getRect(key('text-thread-title'));
        slow.away = (_) => true;
        await tester.pump(const Duration(seconds: 3));
        await answered(tester);
        expect(key('texts-away'), findsOneWidget, reason: title);
        expect(tester.getRect(key('text-thread-title')), before, reason: title);
        await stop(tester);
      }
    });
  });

  testWidgets("on a tablet a customer's name comes over their number, and nothing under it steps down", (tester) async {
    final (t, slow) = await pumpTexts(tester, size: desk);
    slow.away = (url) => url.path.startsWith('/texts/with');
    await open(tester, t, number: pat);
    await answered(tester);
    String title() => tester.widget<OneLine>(key('text-thread-title')).words;
    expect(title(), '781 555 0142');
    final under = tester.getRect(key('text-thread-not-read')).top;
    slow.away = (_) => false;
    await tester.pump(const Duration(seconds: 3));
    await answered(tester);
    expect(title(), 'Pat');
    expect(tester.getRect(key('text-thread')).top, under);
    await stop(tester);
  });

  group('the words in the box', () {
    String box(WidgetTester tester) => tester.widget<TextField>(key('text-box')).controller!.text;

    testWidgets(
      'are kept with their conversation: another one has a box of its own, and they are there on the way back',
      (tester) async {
        final (t, _) = await pumpTexts(tester, size: desk);
        await open(tester, t);
        await answered(tester);
        await tester.tap(key('text-thread:$pat'));
        await answered(tester);
        await tester.enterText(key('text-box'), 'Your egg rolls');
        await tester.tap(key('text-thread:$lee'));
        await answered(tester);
        expect(box(tester), '');
        await tester.enterText(key('text-box'), 'Yes, at 7');
        await tester.tap(key('text-thread:$pat'));
        await answered(tester);
        expect(box(tester), 'Your egg rolls');
        await tester.tap(key('text-thread:$lee'));
        await answered(tester);
        expect(box(tester), 'Yes, at 7');
        await stop(tester);
      },
    );

    testWidgets('are typed in a box of one line, however long the name is that it asks for', (tester) async {
      final (t, _) = await pumpTexts(tester);
      t.hub.conversation(pat, name: 'Maximiliana Konstantinopolous-Featherstone', [
        Hub.aText('t1', pat, 'Can I get two egg rolls for pickup?', atMs: at(15, 40)),
      ]);
      await open(tester, t);
      await answered(tester);
      await tester.tap(key('text-thread:$lee'));
      await answered(tester);
      final short = tester.getSize(key('text-box'));
      await tester.binding.handlePopRoute(); // back to the list
      await answered(tester);
      await tester.tap(key('text-thread:$pat'));
      await answered(tester);
      expect(tester.getSize(key('text-box')), short);
      await stop(tester);
    });

    testWidgets('stay when a text sent from another conversation has gone out, which is no longer in its own box', (
      tester,
    ) async {
      final (t, slow) = await pumpTexts(tester, size: desk);
      await open(tester, t);
      await answered(tester);
      await tester.tap(key('text-thread:$pat'));
      await answered(tester);
      await tester.enterText(key('text-box'), 'Your egg rolls are ready');
      await tester.pump();
      slow.hold();
      await tester.tap(key('text-send'));
      await tester.pump();
      await tester.tap(key('text-thread:$lee'));
      await tester.pump(const Duration(milliseconds: 300));
      slow.answer();
      await answered(tester);
      await tester.enterText(key('text-box'), 'Yes, at 7');
      await answered(tester);
      expect(box(tester), 'Yes, at 7');
      await tester.tap(key('text-thread:$pat'));
      await answered(tester);
      expect(box(tester), '', reason: 'it went out');
      expect(find.text('Your egg rolls are ready'), findsOneWidget);
      await stop(tester);
    });

    testWidgets(
      'typed while a text to another customer is on its way are not wiped by its answer, and that one stays in '
      'its own box when it did not go',
      (tester) async {
        final (t, slow) = await pumpTexts(tester, size: desk);
        await open(tester, t);
        await answered(tester);
        // Lee's conversation was read before: its box is there at once
        await tester.tap(key('text-thread:$lee'));
        await answered(tester);
        await tester.tap(key('text-thread:$pat'));
        await answered(tester);
        await tester.enterText(key('text-box'), 'Your egg rolls are ready');
        await tester.pump();
        slow.hold();
        await tester.tap(key('text-send'));
        await tester.pump();
        await tester.tap(key('text-thread:$lee'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(key('text-box'), 'Yes, at 7');
        await tester.pump();
        slow.away = (_) => true;
        slow.answer();
        await answered(tester);
        expect(box(tester), 'Yes, at 7');
        expect(key('text-not-sent'), findsOneWidget);
        slow.away = (_) => false;
        await tester.tap(key('text-thread:$pat'));
        await answered(tester);
        expect(box(tester), 'Your egg rolls are ready', reason: '"it is still in the box"');
        await stop(tester);
      },
    );
  });

  // Each picture, file and link of a text is a call of its own. One that was lost on bad Wi-Fi said that it could not
  // be fetched for as long as Texts was open, whatever the Wi-Fi did since.
  group('what a text carries', () {
    /// Pat's conversation, opened while the calls that hold [lost] in their path are lost, with the hub there.
    Future<(Terminal, Slow)> opened(
      WidgetTester tester,
      String lost, {
      List<String> types = const [],
      List<String> links = const [],
      void Function(Hub hub)? and,
      http.Response? Function(Uri url)? refuse,
    }) async {
      final (t, slow) = await slowTerminal(tester, (url) => url.path.contains(lost));
      tester.view.physicalSize = phone;
      carrying(types, words: links.join(' '), links: links, and: and)(t.hub);
      if (refuse == null) {
        slow
          ..how =
              'Connection closed before full header was received' // cut on its way: that is no outage
          ..away = (url) => url.path.contains(lost);
      } else {
        slow.refuse = refuse;
      }
      await tester.pumpWidget(
        HubLink(
          api: t.api,
          child: MaterialApp(
            theme: PosTheme.light(),
            home: TextsScreen(
              api: t.api,
              staffId: 's1',
              device: 't1',
              open: pat,
              openName: 'Pat',
              only: true,
              nowMs: () => t.hub.clockNow,
            ),
          ),
        ),
      );
      await answered(tester);
      return (t, slow);
    }

    int asked(Terminal t, String path) => t.hub.requests.where((request) => request.contains(path)).length;

    const lost = 'The picture could not be fetched. Tap to try again.';
    final tile = key('text-picture:t1/0'), image = find.descendant(of: tile, matching: find.byType(Image));

    testWidgets('a picture that was lost on its way comes by itself, and nothing moves while it is asked for', (
      tester,
    ) async {
      final (t, slow) = await opened(
        tester,
        '/texts/picture',
        types: ['image/jpeg'],
        and: (hub) => hub.textPictures['t1/0'] = dot,
      );
      expect(find.text(lost), findsOneWidget);
      final stood = tester.getRect(tile);
      slow
        ..away = ((_) => false)
        ..hold();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text(lost), findsOneWidget, reason: 'what was said stays until there is something else to say');
      expect(tester.getRect(tile), stood);
      slow.answer();
      await answered(tester);
      expect(image, findsOneWidget);
      expect(find.text(lost), findsNothing);
      expect(asked(t, '/texts/picture/t1/0'), 1, reason: 'the lost ones never reached the hub');
      await stop(tester);
    });

    for (final (which, status) in [('nobody can fetch', 404), ('the hub fails on', 500)]) {
      testWidgets('a picture $which is asked for again by a tap, and not over and over', (tester) async {
        final (t, slow) = await opened(
          tester,
          '/texts/picture',
          types: ['image/jpeg'],
          refuse: refusing('/texts/picture/t1/0', status: status),
          and: (hub) => hub.textPictures['t1/0'] = dot,
        );
        expect(find.text(lost), findsOneWidget);
        var asks = 0;
        final no = slow.refuse;
        slow.refuse = (url) {
          if (url.path == '/texts/picture/t1/0') asks += 1;
          return no(url);
        };
        for (var second = 0; second < 40; second++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(asks, 0);
        await tester.tap(tile);
        await answered(tester);
        expect(asks, 1);
        expect(find.text(lost), findsOneWidget);
        slow.refuse = (_) => null; // the phone company has it now
        await tester.tap(tile);
        await answered(tester);
        expect(image, findsOneWidget);
        expect(asked(t, '/texts/picture/t1/0'), 1);
        await stop(tester);
      });
    }

    // It went by how the terminal's last call had ended, and that was another one's.
    testWidgets('and one that was refused is not taken for lost because another call was, in the same moment', (
      tester,
    ) async {
      final (t, slow) = await opened(
        tester,
        '/texts/picture',
        types: ['image/jpeg'],
        refuse: refusing('/texts/picture/t1/0', status: 404),
      );
      var asks = 0;
      final no = slow.refuse;
      slow
        ..how = 'Connection closed before full header was received'
        ..away = ((url) => url.path == '/health')
        ..refuse = (url) {
          if (url.path == '/texts/picture/t1/0') asks += 1;
          return no(url);
        }
        ..hold();
      await tester.tap(tile);
      await tester.pump();
      await expectLater(t.api.health(), throwsA(isA<ApiException>()));
      slow.answer();
      await answered(tester);
      expect(asks, 1);
      for (var second = 0; second < 10; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(asks, 1);
      expect(find.text(lost), findsOneWidget);
      await stop(tester);
    });

    testWidgets('what a file is comes by itself as well', (tester) async {
      final (_, slow) = await opened(
        tester,
        '/texts/card',
        types: ['text/vcard'],
        and: (hub) => hub.textCards['t1/0'] = contact,
      );
      expect(find.text('A contact. It could not be read. Tap to try again.'), findsOneWidget);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 2));
      await answered(tester);
      expect(key('text-contact:t1/0'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('and what a link leads to', (tester) async {
      final (_, slow) = await opened(
        tester,
        '/texts/link',
        links: ['https://youtu.be/abc123'],
        and: (hub) => hub.textLinks['t1/0'] = video,
      );
      expect(key('text-link:t1/0'), findsNothing);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 2));
      await answered(tester);
      expect(key('text-link:t1/0'), findsOneWidget);
      await stop(tester);
    });

    testWidgets("a PDF's first page that was lost keeps its room until it comes by itself", (tester) async {
      final (_, slow) = await opened(
        tester,
        '/texts/picture',
        types: ['application/pdf'],
        and: (hub) {
          hub.textCards['t1/0'] = {'is': 'pages', 'pages': 2, 'more': 0};
          hub.textMade['t1/0/page'] = dot;
        },
      );
      final pages = key('text-pages:t1/0'), stood = tester.getSize(pages);
      expect(find.text('PDF · 2 pages'), findsOneWidget);
      expect(stood.height, greaterThan(stood.width), reason: 'the room of the page, over the words');
      expect(find.descendant(of: pages, matching: find.byType(Image)), findsNothing);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 2));
      await answered(tester);
      expect(find.descendant(of: pages, matching: find.byType(Image)), findsOneWidget);
      expect(tester.getSize(pages), stood);
      await stop(tester);
    });

    testWidgets("a video's still that was lost comes by itself", (tester) async {
      final (_, slow) = await opened(
        tester,
        '/texts/picture',
        types: ['video/3gpp'],
        and: (hub) {
          hub.textCards['t1/0'] = {'is': 'video', 'seconds': 12.4};
          hub.textMade['t1/0/still'] = dot;
        },
      );
      final video = key('text-video:t1/0'), stood = tester.getSize(video);
      final still = find.descendant(of: video, matching: find.byType(Image));
      expect(still, findsNothing);
      slow.away = (_) => false;
      await tester.pump(const Duration(seconds: 2));
      await answered(tester);
      expect(still, findsOneWidget);
      expect(tester.getSize(video), stood);
      await stop(tester);
    });

    // Both said "The hub could not make this playable" of a hub that nobody had reached.
    for (final (what, type, card, press, said) in const [
      ('a sound', 'audio/amr', {'is': 'sound', 'seconds': 7.2}, 'text-sound-play:t1/0', 'text-sound-failed:t1/0'),
      ('a video', 'video/3gpp', {'is': 'video', 'seconds': 12.4}, 'text-video-play:t1/0', 'text-video-said:t1/0'),
    ]) {
      testWidgets('$what that is lost as somebody plays it says why, and the next tap asks again', (tester) async {
        final (t, slow) = await opened(
          tester,
          '/texts/picture',
          types: [type],
          and: (hub) => hub.textCards['t1/0'] = card,
        );
        String words() => tester.widget<Text>(key(said)).data!;
        await tester.tap(key(press));
        await answered(tester);
        expect(words(), 'It could not be read. The hub took too long to answer. Tap to try again.');
        expect(find.byType(CircularProgressIndicator), findsNothing);
        slow.away = (_) => false;
        await tester.tap(key(press));
        await answered(tester);
        expect(words(), startsWith('The hub could not make this '), reason: 'it was asked, and this one has none');
        expect(t.hub.textFileAsks.where((ask) => ask.startsWith(what.split(' ').last)), hasLength(1));
        await stop(tester);
      });
    }

    // The card blinked: with every letter typed, and every answer of the hub, the page was asked for once more.
    testWidgets('and one the hub cannot make is asked for once, however often the texts are drawn', (tester) async {
      var asks = 0;
      await opened(
        tester,
        '/texts/picture',
        types: ['application/pdf'],
        refuse: (url) {
          if (url.path == '/texts/picture/t1/0') asks += 1;
          return refusing('/texts/picture/t1/0')(url);
        },
        and: (hub) => hub.textCards['t1/0'] = {'is': 'pages', 'pages': 2, 'more': 0},
      );
      expect(asks, 1);
      final pages = key('text-pages:t1/0'), stood = tester.getSize(pages);
      expect(stood.height, lessThan(80), reason: 'the words alone, and no empty page over them');
      for (var letter = 1; letter < 12; letter++) {
        await tester.enterText(find.byType(TextField).last, 'On our way'.padRight(letter + 10, '!'));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.getSize(pages), stood);
      }
      expect(asks, 1);
      await stop(tester);
    });
  });

  group('the list', () {
    testWidgets('that was never read says so, with Try again, and comes by itself', (tester) async {
      final (t, slow) = await pumpTexts(tester);
      slow.away = (_) => true;
      await open(tester, t);
      await answered(tester);
      expect(notReadWords(tester), ['The texts could not be read.']);
      expect(tester.widget<Text>(key('texts-away')).data, 'The hub is not answering');
      slow.away = (_) => false;
      await tester.tap(find.text('Try again'));
      await answered(tester);
      expect(notReadWords(tester), isEmpty);
      expect(listed(tester), [lee, pat]);
      await stop(tester);
    });

    testWidgets('that a person may not read, and that a hub is too old for, says who can change it: no Try again', (
      tester,
    ) async {
      for (final (status, words) in [
        (403, 'You may not read the texts here. A manager changes that under Location › Who may do what.'),
        (404, 'This hub is older than texts with customers. Update the hub for them.'),
      ]) {
        final (t, slow) = await pumpTexts(tester);
        slow.refuse = refusing('/texts', status: status, words: 'No.');
        await open(tester, t);
        await answered(tester);
        expect(notReadWords(tester), [words]);
        expect(find.text('Try again'), findsNothing);
        await stop(tester);
      }
    });

    testWidgets('that a person may not read them any more takes away what a search had found as well', (tester) async {
      final (t, slow) = await pumpTexts(tester);
      await open(tester, t);
      await answered(tester);
      await tester.enterText(key('texts-find'), 'egg rolls');
      await tester.pump(const Duration(milliseconds: 400));
      await answered(tester);
      expect(listed(tester), [pat]);
      slow.refuse = refusing('/texts', status: 403, words: 'No.');
      await tester.pump(const Duration(seconds: 3));
      await answered(tester);
      expect(listed(tester), isEmpty);
      expect(notReadWords(tester), [
        'You may not read the texts here. A manager changes that under Location › Who may do what.',
      ]);
      await stop(tester);
    });

    testWidgets('stays as it was read when an answer goes wrong, and the bar says it without moving its title', (
      tester,
    ) async {
      final (t, slow) = await pumpTexts(tester);
      await open(tester, t);
      await answered(tester);
      final before = tester.getRect(find.text('Texts'));
      slow.refuse = refusing('/texts');
      await tester.pump(const Duration(seconds: 3));
      await answered(tester);
      expect(listed(tester), [lee, pat]);
      expect(tester.widget<Text>(key('texts-away')).data, 'Not now. Ask again later.');
      expect(tester.getRect(find.text('Texts')), before);
      await stop(tester);
    });
  });
}
