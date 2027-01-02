import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pos_app/screens/expressive.dart';
import 'package:pos_app/setting_search.dart';
import 'package:pos_app/text_files.dart';
import 'package:pos_app/texts.dart';

import 'calls_test.dart' show FakePlayer;
import 'coursing_test.dart' show pumpLocation;
import 'hub.dart';
import 'location_rows.dart';
import 'texts_test.dart' show at, dot, key, lee, pat, pumpTexts, tapKey;

/// What a text carries besides pictures, and what its links lead to (docs/text-inbox.md, "What a text can
/// carry" and "Links in a text"). The owner, 2026-11-30: "implement playback of attached audio/amr files,
/// thumbnails/preview of map links, youtube, etc. Basically enable the text messaging accept and render
/// most modern attachment types."
///
/// - A voice clip plays in the conversation, one at a time; a video plays over the screen.
/// - A contact, a place, an invitation, a text file and a PDF are read out, not just named.
/// - A link in a text gets a card of what it leads to: a video, a place with its small map, a page.
/// - The hub sorts, reads and converts every file and looks at every link; these tests are about the screens.
/// - A manager turns the looking at links, and the maps, off under Location.

/// Stands in for the device's browser and maps: keeps what it was asked to open.
class Opener {
  Opener({this.opens = true});

  bool opens;
  final asked = <Uri>[];

  Future<bool> call(Uri link) async {
    asked.add(link);
    return opens;
  }
}

/// Stands in for the video over the screen: keeps what it was handed.
class Shower {
  final shown = <List<int>>[];

  Future<void> call(BuildContext context, Uint8List mp4) async => shown.add(mp4);
}

/// One text from Pat that carries [types], with [words].
void Function(Hub hub) carrying(
  List<String> types, {
  String words = '',
  List<String> links = const [],
  void Function(Hub hub)? and,
}) => (hub) {
  hub.conversation(pat, name: 'Pat', [
    Hub.aText(
      't1',
      pat,
      words,
      atMs: at(15, 40),
      channel: types.isEmpty ? 'sms' : 'mms',
      pictures: types,
      links: links,
    ),
  ]);
  and?.call(hub);
};

const contact = {
  'is': 'contact',
  'name': 'Dana Lee',
  'org': 'Lee Catering',
  'phones': [
    {'number': '+1 (781) 555-0177', 'label': 'mobile'},
    {'number': '781-555-0188', 'label': 'work'},
  ],
  'emails': ['dana@example.com'],
  'address': '12 Main St, Suite 4, Winchester, MA 01890',
  'url': '',
  'note': 'Call before 3 pm',
  'more': 0,
};

const place = {
  'is': 'place',
  'name': 'Current Location',
  'address': '',
  'lat': 42.4525,
  'lng': -71.137,
  'url': 'https://maps.apple.com/?ll=42.452500,-71.137000&q=42.452500,-71.137000',
  'more': 0,
};

const video = {
  'is': 'video',
  'url': 'https://youtu.be/abc123',
  'host': 'youtu.be',
  'site': 'YouTube',
  'title': 'How we fold dumplings',
  'about': '',
  'by': 'China Sky Kitchen',
  'image': true,
};

String lengthOf(WidgetTester tester, String id) => tester.widget<Text>(key('text-sound-length:$id')).data!;
String? playTip(WidgetTester tester, String id) => tester.widget<IconButton>(key('text-sound-play:$id')).tooltip;

void main() {
  group('the words', () {
    test('a file is sorted by what the hub calls it; a hub from before the kinds knows pictures and files', () {
      expect(TextPicture.fromJson(const {'n': 0, 'type': 'audio/amr', 'image': false, 'kind': 'sound'}).kind, 'sound');
      expect(TextPicture.fromJson(const {'n': 0, 'type': 'image/png', 'image': true}).kind, FileKind.picture);
      expect(TextPicture.fromJson(const {'n': 0, 'type': 'audio/amr', 'image': false}).kind, FileKind.file);
    });

    test("a conversation's line says what the last text carried", () {
      expect(filesWords(const [], 1), 'A picture', reason: 'as a hub from before the kinds always said');
      expect(filesWords(const [], 3), '3 pictures');
      expect(filesWords(const ['picture'], 1), 'A picture');
      expect(filesWords(const ['sound'], 1), 'An audio clip');
      expect(filesWords(const ['video', 'video'], 2), '2 videos');
      expect(filesWords(const ['card'], 1), 'A contact');
      expect(filesWords(const ['invite'], 1), 'An invitation');
      expect(filesWords(const ['pages'], 1), 'A PDF');
      expect(filesWords(const ['words'], 1), 'A text file');
      expect(filesWords(const ['file'], 1), 'A file');
      expect(filesWords(const ['picture', 'sound'], 2), '2 attachments');
      expect(filesWords(const ['picture'], 3), '3 attachments', reason: 'two are still coming: nobody knows what');
      expect(lastWords(const TextLast(inbound: true, picturesN: 1, kinds: ['sound'])), 'An audio clip');
      expect(lastWords(const TextLast(picturesN: 2, kinds: ['pages', 'pages'], state: 'delivered')), 'You: 2 PDFs');
    });

    test('how long a clip runs', () {
      expect(clipLength(const Duration(seconds: 7)), '0:07');
      expect(clipLength(const Duration(seconds: 151)), '2:31');
      expect(clipLength(const Duration(seconds: 3725)), '1:02:05');
      expect(clipSaid(7.2), const Duration(milliseconds: 7200));
      expect(clipSaid(null), isNull);
      expect(clipSaid(0), isNull);
    });

    test('a card as the hub read it: `more` is other contacts, cut words, or further pages', () {
      final dana = TextCard.fromJson({...contact, 'more': 2});
      expect((dana.isContact, dana.name, dana.org, dana.others), (true, 'Dana Lee', 'Lee Catering', 2));
      expect(
        [for (final phone in dana.phones) cardPhoneWords(phone)],
        ['781 555 0177 · mobile', '781 555 0188 · work'],
      );
      expect((dana.more, dana.morePages), (false, 0));

      final here = TextCard.fromJson(place);
      expect((here.isPlace, here.located, here.lat, here.lng), (true, true, 42.4525, -71.137));

      final words = TextCard.fromJson(const {'is': 'words', 'words': 'Order for Friday', 'more': true});
      expect((words.isWords, words.words, words.more, words.others), (true, 'Order for Friday', true, 0));

      final pages = TextCard.fromJson(const {'is': 'pages', 'pages': 10, 'more': 4});
      expect((pages.isPages, pagesWords(pages)), (true, 'PDF · the first 10 of 14 pages'));
      expect(pagesWords(const TextCard(what: 'pages', pages: 1)), 'PDF · 1 page');
      expect(pagesWords(const TextCard(what: 'pages', pages: 3)), 'PDF · 3 pages');

      final sound = TextCard.fromJson(const {'is': 'sound', 'seconds': 7.2});
      expect((sound.isSound, sound.seconds), (true, 7.2));
      expect(TextCard.fromJson(const {}).what, 'file', reason: 'what the hub does not name is not opened');
    });

    test('when an invitation is', () {
      final now = DateTime(2026, 11, 16, 16, 2);
      TextCard invite(DateTime from, [DateTime? to, bool allDay = false]) => TextCard(
        what: 'invite',
        startsMs: from.millisecondsSinceEpoch,
        endsMs: to?.millisecondsSinceEpoch,
        allDay: allDay,
      );
      expect(
        inviteWhen(invite(DateTime(2026, 11, 16, 18), DateTime(2026, 11, 16, 21)), now),
        'today, 6:00 PM to 9:00 PM',
      );
      expect(inviteWhen(invite(DateTime(2026, 11, 16, 18)), now), 'today, 6:00 PM');
      expect(inviteWhen(const TextCard(what: 'invite'), now), '');
      // one that ends another day says when it starts and leaves the rest to its words
      final late = inviteWhen(invite(DateTime(2026, 11, 16, 22), DateTime(2026, 11, 17, 1)), now);
      expect(late, 'today, 10:00 PM');
      final whole = inviteWhen(invite(DateTime(2026, 11, 16), DateTime(2026, 11, 17), true), now);
      expect(whole, 'today');
    });

    test('a link: its heading, its second line, and where it leads', () {
      final clip = LinkPreview.fromJson(video);
      expect(
        (clip.isVideo, clip.heading, clip.detail, clip.from),
        (true, 'How we fold dumplings', 'China Sky Kitchen', 'YouTube · youtu.be'),
      );

      const page = LinkPreview(what: 'page', host: 'example.com', site: 'example.com', title: 'Menu', about: 'Lunch');
      expect((page.heading, page.detail, page.from), ('Menu', 'Lunch', 'example.com'));

      const named = LinkPreview(what: 'place', host: 'maps.app.goo.gl', name: 'China Sky', address: '27 Converse Pl');
      expect((named.heading, named.detail), ('China Sky', '27 Converse Pl'));
      const pin = LinkPreview(what: 'place', host: 'maps.apple.com', lat: 42.4525, lng: -71.137);
      expect((pin.heading, pin.detail), ('A place on the map', '42.4525, -71.1370'));
      const street = LinkPreview(what: 'place', host: 'maps.apple.com', address: '27 Converse Pl', lat: 42.4, lng: -71);
      expect((street.heading, street.detail), ('27 Converse Pl', '42.4000, -71.0000'));

      expect(LinkPreview.fromJson(const {}).isNone, isTrue);
      expect(const TextPreviews(), TextPreviews.fromJson(null), reason: 'a hub that says nothing looks at nothing');
    });

    test('a place that came without a link opens by its two numbers', () {
      final link = placeLink(42.4525, -71.137);
      expect((link.scheme, link.host, link.queryParameters['ll']), ('https', 'maps.apple.com', '42.4525,-71.137'));
    });
  });

  group('a voice clip', () {
    void clips(Hub hub) {
      hub.conversation(pat, name: 'Pat', [
        Hub.aText('t1', pat, '', atMs: at(15, 40), channel: 'mms', pictures: ['audio/amr']),
        Hub.aText('t2', pat, 'And this', atMs: at(15, 42), channel: 'mms', pictures: ['audio/mp4']),
      ]);
      hub.conversation(lee, [Hub.aText('t3', lee, 'Hello', atMs: at(15, 30))]);
      hub.textCards['t1/0'] = {'is': 'sound', 'seconds': 7.2};
      hub.textCards['t2/0'] = {'is': 'sound', 'seconds': 151.0};
      hub.textMade['t1/0/sound'] = [1, 2, 3];
      hub.textMade['t2/0/sound'] = [4, 5, 6];
    }

    testWidgets('plays in the conversation: the hub makes it an MP3 when somebody presses play', (tester) async {
      final player = FakePlayer();
      final (t, _) = await pumpTexts(tester, hub: clips, player: () => player);
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks.toSet(), {'card t1/0', 'card t2/0'}, reason: 'nothing is made before it is asked for');
      expect((lengthOf(tester, 't1/0'), lengthOf(tester, 't2/0')), ('0:07', '2:31'));
      expect(playTip(tester, 't1/0'), 'Play');

      await tapKey(tester, 'text-sound-play:t1/0');
      expect(t.hub.requests, contains('GET /texts/picture/t1/0?staff_id=s1&as=sound'));
      expect(player.played, [
        [1, 2, 3],
      ]);
      expect(playTip(tester, 't1/0'), 'Pause');
      expect(lengthOf(tester, 't1/0'), '1:35', reason: "the player's own reading of its length");

      player.at(const Duration(seconds: 12));
      await tester.pump();
      expect(lengthOf(tester, 't1/0'), '0:12');
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(player.did, ['pause']);
      expect(playTip(tester, 't1/0'), 'Play');
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(player.did, ['pause', 'resume']);

      // played to its end, a tap starts it over, from the hub's MP3 this screen already has
      player.at(const Duration(seconds: 95));
      await player.pause();
      await tester.pump();
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(player.played.length, 2);
      expect(t.hub.textFileAsks.where((ask) => ask == 'sound t1/0').length, 1);
      await stop(tester);
      expect(player.closed, isTrue, reason: 'nothing of a clip stays on the device');
    });

    testWidgets('one at a time: another clip takes the player, and leaving the conversation stops it', (tester) async {
      final player = FakePlayer();
      await pumpTexts(tester, hub: clips, player: () => player);
      await tapKey(tester, 'text-thread:$pat');
      await tapKey(tester, 'text-sound-play:t1/0');
      await tapKey(tester, 'text-sound-play:t2/0');
      expect(player.played, [
        [1, 2, 3],
        [4, 5, 6],
      ]);
      expect((playTip(tester, 't1/0'), playTip(tester, 't2/0')), ('Play', 'Pause'));
      expect(lengthOf(tester, 't1/0'), '0:07', reason: 'the first is back as it was');

      player.did.clear();
      await tapKey(tester, 'text-thread:$lee');
      expect(player.did, ['pause']);
      await tapKey(tester, 'text-thread:$pat');
      expect(playTip(tester, 't2/0'), 'Play');
      await stop(tester);
    });

    testWidgets('dragged along its bar, it goes on from there', (tester) async {
      final player = FakePlayer();
      await pumpTexts(tester, hub: clips, player: () => player);
      await tapKey(tester, 'text-thread:$pat');
      expect(tester.widget<Slider>(key('text-sound-seek:t1/0')).onChanged, isNull, reason: 'nothing to drag yet');
      await tapKey(tester, 'text-sound-play:t1/0');
      final bar = tester.widget<Slider>(key('text-sound-seek:t1/0'));
      expect(bar.max, 95000);
      bar.onChangeEnd!(30000);
      await tester.pumpAndSettle();
      expect(player.did, ['seek 30']);
      expect(lengthOf(tester, 't1/0'), '0:30');
      await stop(tester);
    });

    // Seen on Mike's Mac (2026-12-01): the clip had nowhere to be put, the button went on turning for good,
    // nothing was said, and the bar could be dragged on a sound that was never loaded.
    testWidgets('one this device cannot play says so, gives its button back, and a tap tries again', (tester) async {
      final player = FakePlayer()..refuses = true;
      final (t, _) = await pumpTexts(tester, hub: clips, player: () => player);
      await tapKey(tester, 'text-thread:$pat');
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(tester.takeException(), isNull, reason: 'the device\'s failure got away from the row');
      expect(key('text-sound-failed:t1/0'), findsOneWidget);
      expect(find.text('This device could not play it. Tap to try again.'), findsOneWidget);
      expect(find.text('The hub could not make this playable. Tap to try again.'), findsNothing);
      final button = tester.widget<IconButton>(key('text-sound-play:t1/0'));
      expect((button.tooltip, button.onPressed != null), ('Play', true), reason: 'the button is turning for good');
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.widget<Slider>(key('text-sound-seek:t1/0')).onChanged, isNull, reason: 'nothing to drag');

      player.refuses = false;
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(key('text-sound-failed:t1/0'), findsNothing);
      expect(player.played, hasLength(1));
      expect(playTip(tester, 't1/0'), 'Pause');
      expect(t.hub.textFileAsks.where((ask) => ask == 'sound t1/0').length, 1, reason: 'the hub made it once');
      await stop(tester);
    });

    testWidgets('one the hub cannot make playable says so, and a tap tries again', (tester) async {
      final player = FakePlayer();
      final (t, _) = await pumpTexts(tester, hub: clips, player: () => player);
      final mp3 = t.hub.textMade.remove('t1/0/sound')!;
      await tapKey(tester, 'text-thread:$pat');
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(key('text-sound-failed:t1/0'), findsOneWidget);
      expect(find.text('The hub could not make this playable. Tap to try again.'), findsOneWidget);
      expect(player.played, isEmpty);

      t.hub.textMade['t1/0/sound'] = mp3;
      await tapKey(tester, 'text-sound-play:t1/0');
      expect(key('text-sound-failed:t1/0'), findsNothing);
      expect(player.played, [mp3]);
      expect(t.hub.textFileAsks.where((ask) => ask == 'sound t1/0').length, 2, reason: 'a failure is not kept');
      await stop(tester);
    });

    testWidgets('a clip a phone called a video is a sound all the same: the hub says which', (tester) async {
      final player = FakePlayer();
      await pumpTexts(
        tester,
        player: () => player,
        hub: carrying(
          ['video/3gpp'],
          and: (hub) {
            hub.textCards['t1/0'] = {'is': 'sound', 'seconds': 4.0};
            hub.textMade['t1/0/sound'] = [7];
          },
        ),
      );
      expect(find.text('A video'), findsOneWidget, reason: 'the line of the list goes by what the phone called it');
      await tapKey(tester, 'text-thread:$pat');
      expect(key('text-sound:t1/0'), findsOneWidget);
      expect(key('text-video:t1/0'), findsNothing);
      await stop(tester);
    });
  });

  group('a video', () {
    void Function(Hub hub) aVideo({bool playable = true}) => carrying(
      ['video/quicktime'],
      words: 'The room for Saturday',
      and: (hub) {
        hub.textCards['t1/0'] = {'is': 'video', 'seconds': 12.4};
        hub.textMade['t1/0/still'] = dot;
        if (playable) hub.textMade['t1/0/video'] = [9, 9, 9];
      },
    );

    testWidgets('shows by a still and its length, and plays over the screen', (tester) async {
      final shower = Shower();
      final (t, _) = await pumpTexts(tester, hub: aVideo(), showVideo: shower.call);
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, ['card t1/0', 'still t1/0'], reason: 'the video itself is not made yet');
      final tile = key('text-video:t1/0');
      expect(find.descendant(of: tile, matching: find.byType(Image)), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.text('0:12')), findsOneWidget);
      expect(find.text('The room for Saturday'), findsWidgets);

      await tapKey(tester, 'text-video-play:t1/0');
      expect(t.hub.requests, contains('GET /texts/picture/t1/0?staff_id=s1&as=video'));
      expect(shower.shown, [
        [9, 9, 9],
      ]);
      expect(key('text-video-said:t1/0'), findsNothing);

      await tapKey(tester, 'text-video-play:t1/0');
      expect(shower.shown.length, 2);
      expect(t.hub.textFileAsks.where((ask) => ask == 'video t1/0').length, 1, reason: 'made once, kept');
      await stop(tester);
    });

    testWidgets('a voice clip does not go on under it', (tester) async {
      final player = FakePlayer();
      final shower = Shower();
      await pumpTexts(
        tester,
        player: () => player,
        showVideo: shower.call,
        hub: carrying(
          ['audio/amr', 'video/mp4'],
          and: (hub) {
            hub.textCards['t1/0'] = {'is': 'sound', 'seconds': 7.0};
            hub.textMade['t1/0/sound'] = [1];
            hub.textCards['t1/1'] = {'is': 'video', 'seconds': 3.0};
            hub.textMade['t1/1/video'] = [2];
          },
        ),
      );
      expect(find.text('2 attachments'), findsOneWidget);
      await tapKey(tester, 'text-thread:$pat');
      await tapKey(tester, 'text-sound-play:t1/0');
      await tapKey(tester, 'text-video-play:t1/1');
      expect(player.did, ['pause']);
      expect(shower.shown.length, 1);
      await stop(tester);
    });

    testWidgets('one the hub cannot make playable says so, and a tap tries again', (tester) async {
      final shower = Shower();
      final (t, _) = await pumpTexts(tester, hub: aVideo(playable: false), showVideo: shower.call);
      await tapKey(tester, 'text-thread:$pat');
      await tapKey(tester, 'text-video-play:t1/0');
      expect(find.text('The hub could not make this video playable. Tap to try again.'), findsOneWidget);
      expect(shower.shown, isEmpty);
      t.hub.textMade['t1/0/video'] = [9];
      await tapKey(tester, 'text-video-play:t1/0');
      expect(key('text-video-said:t1/0'), findsNothing);
      expect(shower.shown.length, 1);
      await stop(tester);
    });
  });

  group('a contact', () {
    void aContact(Hub hub) {
      carrying(['text/vcard'], words: 'Call my sister about the party')(hub);
      hub.textCards['t1/0'] = {...contact, 'more': 1};
    }

    testWidgets('is read out, and Text opens the conversation with one of its numbers', (tester) async {
      await pumpTexts(tester, hub: aContact);
      expect(find.text('Call my sister about the party'), findsOneWidget);
      await tapKey(tester, 'text-thread:$pat');
      final card = key('text-contact:t1/0');
      for (final words in [
        'Dana Lee',
        'Lee Catering',
        '781 555 0177 · mobile',
        '781 555 0188 · work',
        'dana@example.com',
        '12 Main St, Suite 4, Winchester, MA 01890',
        'Call before 3 pm',
        'and one more contact in this file',
      ]) {
        expect(
          find.descendant(of: card, matching: find.text(words)),
          findsOneWidget,
          reason: words,
        );
      }
      await tapKey(tester, 'text-contact-text:t1/0/0');
      // the conversation with Dana's mobile, which has no texts yet, by the name of her card
      expect(key('text-thread-empty'), findsOneWidget);
      expect(find.text('No texts with Dana Lee yet.'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('where the screen is one conversation only, a contact has no Text button', (tester) async {
      await pumpTexts(tester, hub: aContact, open: pat, only: true);
      expect(key('text-contact:t1/0'), findsOneWidget);
      expect(key('text-contact-text:t1/0/0'), findsNothing);
      await stop(tester);
    });

    testWidgets('a number no text can go to is shown without a button', (tester) async {
      await pumpTexts(
        tester,
        hub: carrying(
          ['text/x-vcard'],
          and: (hub) => hub.textCards['t1/0'] = {
            'is': 'contact',
            'name': 'Front desk',
            'phones': [
              {'number': '555 0142', 'label': ''},
            ],
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(find.text('Front desk'), findsOneWidget);
      expect(key('text-contact-text:t1/0/0'), findsNothing);
      await stop(tester);
    });
  });

  group('a place somebody shared', () {
    void aPlace(Hub hub) {
      carrying(['text/vcard'])(hub);
      hub.textCards['t1/0'] = place;
      hub.textMade['t1/0/map'] = dot;
    }

    testWidgets('shows on its small map and opens in the maps of the device', (tester) async {
      final opener = Opener();
      final (t, _) = await pumpTexts(tester, hub: aPlace, openLink: opener.call);
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, ['card t1/0', 'map t1/0']);
      final card = key('text-place:t1/0');
      expect(find.descendant(of: card, matching: find.byType(Image)), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Current Location')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('42.4525, -71.1370')), findsOneWidget);

      await tester.tap(find.descendant(of: card, matching: find.text('Tap to open in maps')));
      await tester.pumpAndSettle();
      expect(opener.asked.single.toString(), place['url']);
      expect(find.text('This device could not open it.'), findsNothing);
      await stop(tester);
    });

    testWidgets('with maps turned off no map is asked for; a device that will not open it says so', (tester) async {
      final opener = Opener(opens: false);
      final (t, _) = await pumpTexts(
        tester,
        openLink: opener.call,
        hub: (hub) {
          aPlace(hub);
          hub.textCards['t1/0'] = {...place, 'url': ''};
          hub.textPreviews = {'links': true, 'maps': false};
        },
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, ['card t1/0']);
      final card = key('text-place:t1/0');
      expect(find.descendant(of: card, matching: find.byType(Image)), findsNothing);
      await tester.tap(find.descendant(of: card, matching: find.text('Current Location')));
      await tester.pumpAndSettle();
      // it came without a link: opened by its two numbers
      expect(opener.asked.single, placeLink(42.4525, -71.137));
      expect(find.text('This device could not open it.'), findsOneWidget);
      await stop(tester);
    });
  });

  group('an invitation, a text file and a PDF', () {
    testWidgets('an invitation says what, when and where', (tester) async {
      await pumpTexts(
        tester,
        hub: carrying(
          ['text/calendar'],
          and: (hub) => hub.textCards['t1/0'] = {
            'is': 'invite',
            'title': 'Rehearsal dinner, 40 guests',
            'starts_ms': at(18),
            'ends_ms': at(21),
            'all_day': false,
            'where': 'China Sky, Winchester',
            'about': 'Private room.',
          },
        ),
      );
      expect(find.text('An invitation'), findsOneWidget);
      await tapKey(tester, 'text-thread:$pat');
      final card = key('text-invite:t1/0');
      for (final words in [
        'Rehearsal dinner, 40 guests',
        'today, 6:00 PM to 9:00 PM',
        'China Sky, Winchester',
        'Private room.',
      ]) {
        expect(
          find.descendant(of: card, matching: find.text(words)),
          findsOneWidget,
          reason: words,
        );
      }
      await stop(tester);
    });

    testWidgets("a text file's words show, and a tap shows them all", (tester) async {
      await pumpTexts(
        tester,
        hub: carrying([
          'text/plain',
        ], and: (hub) => hub.textCards['t1/0'] = {'is': 'words', 'words': '12 egg rolls\n4 lo mein', 'more': true}),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(
        find.descendant(of: key('text-words:t1/0'), matching: find.text('12 egg rolls\n4 lo mein')),
        findsOneWidget,
      );
      await tester.tap(key('text-words:t1/0'));
      await tester.pumpAndSettle();
      final all = key('text-words-large');
      expect(find.descendant(of: all, matching: find.text('12 egg rolls\n4 lo mein\n…')), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(all, findsNothing);
      await stop(tester);
    });

    testWidgets("a PDF shows its first page, and a tap its pages, each large at a tap", (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        size: const Size(390, 844),
        hub: carrying(
          ['application/pdf'],
          words: 'Our catering order',
          and: (hub) {
            hub.textCards['t1/0'] = {'is': 'pages', 'pages': 2, 'more': 0};
            hub.textMade['t1/0/page'] = dot;
            hub.textMade['t1/0/page/2'] = dot;
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, ['card t1/0', 'page t1/0']);
      final tile = key('text-pages:t1/0');
      expect(find.descendant(of: tile, matching: find.byType(Image)), findsOneWidget);
      expect(find.descendant(of: tile, matching: find.text('PDF · 2 pages')), findsOneWidget);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(key('text-pages-large'), findsOneWidget);
      Finder page(int n) => key('text-page:t1/0/$n');
      expect(t.hub.requests, contains('GET /texts/picture/t1/0?staff_id=s1&as=page&page=2'));
      expect(t.hub.textFileAsks.where((ask) => ask == 'page t1/0').length, 1, reason: 'the first page is kept');

      await tester.tap(page(2));
      await tester.pumpAndSettle();
      expect(key('text-picture-large'), findsOneWidget);
      await stop(tester);
    });

    // It had 200 while it was read, none while it was made out, and then its own, and what stood under it jumped up and
    // down.
    testWidgets('a page has the room of a sheet of paper until it is drawn, and where it cannot be', (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        size: const Size(390, 844),
        hub: carrying(
          ['application/pdf'],
          and: (hub) {
            hub.textCards['t1/0'] = {'is': 'pages', 'pages': 2, 'more': 0};
            hub.textMade['t1/0/page'] = dot; // (and none for the second page: the hub cannot read it)
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      final held = t.hub.textMadeHeld = Completer<void>();
      await tester.tap(key('text-pages:t1/0'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      const lost = 'This page could not be shown. Tap to try again.';
      void bothAreSheets(String when) {
        for (final n in [1, 2]) {
          final Size(:width, :height) = tester.getSize(key('text-page:t1/0/$n'));
          expect(height, closeTo(width * 11 / 8.5, 0.5), reason: 'page $n $when');
        }
      }

      expect(find.byType(ExpressiveLoadingIndicator), findsWidgets);
      expect(find.text(lost), findsNothing);
      bothAreSheets('while it is read');
      held.complete();
      await tester.pumpAndSettle();
      expect(find.descendant(of: key('text-page:t1/0/2'), matching: find.text(lost)), findsOneWidget);
      bothAreSheets('once it is read'); // (a test never gets a picture drawn: the first is still being made out)
      t.hub.textMade['t1/0/page/2'] = dot;
      await tester.tap(key('text-page:t1/0/2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(lost), findsNothing);
      expect(find.descendant(of: key('text-page:t1/0/2'), matching: find.byType(Image)), findsOneWidget);
      bothAreSheets('once it is asked for again');
      await stop(tester);
    });
  });

  group('what the hub cannot read', () {
    testWidgets('is named with the hub\'s reason, and not opened', (tester) async {
      await pumpTexts(
        tester,
        hub: carrying(
          ['audio/amr'],
          and: (hub) => hub.textCardRefusals['t1/0'] = (
            409,
            'no_tool',
            'This hub cannot open that kind of file yet. Update the hub.',
          ),
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(
        find.text(
          'An audio clip the POS cannot open (audio/amr). This hub cannot open that kind of file yet. Update the hub.',
        ),
        findsOneWidget,
      );
      expect(key('text-sound:t1/0'), findsNothing);
      await stop(tester);
    });

    testWidgets('a file the hub read as nothing it knows is named', (tester) async {
      await pumpTexts(tester, hub: carrying(['video/mp4'], and: (hub) => hub.textCards['t1/0'] = {'is': 'file'}));
      await tapKey(tester, 'text-thread:$pat');
      expect(find.text('A video the POS cannot open (video/mp4).'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('while the hub does not answer, a tap asks again', (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        hub: carrying(['text/vcard'], and: (hub) => hub.textCardRefusals['t1/0'] = (500, '', 'Internal Server Error')),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(find.text('A contact. It could not be read. Tap to try again.'), findsOneWidget);
      t.hub.textCardRefusals.clear();
      t.hub.textCards['t1/0'] = contact;
      await tapKey(tester, 'text-file-again:t1/0');
      expect(key('text-contact:t1/0'), findsOneWidget);
      await stop(tester);
    });

    testWidgets('a hub busy with other files says so, and a tap asks again', (tester) async {
      const busy = 'The hub is busy with other files just now.';
      final (t, _) = await pumpTexts(
        tester,
        hub: carrying(
          ['audio/amr'],
          and: (hub) {
            hub.textCardRefusals['t1/0'] = (409, 'busy', busy);
            hub.textCards['t1/0'] = {'is': 'sound', 'seconds': 7.0};
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(find.text('An audio clip. $busy Tap to try again.'), findsOneWidget);
      t.hub.textCardRefusals.clear();
      await tapKey(tester, 'text-file-again:t1/0');
      expect(key('text-sound:t1/0'), findsOneWidget);
      expect(t.hub.textFileAsks, ['card t1/0', 'card t1/0'], reason: 'being busy is not remembered');
      await stop(tester);
    });

    testWidgets('a hub from before all this names what is no picture, as it always did', (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        hub: (hub) {
          carrying(['audio/amr'], words: 'See https://youtu.be/abc123', links: ['https://youtu.be/abc123'])(hub);
          hub.textFilesOld = true;
        },
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(find.text('A file the POS does not show (audio/amr)'), findsOneWidget);
      expect(t.hub.requests.where((r) => r.contains('/texts/card/') || r.contains('/texts/link/')), isEmpty);
      await stop(tester);
    });
  });

  group('a link in a text', () {
    void Function(Hub hub) linked(String words, List<String> links, {void Function(Hub hub)? and}) =>
        carrying(const [], words: words, links: links, and: and);

    testWidgets('a YouTube link shows the video by its still, its title and whose it is, and opens it', (tester) async {
      final opener = Opener();
      final (t, _) = await pumpTexts(
        tester,
        openLink: opener.call,
        hub: linked(
          'Can you make these? https://youtu.be/abc123',
          ['https://youtu.be/abc123'],
          and: (hub) {
            hub.textLinks['t1/0'] = video;
            hub.textLinkImages['t1/0'] = dot;
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, ['link t1/0', 'image t1/0']);
      final card = key('text-link:t1/0');
      expect(find.descendant(of: card, matching: find.byType(Image)), findsOneWidget);
      for (final words in ['How we fold dumplings', 'China Sky Kitchen', 'YouTube · youtu.be']) {
        expect(
          find.descendant(of: card, matching: find.text(words)),
          findsOneWidget,
          reason: words,
        );
      }
      expect(find.text('Can you make these? https://youtu.be/abc123'), findsWidgets, reason: 'the words stay');

      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(opener.asked.single.toString(), 'https://youtu.be/abc123');
      await stop(tester);
    });

    testWidgets('a maps link shows the place on its small map', (tester) async {
      final opener = Opener();
      await pumpTexts(
        tester,
        openLink: opener.call,
        hub: linked(
          'We are here https://maps.app.goo.gl/xyz',
          ['https://maps.app.goo.gl/xyz'],
          and: (hub) {
            hub.textLinks['t1/0'] = {
              'is': 'place',
              'url': 'https://maps.app.goo.gl/xyz',
              'host': 'maps.app.goo.gl',
              'site': 'Google Maps',
              'name': 'China Sky',
              'address': '27 Converse Pl, Winchester, MA',
              'lat': 42.4525,
              'lng': -71.137,
              'image': true,
            };
            hub.textLinkImages['t1/0'] = dot;
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      final card = key('text-link:t1/0');
      expect(find.descendant(of: card, matching: find.byType(Image)), findsOneWidget);
      for (final words in ['China Sky', '27 Converse Pl, Winchester, MA', 'Google Maps · maps.app.goo.gl']) {
        expect(
          find.descendant(of: card, matching: find.text(words)),
          findsOneWidget,
          reason: words,
        );
      }
      await tester.tap(find.descendant(of: card, matching: find.text('China Sky')));
      await tester.pumpAndSettle();
      expect(opener.asked.single.toString(), 'https://maps.app.goo.gl/xyz');
      await stop(tester);
    });

    testWidgets('a page shows by its title; a link the hub can show nothing of shows nothing', (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        hub: linked(
          'https://example.com/menu and https://example.org/x',
          ['https://example.com/menu', 'https://example.org/x'],
          and: (hub) => hub.textLinks['t1/0'] = {
            'is': 'page',
            'url': 'https://example.com/menu',
            'host': 'example.com',
            'site': 'Example',
            'title': 'Lunch menu',
            'about': 'Served 11 to 3',
            'image': false,
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks.toSet(), {'link t1/0', 'link t1/1'}, reason: 'no picture is asked for where none is');
      final card = key('text-link:t1/0');
      expect(find.descendant(of: card, matching: find.byType(Image)), findsNothing);
      for (final words in ['Lunch menu', 'Served 11 to 3', 'Example · example.com']) {
        expect(
          find.descendant(of: card, matching: find.text(words)),
          findsOneWidget,
          reason: words,
        );
      }
      expect(key('text-link:t1/1'), findsNothing);
      await stop(tester);
    });

    testWidgets('with link previews turned off nothing is asked about a link', (tester) async {
      final (t, _) = await pumpTexts(
        tester,
        hub: linked(
          'https://youtu.be/abc123',
          ['https://youtu.be/abc123'],
          and: (hub) {
            hub.textLinks['t1/0'] = video;
            hub.textPreviews = {'links': false, 'maps': true};
          },
        ),
      );
      await tapKey(tester, 'text-thread:$pat');
      expect(t.hub.textFileAsks, isEmpty);
      expect(key('text-link:t1/0'), findsNothing);
      expect(find.text('https://youtu.be/abc123'), findsWidgets);
      await stop(tester);
    });

    testWidgets('a device that will not open the link says so on the card', (tester) async {
      final opener = Opener(opens: false);
      await pumpTexts(
        tester,
        openLink: opener.call,
        hub: linked('https://youtu.be/abc123', [
          'https://youtu.be/abc123',
        ], and: (hub) => hub.textLinks['t1/0'] = video),
      );
      await tapKey(tester, 'text-thread:$pat');
      await tester.tap(key('text-link:t1/0'));
      await tester.pumpAndSettle();
      expect(find.text('This device could not open it.'), findsOneWidget);
      await stop(tester);
    });
  });

  group('on a phone', () {
    void everything(Hub hub) {
      hub.conversation(pat, name: 'Pat', [
        Hub.aText('t1', pat, 'A voice note', atMs: at(15, 30), channel: 'mms', pictures: ['audio/amr']),
        Hub.aText('t2', pat, '', atMs: at(15, 31), channel: 'mms', pictures: ['video/mp4', 'application/pdf']),
        Hub.aText('t4', pat, '', atMs: at(15, 32), channel: 'mms', pictures: ['text/vcard', 'text/calendar']),
        Hub.aText('t5', pat, '', atMs: at(15, 33), channel: 'mms', pictures: ['text/vcard', 'text/plain']),
        Hub.aText('t6', pat, 'Look https://youtu.be/abc123', atMs: at(15, 34), links: ['https://youtu.be/abc123']),
      ]);
      hub.textCards['t1/0'] = {'is': 'sound', 'seconds': 7.0};
      hub.textCards['t2/0'] = {'is': 'video', 'seconds': 12.0};
      hub.textMade['t2/0/still'] = dot;
      hub.textCards['t2/1'] = {'is': 'pages', 'pages': 10, 'more': 4};
      hub.textMade['t2/1/page'] = dot;
      hub.textCards['t4/0'] = contact;
      hub.textCards['t4/1'] = {
        'is': 'invite',
        'title': 'Rehearsal dinner for the two families, 40 guests',
        'starts_ms': at(18),
        'ends_ms': at(21),
        'where': 'China Sky, Winchester',
      };
      hub.textCards['t5/0'] = place;
      hub.textMade['t5/0/map'] = dot;
      hub.textCards['t5/1'] = {'is': 'words', 'words': 'A long list of dishes for the party on Friday', 'more': false};
      hub.textLinks['t6/0'] = video;
      hub.textLinkImages['t6/0'] = dot;
    }

    for (final (name, size, scale) in const [
      ('a small phone', Size(320, 568), 1.0),
      ('a phone', Size(390, 844), 1.0),
      ('a phone with large type', Size(390, 844), 1.6),
    ]) {
      testWidgets('every kind of file reads whole on $name', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpTexts(tester, hub: everything, size: size, player: FakePlayer.new);
        await tapKey(tester, 'text-thread:$pat');
        expect(tester.takeException(), isNull);
        final list = find.descendant(of: key('text-thread'), matching: find.byType(Scrollable)).first;
        for (final tile in [
          'text-link:t6/0',
          'text-words:t5/1',
          'text-place:t5/0',
          'text-invite:t4/1',
          'text-contact:t4/0',
          'text-pages:t2/1',
          'text-video:t2/0',
          'text-sound:t1/0',
        ]) {
          await tester.scrollUntilVisible(key(tile), 120, scrollable: list, maxScrolls: 80);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: tile);
          final box = tester.getRect(key(tile));
          expect(box.left >= 0 && box.right <= size.width, isTrue, reason: '$tile is no wider than the screen');
        }
        await stop(tester);
      });
    }
  });

  group('the switches on Location settings', () {
    const links = ValueKey('text-links');
    const maps = ValueKey('text-maps');
    bool on(WidgetTester tester, ValueKey<String> which) => tester.widget<SwitchListTile>(find.byKey(which)).value;

    testWidgets('stand under Keys and connections, both on to start, and wait for Save', (tester) async {
      final t = await pumpLocation(tester);
      await bringUp(tester, 'text-links');
      expect((on(tester, links), on(tester, maps)), (true, true));
      expect(find.text('Preview links in texts'), findsOneWidget);
      expect(find.text('Maps in texts'), findsOneWidget);
      final keys = tester.getRect(find.byKey(const ValueKey('hub-keys')));
      final first = tester.getRect(find.byKey(links));
      final second = tester.getRect(find.byKey(maps));
      expect(keys.bottom <= first.top && first.bottom <= second.top, isTrue);

      await tester.tap(find.byKey(links));
      await tester.pumpAndSettle();
      expect(on(tester, links), isFalse);
      expect(find.text('A link in a text shows as its words only, and the hub looks nothing up'), findsOneWidget);
      expect(t.hub.textPreviews, {'links': true, 'maps': true}, reason: 'nothing is sent before Save');
      expect(t.hub.textPreviewsAuth, isNull);
      expect(saveWaiting(tester), 'Not saved: links in texts');

      await saveLocation(tester);
      expect(t.hub.textPreviews, {'links': false, 'maps': true});
      expect(t.hub.textPreviewsAuth, 'Bearer tok-admin');
      expect(find.text('Links in texts saved'), findsOneWidget);
      expect(saveWaiting(tester), isNull);

      // the maps by themselves: the links stay as they were saved
      await tester.pump(const Duration(seconds: 5));
      await bringUp(tester, 'text-maps');
      await tester.tap(find.byKey(maps));
      await tester.pumpAndSettle();
      expect(find.text('A place a customer shares shows by its name and address, with no map'), findsOneWidget);
      await saveLocation(tester);
      expect(t.hub.textPreviews, {'links': false, 'maps': false});
      await stop(tester);
    });

    testWidgets('put back as they were, nothing waits', (tester) async {
      await pumpLocation(tester);
      await bringUp(tester, 'text-maps');
      await tester.tap(find.byKey(maps));
      await tester.pumpAndSettle();
      expect(saveWaiting(tester), 'Not saved: links in texts');
      await tester.tap(find.byKey(maps));
      await tester.pumpAndSettle();
      expect(saveWaiting(tester), isNull);
      await stop(tester);
    });

    testWidgets('a hub older than the previews shows neither', (tester) async {
      await pumpLocation(tester, setUp: (hub) => hub.textPreviews = null);
      await bringUp(tester, 'hub-keys');
      expect(find.byKey(links), findsNothing);
      expect(find.byKey(maps), findsNothing);
      await stop(tester);
    });

    for (final (name, size) in const [('a small phone', Size(320, 568)), ('a phone', Size(390, 844))]) {
      testWidgets('read whole on $name', (tester) async {
        await pumpLocation(tester);
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await bringUp(tester, 'text-links');
        await bringUp(tester, 'text-maps');
        expect(find.text('Maps in texts'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await stop(tester);
      });
    }

    test('the search of Location finds them by what people call them', () {
      final found = {for (final e in locationSettings) e.row: e};
      expect(found['text-links']!.title, 'Preview links in texts');
      expect(found['text-maps']!.title, 'Maps in texts');
      for (final word in ['youtube', 'preview', 'thumbnail', 'privacy']) {
        expect(found['text-links']!.also.split(' '), contains(word));
      }
      for (final word in ['map', 'location', 'openstreetmap']) {
        expect(found['text-maps']!.also.split(' '), contains(word));
      }
    });
  });
}
